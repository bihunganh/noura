"""Disposable PostgreSQL 17 calendar checks; stdlib only, NEVER remote.

Run with --pg-bin <portable bin directory> --run-dir <external validation dir>.
Creates its own cluster, synthetic auth.uid()/profiles fixtures and loopback
SCRAM connection; stops the server in finally. Retains logs and stopped data.
Simulated DB roles/claims are NOT Supabase Auth, PostgREST or real JWT evidence.
"""
import argparse
import datetime
import hashlib
import json
import os
from pathlib import Path
import re
import secrets
import socket
import subprocess
import uuid


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--pg-bin', required=True, type=Path)
    parser.add_argument('--run-dir', required=True, type=Path)
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[2]
    proposal = root / 'supabase/proposals/20261204000200_workout_calendar.sql'
    sql = proposal.read_text(encoding='utf-8-sig')
    run = args.run_dir.resolve() / ('cluster-' + uuid.uuid4().hex)
    run.mkdir(parents=True)
    data = run / 'data'
    pg_bin = args.pg_bin.resolve()
    env = {k: v for k, v in os.environ.items() if not k.upper().startswith('PG')}
    password = secrets.token_urlsafe(32)
    env.update(PGPASSWORD=password, PGCONNECT_TIMEOUT='5', PGAPPNAME='noura_local_calendar_test')
    flags = subprocess.CREATE_NO_WINDOW if os.name == 'nt' else 0
    checks = []
    started = False

    def tool(name, *argv, timeout=60):
        # Windows server children can inherit pipe handles and prevent EOF even
        # after pg_ctl exits. File handles avoid blocking communicate() on EOF.
        log_path = run / (name + '-' + uuid.uuid4().hex + '.log')
        with log_path.open('w', encoding='utf-8') as log:
            result = subprocess.run([str(pg_bin / (name + ('.exe' if os.name == 'nt' else ''))), *argv],
                                    env=env, stdout=log, stderr=subprocess.STDOUT,
                                    timeout=timeout, creationflags=flags)
        result.stdout = log_path.read_text(encoding='utf-8', errors='replace')
        result.stderr = ''
        return result

    version = tool('postgres', '--version')
    assert version.returncode == 0 and re.search(r'PostgreSQL\) 17\.', version.stdout), version.stdout
    with socket.socket() as s:
        s.bind(('127.0.0.1', 0))
        port = s.getsockname()[1]

    def query(text, state=None):
        # Every call explicitly targets OUR freshly initialized loopback cluster.
        p = subprocess.run([str(pg_bin / ('psql.exe' if os.name == 'nt' else 'psql')),
                            '-X', '-h', '127.0.0.1', '-p', str(port), '-U', 'postgres',
                            '-d', 'postgres', '-Atq', '-v', 'ON_ERROR_STOP=1',
                            '-v', 'VERBOSITY=sqlstate'], input=text, env=env,
                           capture_output=True, text=True, timeout=30, creationflags=flags,
                           encoding='utf-8', errors='replace')
        if state:
            assert p.returncode != 0 and re.search(r'ERROR:\s+' + state + r'\b', p.stderr), p.stderr
        else:
            assert p.returncode == 0, p.stderr
        return p.stdout.strip()

    def check(name, text, expected='t', state=None):
        result = query(text, state)
        if state is None:
            assert result == expected, (name, result, expected)
        checks.append({'name': name, 'status': 'PASS', 'expected_sqlstate': state})
        if len(checks) % 25 == 0:
            print(f'{len(checks)} checks passed', flush=True)

    try:
        pwfile = run / 'init-password.txt'
        pwfile.write_text(password, encoding='utf-8')
        try:
            p = tool('initdb', '-D', str(data), '-U', 'postgres', '--encoding=UTF8',
                     '--no-locale', '--auth-local=trust', '--auth-host=scram-sha-256',
                     '--pwfile=' + str(pwfile))
            (run / 'initdb.log').write_text(p.stdout + p.stderr, encoding='utf-8')
            assert p.returncode == 0, p.stderr
        finally:
            pwfile.unlink(missing_ok=True)
        p = tool('pg_ctl', '-D', str(data), '-l', str(run / 'postgres.log'),
                 '-o', f'-h 127.0.0.1 -p {port} -c max_connections=12', '-w', 'start')
        assert p.returncode == 0, p.stdout + p.stderr
        started = True


        query("""CREATE ROLE anon NOLOGIN NOSUPERUSER NOBYPASSRLS;
          CREATE ROLE authenticated NOLOGIN NOSUPERUSER NOBYPASSRLS;
          GRANT USAGE ON SCHEMA public TO anon,authenticated;
          CREATE SCHEMA auth;
          CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS
          $$ SELECT nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
          GRANT USAGE ON SCHEMA auth TO anon,authenticated;
          CREATE TABLE public.profiles(id uuid PRIMARY KEY,onboarding_completed_at timestamptz,nickname text);
          CREATE TABLE public.workout_sessions(id integer,workout_date date,timezone_iana text);
          INSERT INTO public.workout_sessions VALUES(1,'2020-01-01','America/New_York');
          CREATE TABLE public.food_log_entries(id integer,marker text);
          INSERT INTO public.food_log_entries VALUES(1,'nutrition unchanged');""")
        check('missing preference prerequisite rejects',sql,state='P0001')
        preference=root/'supabase/proposals/20261204000100_workout_timezone_preference.sql'
        query(preference.read_text(encoding='utf-8-sig'))
        a='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'
        b='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'
        c='cccccccc-cccc-4ccc-8ccc-cccccccccccc'
        query(f"INSERT INTO public.profiles VALUES('{a}',now(),'Noura A'),('{b}',now(),'Noura B'),('{c}',NULL,'Incomplete');")
        saved=query("SELECT md5(row_to_json(w)::text) FROM public.workout_sessions w")
        nutrition=query("SELECT md5(row_to_json(n)::text) FROM public.food_log_entries n")
        check('non-admin apply rejects','SET ROLE authenticated; '+sql,state='P0001')
        check('apply calendar proposal',sql,expected='')
        nonce='11111111-1111-4111-8111-111111111111'
        def act(owner,expr,role='authenticated'):
            return f"BEGIN;SET LOCAL ROLE {role};SET LOCAL request.jwt.claim.sub='{owner}';SELECT {expr};ROLLBACK;"
        rpc=f"public.read_workout_calendar('Asia/Ho_Chi_Minh','{nonce}')"
        for role in ['anon','authenticated']:
            check(f'{role} public RPC ACL',f"SELECT has_function_privilege('{role}','public.read_workout_calendar(text,uuid)','EXECUTE')={'true' if role=='authenticated' else 'false'}")
            check(f'{role} cannot choose server time',f"SELECT NOT has_function_privilege('{role}','noura_workout_preferences.calendar_window(text,timestamptz)','EXECUTE')")
        check('anonymous denied',act(a,rpc,'anon'),state='42501')
        check('missing identity denied',act('',rpc),state='28000')
        check('incomplete profile denied',act(c,rpc),state='42501')
        check('owner A result bound',act(a,f"({rpc}->>'owner_id')='{a}'"))
        check('owner B result bound',act(b,f"({rpc}->>'owner_id')='{b}'"))
        check('nonce bound',act(a,f"({rpc}->>'request_nonce')='{nonce}'"))
        check('null nonce rejected',act(a,"public.read_workout_calendar('UTC',NULL)"),state='22023')
        for zone in ['EST','+07:00','Unknown/Zone',' UTC','posix/Asia/Tokyo']:
            check('invalid zone '+zone,act(a,f"public.read_workout_calendar('{zone}','{nonce}')"),state='22023')
        samples=[
          ('Asia/Ho_Chi_Minh','2026-12-04 16:59:59.5Z','2026-12-04','2026-12-04 17:00:00Z'),
          ('Asia/Tokyo','2026-12-04 16:59:59.5Z','2026-12-05','2026-12-04 17:04:59Z'),
          ('UTC','2026-12-04 23:59:59.5Z','2026-12-04','2026-12-05 00:00:00Z'),
          ('America/New_York','2026-03-08 06:59:59Z','2026-03-08','2026-03-08 07:04:59Z'),
          ('America/New_York','2026-11-01 05:59:59Z','2026-11-01','2026-11-01 06:04:59Z'),
          ('America/Havana','2026-11-01 03:59:59.5Z','2026-10-31','2026-11-01 04:00:00Z'),
          ('America/Havana','2026-11-01 04:59:59.5Z','2026-11-01','2026-11-01 05:04:59Z'),
          ('Australia/Lord_Howe','2026-10-03 15:29:59Z','2026-10-04','2026-10-03 15:34:59Z'),
          ('Pacific/Apia','2011-12-30 09:59:59.5Z','2011-12-29','2011-12-30 10:00:00Z'),
          ('Pacific/Apia','2011-12-30 10:00:00Z','2011-12-31','2011-12-30 10:05:00Z'),
        ]
        for i,(zone,at,day,until) in enumerate(samples):
            call=f"noura_workout_preferences.calendar_window('{zone}','{at}')"
            check(f'window {i} {zone}',f"WITH w AS(SELECT {call} AS j) SELECT j->>'today'='{day}' AND (j->>'valid_until')::timestamptz='{until}'::timestamptz AND (j->>'issued_at')::timestamptz='{at}'::timestamptz FROM w")
            check(f'window {i} no date change inside',f"WITH w AS(SELECT {call} AS j) SELECT bool_and((t AT TIME ZONE '{zone}')::date='{day}'::date) FROM w CROSS JOIN LATERAL generate_series((j->>'issued_at')::timestamptz,(j->>'valid_until')::timestamptz-interval '1 microsecond',interval '0.5 seconds') t")
        for at in ["NULL","'infinity'::timestamptz","'-infinity'::timestamptz"]:
            check('invalid instant '+at,f"SELECT noura_workout_preferences.calendar_window('UTC',{at})",state='22023')
        check('request time is server statement time',act(a,f"(({rpc}->>'issued_at')::timestamptz=statement_timestamp())"))
        check('private deterministic helper not callable by auth',act(a,"noura_workout_preferences.calendar_window('UTC','2026-12-04Z')"),state='42501')
        check('calendar leaves preference helper permissions intact',act(a,"(public.read_workout_timezone()->>'version')='0'"))
        check('retained Workout date/zone untouched',"SELECT md5(row_to_json(w)::text) FROM public.workout_sessions w",saved)
        check('Nutrition untouched',"SELECT md5(row_to_json(n)::text) FROM public.food_log_entries n",nutrition)
        check('reapply guard rejects',sql,state='P0001')
        print(f'PASS: {len(checks)} PostgreSQL calendar checks',flush=True)
    finally:
        # Also clean up a server whose start returned an uncertain outcome.
        owned_server_present = started or (data / 'postmaster.pid').exists()
        stop = tool('pg_ctl', '-D', str(data), '-m', 'fast', '-w', 'stop') if owned_server_present else None
        result = dict(status='PASS' if len(checks) > 0 and stop and stop.returncode == 0 and
                      not __import__('sys').exc_info()[0] else 'FAIL',
                      recorded_at=datetime.datetime.now(datetime.timezone.utc).isoformat(),
                      postgres_version=version.stdout.strip(), port=port, listen='127.0.0.1',
                      proposal_sha256=hashlib.sha256(proposal.read_bytes()).hexdigest(),
                      checks=checks, server_stopped=bool(stop and stop.returncode == 0),
                      real_supabase_auth=False, remote_access=False, synthetic_fixtures_only=True,
                      retained_cluster=str(run))
        (run / 'result.json').write_text(json.dumps(result, indent=2), encoding='utf-8')
        print('Result:', run / 'result.json', flush=True)
        if started:
            assert stop.returncode == 0, stop.stdout + stop.stderr


if __name__ == '__main__':
    main()
