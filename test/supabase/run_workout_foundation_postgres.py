"""Disposable PostgreSQL 17 foundation checks; stdlib only, NEVER remote.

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
    proposal = root / 'supabase/proposals/20261202000100_workout_foundation.sql'
    sql = proposal.read_text(encoding='utf-8-sig')
    run = args.run_dir.resolve() / ('cluster-' + uuid.uuid4().hex)
    run.mkdir(parents=True)
    data = run / 'data'
    pg_bin = args.pg_bin.resolve()
    env = {k: v for k, v in os.environ.items() if not k.upper().startswith('PG')}
    password = secrets.token_urlsafe(32)
    env.update(PGPASSWORD=password, PGCONNECT_TIMEOUT='5', PGAPPNAME='noura_local_foundation_test')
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

    def absent():
        return query("SELECT to_regnamespace('noura_workout_private') IS NULL AND NOT EXISTS "
                     "(SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace "
                     "WHERE n.nspname='public' AND starts_with(c.relname,'workout_'));") == 't'

    def as_role(role, text, owner=''):
        return f"BEGIN; SET LOCAL ROLE {role}; SET LOCAL request.jwt.claim.sub='{owner}'; {text}; ROLLBACK;"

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
          GRANT USAGE ON SCHEMA public TO anon, authenticated;
          ALTER DEFAULT PRIVILEGES FOR ROLE postgres GRANT ALL ON TABLES TO anon, authenticated;
          ALTER DEFAULT PRIVILEGES FOR ROLE postgres GRANT ALL ON TABLES TO PUBLIC;
          CREATE SCHEMA auth;
          CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS
          $$ SELECT nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
          GRANT USAGE ON SCHEMA auth TO anon, authenticated;
          CREATE TABLE public.food_log_entries(id integer PRIMARY KEY, marker text);
          INSERT INTO public.food_log_entries VALUES(1,'synthetic nutrition sentinel');
          ALTER TABLE public.food_log_entries ENABLE ROW LEVEL SECURITY;
        """)
        check('missing prerequisite aborts', sql, state='P0001')
        assert absent()
        query('CREATE TABLE public.profiles(id uuid PRIMARY KEY);')
        check('non-admin apply rejected', 'SET ROLE authenticated; ' + sql, state='P0001')
        assert absent()
        baseline = query("SELECT md5(row_to_json(f)::text) FROM public.food_log_entries f;")
        for name, create, drop in [
            ('relation', 'CREATE TABLE public.workout_collision(id int)', 'DROP TABLE public.workout_collision'),
            ('function', 'CREATE FUNCTION public.workout_collision() RETURNS int LANGUAGE sql AS $$ SELECT 1 $$',
             'DROP FUNCTION public.workout_collision()'),
            ('schema', 'CREATE SCHEMA noura_workout_private', 'DROP SCHEMA noura_workout_private'),
        ]:
            query(create + ';')
            check(name + ' collision aborts', sql, state='P0001')
            query(drop + ';')
            assert absent()
        assert sql.rstrip().endswith('COMMIT;')
        check('late failure rolls back entire foundation', sql.rstrip()[:-len('COMMIT;')] +
              'SELECT 1/0; COMMIT;', state='22012')
        assert absent()
        check('exact proposal applies', sql, expected='')
        tables = ['workout_exercises', 'workout_exercise_bases', 'workout_sessions',
                  'workout_session_exercises', 'workout_sets']
        internal = ['workout_previews', 'workout_mutation_receipts']
        qualified = ['public.' + t for t in tables] + ['noura_workout_private.' + t for t in internal]
        check('seven RLS tables', "SELECT count(*)=7 AND bool_and(c.relrowsecurity) FROM pg_class c "
              "JOIN pg_namespace n ON n.oid=c.relnamespace WHERE c.relkind='r' AND "
              "((n.nspname='public' AND starts_with(c.relname,'workout_')) OR n.nspname='noura_workout_private')")
        check('five SELECT policies', "SELECT count(*)=5 AND bool_and(cmd='SELECT' AND roles=ARRAY['authenticated']::name[]) "
              "FROM pg_policies WHERE starts_with(tablename,'workout_')")
        for table in qualified:
            check('initial empty ' + table, f'SELECT count(*)=0 FROM {table}')
            for role in ['anon', 'authenticated']:
                for privilege in ['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER', 'MAINTAIN']:
                    allow = role == 'authenticated' and privilege == 'SELECT' and table.startswith('public.')
                    check(f'ACL {role} {privilege} {table}',
                          f"SELECT has_table_privilege('{role}','{table}','{privilege}')", 't' if allow else 'f')
        check('no private schema usage', "SELECT NOT has_schema_privilege('anon','noura_workout_private','USAGE') "
              "AND NOT has_schema_privilege('authenticated','noura_workout_private','USAGE')")
        a, b = '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000002'
        sa, sb = '10000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000002'
        ea, eb, ec = [f'20000000-0000-0000-0000-00000000000{i}' for i in range(1, 4)]
        query(f"""
          INSERT INTO public.profiles VALUES('{a}'),('{b}');
          INSERT INTO public.workout_exercises(id,display_name,catalog_version,retired)
            VALUES('fixture-external','Synthetic external','fixture-v1',false),
                  ('fixture-body','Synthetic body','fixture-v1',false),
                  ('fixture-retired','Synthetic retired','fixture-v1',true);
          INSERT INTO public.workout_exercise_bases(exercise_id,id,basis_label,load_mode,allowed_sides,retired)
            VALUES('fixture-external','total','Total','externalTotal',ARRAY['bilateral'],false),
                  ('fixture-external','old','Old','externalTotal',ARRAY['bilateral'],true),
                  ('fixture-body','reps','Reps','repsOnly',ARRAY['bilateral'],false),
                  ('fixture-retired','total','Total','externalTotal',ARRAY['bilateral'],false);
          INSERT INTO public.workout_sessions(id,owner_id,workout_date,timezone_iana,status)
            VALUES('{sa}','{a}','2026-12-03','Asia/Ho_Chi_Minh','draft'),
                  ('{sb}','{b}','2026-12-03','Asia/Ho_Chi_Minh','draft');
          INSERT INTO public.workout_session_exercises(id,owner_id,session_id,exercise_id,basis_id,
              display_name_snapshot,catalog_version_snapshot,load_mode_snapshot,side,position)
            VALUES('{ea}','{a}','{sa}','fixture-external','total','Original label','fixture-v1','externalTotal','bilateral',0),
                  ('{eb}','{b}','{sb}','fixture-external','total','Original label','fixture-v1','externalTotal','bilateral',0),
                  ('{ec}','{a}','{sa}','fixture-body','reps','Original body','fixture-v1','repsOnly','bilateral',1);
          INSERT INTO public.workout_sets(owner_id,session_id,entry_id,load_mode,kind,performed,load_kg,reps,position)
            VALUES('{a}','{sa}','{ea}','externalTotal','working',true,85,5,0),
                  ('{b}','{sb}','{eb}','externalTotal','working',true,40,5,0),
                  ('{a}','{sa}','{ec}','repsOnly','working',true,NULL,12,0);
        """)
        for owner in [a, b, a, '']:
            for table in tables[2:]:
                check(f'RLS owner {owner or "absent"} {table}', as_role('authenticated',
                      f"SELECT count(*)={0 if not owner else (1 if table=='workout_sessions' or owner==b else 2)} "
                      f"AND coalesce(bool_and(owner_id='{owner or a}'),true) FROM public.{table}", owner))
        check('active exercise filter', as_role('authenticated', 'SELECT count(*)=2 FROM public.workout_exercises', a))
        check('active basis and active parent filter', as_role('authenticated', 'SELECT count(*)=2 FROM public.workout_exercise_bases', a))
        for table in qualified:
            check('anon denied ' + table, as_role('anon', f'SELECT * FROM {table}'), state='42501')
            for operation in ['INSERT INTO ' + table + ' DEFAULT VALUES',
                              'UPDATE ' + table + ' SET ' + ('id=id' if table not in qualified[-1:] else 'operation=operation'),
                              'DELETE FROM ' + table]:
                check('authenticated denied ' + operation.split()[0] + ' ' + table,
                      as_role('authenticated', operation, a), state='42501')

        def set_insert(owner=a, session=sa, entry=ea, mode='externalTotal', load='10', reps='5', position=1):
            return ("INSERT INTO public.workout_sets(owner_id,session_id,entry_id,load_mode,kind,performed,load_kg,reps,position) "
                    f"VALUES('{owner}','{session}','{entry}','{mode}','working',true,{load},{reps},{position});")

        check('cross owner FK rejects', set_insert(owner=b), state='23503')
        check('cross session FK rejects', set_insert(session=sb), state='23503')
        check('entry mode FK rejects', set_insert(mode='repsOnly', load='NULL'), state='23503')
        for load in ['0', '-1', '1000.01', "'NaN'", "'Infinity'"]:
            check('invalid external load ' + load, set_insert(load=load), state='22003' if load == "'Infinity'" else '23514')
        for reps in ['0', '-1', '1001']:
            check('invalid reps ' + reps, set_insert(reps=reps), state='23514')
        check('bodyweight rejects external load', set_insert(entry=ec, mode='repsOnly'), state='23514')
        check('duplicate set position rejects', set_insert(position=0), state='23505')
        check('out of bounds position rejects', set_insert(position=100), state='23514')
        check('partial external draft accepted', set_insert(load='NULL', reps='NULL'), expected='')
        check('raw precision needs future RPC', set_insert(load='1.234', position=2) +
              f"SELECT load_kg=1.23 FROM public.workout_sets WHERE entry_id='{ea}' AND position=2")
        for sides in ["ARRAY[]::text[]", "ARRAY['left','left']", "ARRAY['unknown']", "ARRAY['left',NULL]"]:
            check('invalid allowed sides ' + sides,
                  f"UPDATE public.workout_exercise_bases SET allowed_sides={sides} WHERE exercise_id='fixture-body'", state='23514')
        query("UPDATE public.workout_exercises SET display_name='New name',catalog_version='fixture-v2',retired=true WHERE id='fixture-external';")
        check('historical snapshot retained', f"SELECT display_name_snapshot='Original label' AND catalog_version_snapshot='fixture-v1' "
              f"FROM public.workout_session_exercises WHERE id='{ea}'")
        check('catalog deletion restricted', "DELETE FROM public.workout_exercises WHERE id='fixture-external'", state='23503')
        key = '30000000-0000-0000-0000-000000000001'
        preview = ("INSERT INTO noura_workout_private.workout_previews(owner_id,command_key,contract_version,canonical_envelope,warning_signature,issued_at,expires_at) "
                   f"VALUES('{a}','{key}','noura-workout-v2','{{}}','[]',now(),now()+interval '{{ttl}}');")
        check('preview over TTL rejected', preview.replace('{ttl}', '6 minutes'), state='23514')
        check('preview zero TTL rejected', preview.replace('{ttl}', '0 minutes'), state='23514')
        check('preview valid', preview.replace('{ttl}', '5 minutes'), expected='')
        check('preview key unique', preview.replace('{ttl}', '5 minutes'), state='23505')
        check('preview malformed JSON rejected', preview.replace('{ttl}', '5 minutes').replace("'{}'", "'{bad'"), state='22P02')
        check('preview scalar envelope rejected', preview.replace('{ttl}', '5 minutes').replace("'{}'", "'1'"), state='23514')
        receipt = ("INSERT INTO noura_workout_private.workout_mutation_receipts(owner_id,command_key,operation,contract_version,canonical_envelope,original_response) "
                   f"VALUES('{a}','{key}','save_session','noura-workout-v2','{{}}','{{}}');")
        check('receipt valid', receipt, expected='')
        check('receipt key unique', receipt, state='23505')
        check('receipt scalar response rejected', receipt.replace("'{}');", "'1');"), state='23514')
        query(f"DELETE FROM noura_workout_private.workout_previews WHERE owner_id='{a}'; DELETE FROM public.workout_sessions WHERE id='{sa}';")
        check('receipt survives preview/session deletion', 'SELECT count(*)=1 FROM noura_workout_private.workout_mutation_receipts')
        check('session children cascade owner A only', f"SELECT count(*)=1 AND bool_and(owner_id='{b}') FROM public.workout_sets")
        query(f"DELETE FROM public.profiles WHERE id='{a}';")
        check('account removal cascades own receipts', 'SELECT count(*)=0 FROM noura_workout_private.workout_mutation_receipts')
        check('other account session retained', f"SELECT count(*)=1 AND bool_and(owner_id='{b}') FROM public.workout_sessions")
        check('reapply guard rejects', sql, state='P0001')
        check('Nutrition synthetic sentinel unchanged', "SELECT md5(row_to_json(f)::text) FROM public.food_log_entries f", baseline)
        check('Nutrition RLS unchanged', "SELECT relrowsecurity FROM pg_class WHERE oid='public.food_log_entries'::regclass")
        print(f'PASS: {len(checks)} PostgreSQL checks', flush=True)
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
