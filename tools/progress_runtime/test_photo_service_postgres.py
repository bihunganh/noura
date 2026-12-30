"""Disposable local PG17 + pinned codec + RAM-only Auth/Storage, never DEV.
No key collection, hosted connection, dependency install or Android operation.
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
BASE = Path('C:/Users/naru miner/AppData/Local/NouraAI/validation/20261210-m3-photo-service-android-offline')


def main():
    run = BASE / ('local-pg-' + uuid.uuid4().hex)
    run.mkdir(exist_ok=False)
    data = run / 'data'
    env = {k: v for k, v in os.environ.items() if k.upper() in {'PATH', 'SYSTEMROOT', 'SYSTEMDRIVE', 'WINDIR', 'TEMP', 'TMP', 'USERPROFILE', 'APPDATA', 'LOCALAPPDATA'}}
    password = secrets.token_urlsafe(32)
    env.update(PGPASSWORD=password, PGCONNECT_TIMEOUT='5', PGAPPNAME='noura_photo_service_synthetic')
    flags = subprocess.CREATE_NO_WINDOW if os.name == 'nt' else 0
    with socket.socket() as sock:
        sock.bind(('127.0.0.1', 0))
        port = sock.getsockname()[1]
    started = False
    passed = False
    inputs = [ROOT / 'supabase/proposals' / n for n in ['progress_foundation_v01.sql', 'progress_media_grants_v01.sql', 'progress_photo_upload_intents.sql', 'progress_photo_upload_lookup.sql', 'progress_photo_erasure.sql', 'progress_photo_erasure_client_lookup.sql', 'progress_media_private_rpc.mjs', 'progress_photo_service.mjs']]
    inputs += [Path(__file__), ROOT / 'tools/progress_runtime/test_photo_service_postgres_flow.mjs']
    hashes = {str(p): hashlib.sha256(p.read_bytes()).hexdigest() for p in inputs}

    def tool(name, *args):
        with (run / (name + '.log')).open('ab') as out:
            p = subprocess.run([str(PG / (name + '.exe')), *args], env=env, stdout=out, stderr=subprocess.STDOUT, creationflags=flags, timeout=40)
        assert p.returncode == 0, name

    def query(sql):
        p = subprocess.run([str(PG / 'psql.exe'), '-X', '-qAt', '-v', 'ON_ERROR_STOP=1', '-h', '127.0.0.1', '-p', str(port), '-U', 'postgres', '-d', 'postgres'], input=sql, capture_output=True, text=True, encoding='utf-8', env=env, creationflags=flags, timeout=20)
        assert p.returncode == 0, p.stderr
        return p.stdout.strip()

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
        for p in inputs[1:6]:
            query(p.read_text(encoding='utf-8'))
        uid = lambda n: f'00000000-0000-0000-0000-{n:012d}'
        for owner, session in [(uid(101), uid(102)), (uid(201), uid(202))]:
            query(f"INSERT INTO auth.users VALUES('{owner}',false,NULL,NULL);INSERT INTO auth.sessions VALUES('{session}','{owner}',NULL);INSERT INTO public.profiles VALUES('{owner}',now(),'Synthetic');INSERT INTO noura_progress_private.account_preferences(owner_id,timezone_iana,version) VALUES('{owner}','UTC',1);")
        sys.path.insert(0, str(ROOT / 'supabase/proposals'))
        from media_normalize_v01 import normalize_in_worker
        from PIL import Image
        buf = io.BytesIO()
        with Image.new('RGB', (21, 13), 'green') as image:
            image.save(buf, format='PNG')
        descriptor, jpeg = normalize_in_worker(buf.getvalue())
        query(f"INSERT INTO noura_media_private.normalizer_builds VALUES('{descriptor['normalizer_build_sha256']}','noura-photo-proposal-v01',true);")
        child_env = {**env, 'NOURA_SYNTHETIC_LOCAL_PG': '1', 'NOURA_SYNTHETIC_LOCAL_PG_PORT': str(port)}
        seed = {'descriptor': descriptor, 'jpeg': base64.b64encode(jpeg).decode(), 'original': base64.b64encode(buf.getvalue()).decode(), 'owner': uid(101), 'session': uid(102), 'other': uid(201), 'otherSession': uid(202), 'date': query('SELECT current_date;'), 'python': sys.executable}
        p = subprocess.run(['node', str(inputs[-1])], input=json.dumps(seed), capture_output=True, text=True, encoding='utf-8', env=child_env, creationflags=flags, timeout=90)
        (run / 'service-flow.log').write_text(p.stdout + p.stderr, encoding='utf-8')
        assert p.returncode == 0, str(run / 'service-flow.log')
        result = json.loads(p.stdout)
        assert result['status'] == 'PASS' and result['hosted_calls'] == 0
        assert all(hashlib.sha256(p.read_bytes()).hexdigest() == h for p, h in ((Path(n), h) for n, h in hashes.items()))
        passed = True
        (run / 'results.json').write_text(json.dumps({'status': 'PASS', 'source_sha256': hashes, 'checks': result['checks'], 'scope': 'LOCAL_PG_REAL_SQL_PINNED_CODEC_SYNTHETIC_AUTH_RAM_STORAGE_NOT_DEV_ANDROID', 'hosted_calls': 0}, indent=2) + '\n', encoding='utf-8')
        print(json.dumps({'status': 'PASS', 'checks': len(result['checks']), 'evidence': str(run)}))
    finally:
        if started:
            tool('pg_ctl', '-D', str(data), '-m', 'immediate', '-w', 'stop')
        if not passed:
            (run / 'FAILED').write_text('See immutable local logs; no live acceptance.\n', encoding='utf-8')


if __name__ == '__main__':
    main()
