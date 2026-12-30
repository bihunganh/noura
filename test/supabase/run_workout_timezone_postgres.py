"""Disposable PostgreSQL 17 timezone preference checks; stdlib only, NEVER remote.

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
    proposal = root / 'supabase/proposals/20261204000100_workout_timezone_preference.sql'
    sql = proposal.read_text(encoding='utf-8-sig')
    run = args.run_dir.resolve() / ('cluster-' + uuid.uuid4().hex)
    run.mkdir(parents=True)
    data = run / 'data'
    pg_bin = args.pg_bin.resolve()
    env = {k: v for k, v in os.environ.items() if not k.upper().startswith('PG')}
    password = secrets.token_urlsafe(32)
    env.update(PGPASSWORD=password, PGCONNECT_TIMEOUT='5', PGAPPNAME='noura_local_timezone_test')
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

        query("""
          CREATE ROLE anon NOLOGIN NOSUPERUSER NOBYPASSRLS;
          CREATE ROLE authenticated NOLOGIN NOSUPERUSER NOBYPASSRLS;
          GRANT USAGE ON SCHEMA public TO anon,authenticated;
          ALTER DEFAULT PRIVILEGES FOR ROLE postgres GRANT ALL ON TABLES TO PUBLIC,anon,authenticated;
          CREATE SCHEMA auth;
          CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS
          $$ SELECT nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
          GRANT USAGE ON SCHEMA auth TO anon,authenticated;
        """)
        check('missing profile prerequisite rejects',sql,state='P0001')
        query("""CREATE TABLE public.profiles(id uuid PRIMARY KEY,onboarding_completed_at timestamptz,nickname text);
          CREATE TABLE public.workout_sessions(id integer,workout_date date,timezone_iana text);
          INSERT INTO public.workout_sessions VALUES(1,'2020-01-01','America/New_York');
          CREATE TABLE public.food_log_entries(id integer,marker text);
          INSERT INTO public.food_log_entries VALUES(1,'nutrition unchanged');""")
        a='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'
        b='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'
        c='cccccccc-cccc-4ccc-8ccc-cccccccccccc'
        d='dddddddd-dddd-4ddd-8ddd-dddddddddddd'
        query(f"INSERT INTO public.profiles VALUES('{a}',now(),'Noura A'),('{b}',now(),'Noura B'),('{c}',NULL,'Incomplete'),('{d}',now(),'x');")
        sentinel=query("SELECT md5(row_to_json(w)::text) FROM public.workout_sessions w")
        nutrition=query("SELECT md5(row_to_json(n)::text) FROM public.food_log_entries n")
        check('non-admin apply rejects','SET ROLE authenticated; '+sql,state='P0001')
        check('apply proposal in disposable cluster',sql,expected='')
        def act(owner,expr,commit=False,role='authenticated'):
            return f"BEGIN; SET LOCAL ROLE {role}; SET LOCAL request.jwt.claim.sub='{owner}'; SELECT {expr}; "+('COMMIT;' if commit else 'ROLLBACK;')
        read='public.read_workout_timezone()'
        def save(zone,version):
            z='NULL' if zone is None else "'"+zone.replace("'","''")+"'"
            v='NULL' if version is None else str(version)
            return f'public.set_workout_timezone({z},{v})'
        check('RLS enabled',"SELECT relrowsecurity FROM pg_class WHERE oid='noura_workout_preferences.account_defaults'::regclass")
        for role in ['anon','authenticated']:
            for privilege in ['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER']:
                check(f'{role} has no table {privilege}',f"SELECT NOT has_table_privilege('{role}','noura_workout_preferences.account_defaults','{privilege}')")
        for f in ['public.read_workout_timezone()','public.set_workout_timezone(text,integer)']:
            check('anon no execute '+f,f"SELECT NOT has_function_privilege('anon','{f}','EXECUTE')")
            check('authenticated execute '+f,f"SELECT has_function_privilege('authenticated','{f}','EXECUTE')")
        check('anon RPC blocked',act(a,read,role='anon'),state='42501')
        check('no auth claim rejected',act('',read),state='28000')
        check('incomplete profile read rejected',act(c,read),state='42501')
        check('incomplete profile write rejected',act(c,save('UTC',0)),state='42501')
        check('invalid nickname rejected',act(d,read),state='42501')
        check('missing preference stays absent',act(a,f"({read}->>'version')='0' AND {read}->>'timezone_iana' IS NULL"))
        for zone in [None,'',' UTC','UTC ','EST','+07:00','Unknown/Zone','posix/Asia/Ho_Chi_Minh','right/UTC',"UTC';DROP TABLE public.profiles;--"]:
            check('invalid zone '+repr(zone),act(a,save(zone,0)),state='22023')
        for zone in ['UTC','Asia/Ho_Chi_Minh','Asia/Tokyo','America/New_York','Europe/Berlin','Etc/GMT+3']:
            check('named zone valid '+zone,act(a,f"({save(zone,0)}->>'timezone_iana')='{zone}'"))
        check('null version rejects',act(a,save('UTC',None)),state='22023')
        check('negative version rejects',act(a,save('UTC',-1)),state='22023')
        check('initial save version1',act(a,f"({save('Asia/Ho_Chi_Minh',0)}->>'version')='1'",True))
        check('other owner remains absent',act(b,f"({read}->>'version')='0'"))
        check('read owner is derived',act(a,f"({read}->>'owner_id')='{a}'"))
        check('blind repeated creation rejects',act(a,save('Asia/Ho_Chi_Minh',0)),state='40001')
        check('future version rejects',act(a,save('UTC',2)),state='40001')
        check('same zone no-op keeps version1',act(a,f"({save('Asia/Ho_Chi_Minh',1)}->>'version')='1'",True))
        from concurrent.futures import ThreadPoolExecutor
        def race(owner,zone,expected):
            try:
                query(act(owner,save(zone,expected),True));return 'ok'
            except AssertionError as error:
                assert re.search(r'ERROR:\s+40001\b',str(error)),str(error)
                return 'conflict'
        for race_owner,expected in [(a,1),(b,0)]:
            with ThreadPoolExecutor(max_workers=2) as pool:
                results=list(pool.map(lambda z:race(race_owner,z,expected),['Asia/Tokyo','Europe/Berlin']))
            assert sorted(results)==['conflict','ok'],results
            checks.append({'name':f'concurrent CAS owner {race_owner[0]} expected{expected}','status':'PASS'})
        check('owner A version2',act(a,f"({read}->>'version')='2'"))
        check('owner B version1',act(b,f"({read}->>'version')='1'"))
        check('direct client table access denied',act(a,'count(*) FROM noura_workout_preferences.account_defaults'),state='42501')
        check('internal validator not executable',act(a,"noura_workout_preferences.valid_zone('UTC')"),state='42501')
        check('public RPC remains invoker', "SELECT bool_and(NOT prosecdef) FROM pg_proc WHERE oid IN ('public.read_workout_timezone()'::regprocedure,'public.set_workout_timezone(text,integer)'::regprocedure)")
        check('private narrow helpers are definer', "SELECT bool_and(prosecdef) FROM pg_proc WHERE oid IN ('noura_workout_preferences.read_default()'::regprocedure,'noura_workout_preferences.set_default(text,integer)'::regprocedure)")
        current_zone=query(f"SELECT timezone_iana FROM noura_workout_preferences.account_defaults WHERE owner_id='{a}'")
        query(f"UPDATE noura_workout_preferences.account_defaults SET version=2147483647 WHERE owner_id='{a}'")
        check('max version permits no-op',act(a,f"({save(current_zone,2147483647)}->>'version')='2147483647'"))
        check('max version rejects overflow',act(a,save('UTC',2147483647)),state='22003')
        check('saved session date/zone untouched',"SELECT md5(row_to_json(w)::text) FROM public.workout_sessions w",sentinel)
        check('nutrition untouched',"SELECT md5(row_to_json(n)::text) FROM public.food_log_entries n",nutrition)
        check('reapply guard rejects',sql,state='P0001')
        query(f"DELETE FROM public.profiles WHERE id='{a}';")
        check('account delete cascades own preference',f"SELECT NOT EXISTS(SELECT 1 FROM noura_workout_preferences.account_defaults WHERE owner_id='{a}')")
        check('account delete preserves other preference',f"SELECT count(*)=1 FROM noura_workout_preferences.account_defaults WHERE owner_id='{b}'")
        print(f'PASS: {len(checks)} PostgreSQL checks',flush=True)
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
