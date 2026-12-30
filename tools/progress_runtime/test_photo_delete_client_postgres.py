"""New disposable loopback PG17 only; real SQL, synthetic actors and RAM Storage.
Never opens a hosted connection, reads a key, reuses a cluster or installs tools.
"""
import base64
import hashlib
import io
import json
import os
from pathlib import Path
import secrets
import socket
import subprocess
import sys
import uuid

ROOT = Path(__file__).resolve().parents[2]
PG = Path('C:/Users/naru miner/AppData/Local/NouraAI/validation/20261203-m2-postgres-runtime/pgsql/bin')
BASE = Path('C:/Users/naru miner/AppData/Local/NouraAI/validation/20261210-m3-photo-delete-sdk-offline')


def main():
    run = BASE / ('local-pg-' + uuid.uuid4().hex)
    run.mkdir(exist_ok=False)
    data = run / 'data'
    env = {k: v for k, v in os.environ.items() if k.upper() in {'PATH', 'SYSTEMROOT', 'SYSTEMDRIVE', 'WINDIR', 'TEMP', 'TMP', 'USERPROFILE', 'APPDATA', 'LOCALAPPDATA'}}
    password = secrets.token_urlsafe(32)
    env.update(PGPASSWORD=password, PGCONNECT_TIMEOUT='5', PGAPPNAME='noura_photo_delete_client_synthetic')
    flags = subprocess.CREATE_NO_WINDOW if os.name == 'nt' else 0
    with socket.socket() as sock:
        sock.bind(('127.0.0.1', 0))
        port = sock.getsockname()[1]
    checks = []
    started = passed = False
    names = ['progress_foundation_v01.sql', 'progress_media_grants_v01.sql', 'progress_photo_upload_intents.sql', 'progress_photo_upload_lookup.sql', 'progress_photo_erasure.sql', 'progress_photo_erasure_client_lookup.sql', 'progress_photo_erasure_client_http.mjs', 'progress_photo_erasure_ports.mjs', 'progress_media_artifact_ports.mjs', 'media_normalize_v01.py']
    inputs = [ROOT / 'supabase/proposals' / n for n in names] + [Path(__file__), ROOT / 'tools/progress_runtime/test_photo_erasure_postgres_flow.mjs']
    hashes = {str(p): hashlib.sha256(p.read_bytes()).hexdigest() for p in inputs}

    def tool(name, *args):
        path = run / (name + '-' + uuid.uuid4().hex + '.log')
        with path.open('wb') as output:
            result = subprocess.run([str(PG / (name + '.exe')), *args], env=env, stdout=output, stderr=subprocess.STDOUT, creationflags=flags, timeout=35)
        assert result.returncode == 0, (name, str(path))

    def query(sql, denied=False):
        result = subprocess.run([str(PG / 'psql.exe'), '-X', '-qAt', '-v', 'ON_ERROR_STOP=1', '-h', '127.0.0.1', '-p', str(port), '-U', 'postgres', '-d', 'postgres'], input='\\set VERBOSITY verbose\n' + sql, capture_output=True, text=True, encoding='utf-8', env=env, creationflags=flags, timeout=15)
        if denied:
            assert result.returncode != 0 and (denied if isinstance(denied, str) else '42501') in result.stderr, result.stderr
        else:
            assert result.returncode == 0, result.stderr
        return result.stdout.strip()

    def check(name, sql, denied=False):
        actual = query(sql, denied)
        if not denied:
            assert actual == 't', (name, actual)
        checks.append({'name': name, 'status': 'PASS'})

    uid = lambda n: f'00000000-0000-0000-0000-{n:012d}'
    a, s, b, t = map(uid, [101, 102, 201, 202])
    service = 'SET ROLE service_role;'
    exp = "extract(epoch FROM clock_timestamp()+interval '1 hour')::bigint"
    req = lambda owner=a, session=s, expiry=exp, confirm='true', ver=2, cmd=uid(303): f"noura_media_api.request_progress_photo_erasure('{owner}','{session}',{expiry},'{uid(103)}',{ver},'{cmd}',{confirm})"
    try:
        pw = run / 'local-bootstrap-password.tmp'
        pw.write_text(password, encoding='ascii')
        try:
            tool('initdb', '-D', str(data), '-U', 'postgres', '-A', 'scram-sha-256', '--pwfile=' + str(pw))
        finally:
            pw.unlink(missing_ok=True)
        tool('pg_ctl', '-D', str(data), '-l', str(run / 'server.log'), '-o', f'-h 127.0.0.1 -p {port}', '-w', 'start')
        started = True
        foundation = inputs[0].read_text(encoding='utf-8')
        def table(name):
            return 'CREATE TABLE noura_progress_private.' + name + ' (' + foundation.split('CREATE TABLE noura_progress_private.' + name + ' (', 1)[1].split('\n);', 1)[0] + '\n);'
        query('CREATE ROLE anon NOLOGIN;CREATE ROLE authenticated NOLOGIN;CREATE ROLE service_role NOLOGIN BYPASSRLS;CREATE SCHEMA auth;CREATE TABLE auth.users(id uuid PRIMARY KEY,is_anonymous boolean,deleted_at timestamptz,banned_until timestamptz);CREATE TABLE auth.sessions(id uuid PRIMARY KEY,user_id uuid,not_after timestamptz);CREATE TABLE public.profiles(id uuid PRIMARY KEY,onboarding_completed_at timestamptz,nickname text);CREATE SCHEMA noura_progress_private;' + table('photos') + table('account_preferences'))
        for sql in inputs[1:6]:
            query(sql.read_text(encoding='utf-8'))
        check('closed runtime denies erasure request', service + 'SELECT ' + req() + ';', True)
        client = lambda owner=a, session=s, expiry=exp, expected=2, command=uid(303), target=uid(103): f"noura_media_api.lookup_progress_photo_erasure_for_actor('{owner}','{session}',{expiry},'{target}',{expected},'{command}')"
        check('client lookup gate closed', service + 'SELECT ' + client() + ';', True)
        for role in ['anon', 'authenticated']:
            check(role + ' cannot use client lookup', f'SET ROLE {role};SELECT ' + client() + ';', True)

        for role in ['anon', 'authenticated']:
            check(role + ' cannot request erasure', f'SET ROLE {role};SELECT ' + req() + ';', True)
            check(role + ' cannot complete erasure', f"SET ROLE {role};SELECT noura_media_api.complete_progress_photo_erasure('{a}','{uid(103)}','{uid(303)}','{uid(304)}','{uid(305)}');", True)
        for table_name in ['photo_writer_fences', 'photo_erasure_jobs']:
            check('service cannot read ' + table_name, service + 'SELECT * FROM noura_media_private.' + table_name + ';', True)
        check('old API and helper claim grants withdrawn', "SELECT NOT has_function_privilege('service_role','noura_media_api.claim_progress_photo_upload(uuid,uuid,bigint,uuid,integer,text,integer,integer,integer,text,text)','EXECUTE') AND NOT has_function_privilege('service_role','noura_media_private.claim_photo_upload(uuid,uuid,bigint,uuid,integer,text,integer,integer,integer,text,text)','EXECUTE');")
        check('fence/job RLS enabled', "SELECT count(*)=2 AND bool_and(relrowsecurity) FROM pg_class WHERE oid IN ('noura_media_private.photo_writer_fences'::regclass,'noura_media_private.photo_erasure_jobs'::regclass);")
        for owner, session in [(a, s), (b, t)]:
            query(f"INSERT INTO auth.users VALUES('{owner}',false,NULL,NULL);INSERT INTO auth.sessions VALUES('{session}','{owner}',NULL);INSERT INTO public.profiles VALUES('{owner}',now(),'Synthetic');INSERT INTO noura_progress_private.account_preferences(owner_id,timezone_iana,version) VALUES('{owner}','UTC',1);")
        query('UPDATE noura_media_private.runtime_config SET enabled=true;')
        check('missing photo cannot erase', service + 'SELECT ' + req() + ' IS NULL;')
        sys.path.insert(0, str(ROOT / 'supabase/proposals'))
        from media_normalize_v01 import normalize_in_worker
        from PIL import Image
        image = Image.new('RGB', (21, 13), 'green')
        buf = io.BytesIO()
        image.save(buf, format='PNG')
        image.close()
        descriptor, jpeg = normalize_in_worker(buf.getvalue())
        query(f"INSERT INTO noura_media_private.normalizer_builds VALUES('{descriptor['normalizer_build_sha256']}','noura-photo-proposal-v01',true);")
        child_env = {**env, 'NOURA_SYNTHETIC_LOCAL_PG': '1', 'NOURA_SYNTHETIC_LOCAL_PG_PORT': str(port)}
        child = subprocess.run(['node', str(inputs[-1])], input=json.dumps({'descriptor': descriptor, 'jpeg': base64.b64encode(jpeg).decode(), 'owner': a, 'session': s}), capture_output=True, text=True, encoding='utf-8', env=child_env, creationflags=flags, timeout=60)
        (run / 'erasure-sql-flow.log').write_text(child.stdout + child.stderr, encoding='utf-8')
        assert child.returncode == 0, child.stderr
        flow = json.loads(child.stdout)
        assert flow['status'] == 'PASS'
        checks.extend(flow['checks'])
        check('client sees completed proof bound to original request version', service + "SELECT v->>'kind'='NOURA_PHOTO_ERASURE_LOOKUP_V1' AND v->>'state'='deleted' AND (v->>'absence_verified')::boolean AND (v->>'expected_version')::int=2 AND (v->>'version')::int=4 FROM (SELECT " + client() + " v) x;")
        for name, call in [('B denied client lookup', client(b,t)), ('foreign session denied client lookup', client(a,t)), ('expired JWT denied client lookup', client(expiry='1')), ('wrong expected version denied', client(expected=1)), ('wrong command denied', client(command=uid(999))), ('unknown job is not recreated', client(target=uid(999)))]:
            check(name, service + 'SELECT ' + call + ' IS NULL;')
        before_read = query("SELECT row_to_json(j)::text FROM noura_media_private.photo_erasure_jobs j ORDER BY photo_id;")
        check('pending writer cannot be reported absent to client', service + "SELECT v->>'state'='delete_pending' AND NOT (v->>'absence_verified')::boolean AND (v->>'version')::int=3 FROM (SELECT " + client(target=uid(106),command=uid(306)) + " v) x;")
        assert before_read == query("SELECT row_to_json(j)::text FROM noura_media_private.photo_erasure_jobs j ORDER BY photo_id;")
        checks.append({'name':'client lookup changes no erasure journal/dispatch state','status':'PASS'})
        query(f"UPDATE public.profiles SET onboarding_completed_at=NULL WHERE id='{a}';")
        check('incomplete profile denied client lookup', service + 'SELECT ' + client() + ' IS NULL;')
        query(f"UPDATE public.profiles SET onboarding_completed_at=now() WHERE id='{a}';")
        # Wait behind the actual owner lock until short synthetic JWT expires.
        args = [str(PG/'psql.exe'),'-X','-qAt','-v','ON_ERROR_STOP=1','-h','127.0.0.1','-p',str(port),'-U','postgres','-d','postgres']
        lock = subprocess.Popen(args,stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True,encoding='utf-8',env=env,creationflags=flags)
        lock.stdin.write(f"BEGIN;SELECT pg_advisory_xact_lock(hashtextextended('noura-photo-upload:{a}',0));SELECT pg_sleep(2.0);COMMIT;\n")
        lock.stdin.close()
        assert lock.stdout.readline() == '\n'
        check('client lookup rechecks expired JWT after owner-lock wait', service + 'SELECT ' + client(expiry="extract(epoch FROM clock_timestamp()+interval '1 second')::bigint") + ' IS NULL;')
        lock.wait(timeout=10)
        assert lock.returncode == 0, lock.stderr.read()

        for name, call in [('B cannot erase A', req(b, t)), ('wrong session', req(a, t)), ('expired JWT', req(expiry='1')), ('confirmation required', req(confirm='false')), ('CAS required', req(ver=1)), ('different command rejected', req(cmd=uid(999)))]:
            check(name, service + 'SELECT ' + call + ' IS NULL;')
        query(f"UPDATE auth.sessions SET not_after=now()-interval '1 second' WHERE id='{s}';")
        check('expired session cannot request even an idempotent replay', service + 'SELECT ' + req() + ' IS NULL;')
        check('metadata retention starts at verified absence', "SELECT count(*)>=3 AND bool_and(retain_until>=absence_verified_at+interval '30 days') FROM noura_media_private.photo_erasure_jobs WHERE absence_verified_at IS NOT NULL;")
        check('NULL cannot bypass completed retention CHECK', f"UPDATE noura_media_private.photo_erasure_jobs SET retain_until=NULL WHERE photo_id='{uid(103)}';", '23514')
        check('retention cannot be shortened below 30 days', f"UPDATE noura_media_private.photo_erasure_jobs SET retain_until=absence_verified_at+interval '29 days' WHERE photo_id='{uid(103)}';", '23514')
        check('unresolved writer has neither proof nor quota release', f"SELECT p.state='delete_pending' AND j.absence_verified_at IS NULL AND e.retain_until IS NULL FROM noura_progress_private.photos p JOIN noura_media_private.photo_upload_jobs j ON j.photo_id=p.id JOIN noura_media_private.photo_erasure_jobs e ON e.photo_id=p.id WHERE p.id='{uid(106)}';")
        query(f"UPDATE noura_media_private.photo_erasure_jobs SET requested_at=now()-interval '25 hours' WHERE photo_id='{uid(106)}';")
        check('overdue is status only, never expiry proof', service + f"SELECT (noura_media_api.lookup_progress_photo_erasure('{a}','{uid(106)}','{uid(306)}')->>'overdue')::boolean;")
        query(f"UPDATE noura_progress_private.photos SET state='deleted',version=4 WHERE id='{uid(109)}';")
        check('photo state alone cannot forge completed deletion', service + f"SELECT noura_media_api.lookup_progress_photo_erasure('{a}','{uid(109)}','{uid(309)}') IS NULL;")
        query(f"UPDATE noura_progress_private.photos SET state='delete_pending',version=3 WHERE id='{uid(109)}';")
        assert all(hashlib.sha256(Path(p).read_bytes()).hexdigest() == h for p, h in hashes.items())
        passed = True
    finally:
        if started:
            tool('pg_ctl', '-D', str(data), '-m', 'fast', '-w', 'stop')
        (run / 'settled.json').write_text(json.dumps({'passed': passed, 'cluster_stopped': started, 'checks_completed': len(checks)}) + '\n', encoding='utf-8')
    result = {'status': 'PASS', 'checks': checks, 'inputs_sha256': hashes, 'cluster_stopped': started, 'DEV_Auth_Storage_calls': 0, 'Storage': 'SIMULATED_RAM'}
    (run / 'result.json').write_text(json.dumps(result, indent=2) + '\n', encoding='utf-8')
    print(json.dumps({'status': 'PASS', 'checks': len(checks), 'cluster': str(run), 'no_DEV_Auth_Storage': True}))


if __name__ == '__main__':
    main()
