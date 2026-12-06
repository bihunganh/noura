"""Disposable PostgreSQL 17 read snapshot checks; stdlib only, NEVER remote.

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
    proposal = root / 'supabase/proposals/20261204000300_workout_reads.sql'
    sql = proposal.read_text(encoding='utf-8-sig')
    run = args.run_dir.resolve() / ('cluster-' + uuid.uuid4().hex)
    run.mkdir(parents=True)
    data = run / 'data'
    pg_bin = args.pg_bin.resolve()
    env = {k: v for k, v in os.environ.items() if not k.upper().startswith('PG')}
    password = secrets.token_urlsafe(32)
    env.update(PGPASSWORD=password, PGCONNECT_TIMEOUT='5', PGAPPNAME='noura_local_workout_reads_test')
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
          ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
          GRANT SELECT ON public.profiles TO authenticated;
          CREATE POLICY profile_owner ON public.profiles FOR SELECT TO authenticated USING(id=auth.uid());
          CREATE TABLE public.food_log_entries(id integer,marker text);
          INSERT INTO public.food_log_entries VALUES(1,'nutrition unchanged');""")
        check('missing prerequisites rejects',sql,state='P0001')
        for name in ['20261202000100_workout_foundation.sql','20261204000100_workout_timezone_preference.sql']:
            query((root/'supabase/proposals'/name).read_text(encoding='utf-8-sig'))
        a='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'; b='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'; c='cccccccc-cccc-4ccc-8ccc-cccccccccccc'
        n='11111111-1111-4111-8111-111111111111'; sid='00000000-0000-4000-8000-000000000001'
        query(f"INSERT INTO public.profiles VALUES('{a}',now(),'Noura A'),('{b}',now(),'Noura B'),('{c}',NULL,'Incomplete');")
        query(f"""INSERT INTO public.workout_exercises(id,display_name,catalog_version) VALUES('bench','Stored exercise','rev-1');
          INSERT INTO public.workout_exercise_bases VALUES('bench','total','Total','externalTotal',ARRAY['bilateral'],false);
          INSERT INTO public.workout_sessions(id,owner_id,workout_date,timezone_iana,status,title,created_at) VALUES
          ('{sid}','{a}','2026-12-02','UTC','completed','First','2026-12-02Z'),
          ('00000000-0000-4000-8000-000000000002','{a}','2026-12-01','UTC','completed','Second','2026-12-01Z'),
          ('00000000-0000-4000-8000-000000000003','{b}','2026-12-03','UTC','completed','Foreign','2026-12-03Z'),
          ('00000000-0000-4000-8000-000000000004','{a}','2026-12-04','UTC','draft','Partial','2026-12-04Z');
          INSERT INTO public.workout_session_exercises(id,owner_id,session_id,exercise_id,basis_id,display_name_snapshot,catalog_version_snapshot,load_mode_snapshot,side,position)
          SELECT gen_random_uuid(),owner_id,id,'bench','total','Historical name','rev-1','externalTotal','bilateral',0 FROM public.workout_sessions;
          INSERT INTO public.workout_sets(owner_id,session_id,entry_id,load_mode,kind,performed,load_kg,reps,position)
          SELECT owner_id,session_id,id,'externalTotal','working',true,80.00,8,0 FROM public.workout_session_exercises;""")
        nutrition=query("SELECT md5(row_to_json(n)::text) FROM public.food_log_entries n")
        fingerprint=query("SELECT md5(string_agg(row_to_json(s)::text,'' ORDER BY id)) FROM public.workout_sessions s")
        check('apply read proposal',sql,expected='')
        def act(owner,expr,role='authenticated'):
            return f"BEGIN;SET LOCAL ROLE {role};SET LOCAL request.jwt.claim.sub='{owner}';SELECT {expr};ROLLBACK;"
        rpc=f"public.read_workout_snapshot(NULL,NULL,NULL,NULL,'{n}')"
        load=f"public.read_workout_snapshot('{sid}',NULL,NULL,NULL,'{n}')"
        for role in ['anon','authenticated']:
            for name,signature in [('snapshot','public.read_workout_snapshot(uuid,date,date,text,uuid)'),('zones','public.read_workout_timezone_options()')]:
                check(role+' '+name+' ACL',f"SELECT has_function_privilege('{role}','{signature}','EXECUTE')={'true' if role=='authenticated' else 'false'}")
        check('anonymous denied',act(a,rpc,'anon'),state='42501')
        check('missing identity denied',act('',rpc),state='28000')
        check('incomplete profile denied',act(c,rpc),state='42501')
        check('owner A count',act(a,f"({rpc}->>'total_sessions')='2'"))
        check('owner B count',act(b,f"({rpc}->>'total_sessions')='1'"))
        check('nonce echoed',act(a,f"({rpc}->>'request_nonce')='{n}'"))
        check('owner bound',act(b,f"({rpc}->>'owner_id')='{b}'"))
        check('private session hidden',act(b,f"({load}->>'total_sessions')='0'"))
        check('session ID stable',act(a,f"({load}#>>'{{sessions,0,draft,id}}')='{sid}'"))
        check('nested children complete',act(a,f"({load}#>>'{{sessions,0,draft,exercises,0,sets,0,reps}}')='8'"))
        check('kg wire string exact',act(a,f"jsonb_typeof({load}#>'{{sessions,0,draft,exercises,0,sets,0,load}}')='string' AND ({load}#>>'{{sessions,0,draft,exercises,0,sets,0,load}}')='80.00'"))
        check('audit from storage',act(a,f"({load}#>>'{{sessions,0,created_at}}')::timestamptz='2026-12-02Z'::timestamptz"))
        check('date ordering',act(a,f"({rpc}#>>'{{sessions,1,draft,date}}')='2026-12-01'"))
        for args,label,state in [(f"NULL,NULL,NULL,NULL,NULL",'null nonce','22023'),(f"NULL,'2026-12-01',NULL,NULL,'{n}'",'unpaired dates','22023'),(f"NULL,'2026-12-03','2026-12-01',NULL,'{n}'",'reversed dates','22023'),(f"NULL,'infinity','infinity',NULL,'{n}'",'infinite dates','22023'),(f"NULL,NULL,NULL,' bad','{n}'",'invalid exercise','22023'),(f"'{sid}','2026-12-01','2026-12-03',NULL,'{n}'",'mixed scope','22023')]:
            check(label,act(a,f'public.read_workout_snapshot({args})'),state=state)
        filtered=f"public.read_workout_snapshot(NULL,'2026-12-02','2026-12-02','bench','{n}')"
        check('paired date and exercise scope',act(a,f"({filtered}->>'total_sessions')='1'"))
        check('unknown exercise empty',act(a,f"(public.read_workout_snapshot(NULL,NULL,NULL,'unknown','{n}')->>'total_sessions')='0'"))
        query("UPDATE public.workout_exercises SET retired=true,display_name='Renamed',catalog_version='rev-2'")
        check('retired catalog keeps stored snapshot',act(a,f"({load}#>>'{{sessions,0,draft,exercises,0,display_name}}')='Historical name' AND ({load}#>>'{{sessions,0,draft,exercises,0,catalog_version}}')='rev-1'"))
        zones='public.read_workout_timezone_options()'
        check('timezone options authenticated',act(a,f"({zones}->>'owner_id')='{a}' AND ({zones}->'zones') ? 'UTC' AND ({zones}->'zones') ? 'Asia/Ho_Chi_Minh'"))
        check('zones incomplete denied',act(c,zones),state='42501')
        check('zones anonymous denied',act(a,zones,'anon'),state='42501')
        check('no DML rights expanded',"SELECT NOT has_table_privilege('authenticated','public.workout_sessions','INSERT,UPDATE,DELETE')")
        check('no public receipt rights expanded',"SELECT NOT has_table_privilege('authenticated','noura_workout_private.workout_mutation_receipts','SELECT')")
        check('Workout unchanged',"SELECT md5(string_agg(row_to_json(s)::text,'' ORDER BY id)) FROM public.workout_sessions s",fingerprint)
        check('Nutrition unchanged',"SELECT md5(row_to_json(n)::text) FROM public.food_log_entries n",nutrition)
        query(f"INSERT INTO public.workout_sessions(owner_id,workout_date,timezone_iana,status) SELECT '{a}','2026-01-01','UTC','completed' FROM generate_series(1,999)")
        check('over1000 rejects instead of truncation',act(a,rpc),state='54000')
        check('narrow scope still available',act(a,f"({filtered}->>'total_sessions')='1'"))
        check('reapply stops',sql,state='P0001')
        print(f'PASS: {len(checks)} PostgreSQL read checks',flush=True)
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
