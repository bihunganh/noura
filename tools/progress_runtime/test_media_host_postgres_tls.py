"""New loopback-only PG17/TLS fixtures. No DEV, real credentials or Linux runtime.
Certificates/passwords below are generated synthetic local test material only.
"""
import datetime as dt
import hashlib
import json
import os
from pathlib import Path
import secrets
import socket
import subprocess
import sys
import uuid
from cryptography import x509
from cryptography.x509.oid import NameOID
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import rsa

ROOT = Path(__file__).resolve().parents[2]
BASE = Path('C:/Users/naru miner/AppData/Local/NouraAI/validation/20261210-m3-host-offline-build-v01')
PG = Path('C:/Users/naru miner/AppData/Local/NouraAI/validation/20261203-m2-postgres-runtime/pgsql/bin')
HOST = 'db.wuhxwgbhioooibquvbrt.supabase.co'


def certificate(issuer=None, issuer_key=None, *, ca=False, expired=False):
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    subject = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, 'NOURA synthetic local test CA' if ca else HOST)])
    now = dt.datetime.now(dt.timezone.utc)
    cert = (x509.CertificateBuilder().subject_name(subject).issuer_name(issuer or subject)
            .public_key(key.public_key()).serial_number(x509.random_serial_number())
            .not_valid_before(now - dt.timedelta(days=3 if expired else 1))
            .not_valid_after(now - dt.timedelta(days=1) if expired else now + dt.timedelta(days=2))
            .add_extension(x509.BasicConstraints(ca=ca, path_length=None), critical=True))
    if not ca:
        cert = cert.add_extension(x509.SubjectAlternativeName([x509.DNSName(HOST)]), critical=False)
    result = cert.sign(issuer_key or key, hashes.SHA256())
    return key, result


def main():
    run = BASE / ('tls-pg-' + uuid.uuid4().hex)
    run.mkdir(exist_ok=False)
    data = run / 'data'
    flags = subprocess.CREATE_NO_WINDOW if os.name == 'nt' else 0
    env = {k: v for k, v in os.environ.items() if k.upper() in {'PATH', 'SYSTEMROOT', 'SYSTEMDRIVE', 'WINDIR', 'TEMP', 'TMP', 'USERPROFILE', 'APPDATA', 'LOCALAPPDATA'}}
    password = secrets.token_urlsafe(32)
    pg_env = {**env, 'PGPASSWORD': password, 'PGCONNECT_TIMEOUT': '5'}
    with socket.socket() as s:
        s.bind(('127.0.0.1', 0))
        port = s.getsockname()[1]
    started = passed = False
    checks = []
    ca_key, ca_cert = certificate(ca=True)
    _, wrong_ca = certificate(ca=True)
    server_key, server_cert = certificate(ca_cert.subject, ca_key)
    expired_key, expired_cert = certificate(ca_cert.subject, ca_key, expired=True)
    pem = lambda cert: cert.public_bytes(serialization.Encoding.PEM).decode('ascii')
    key_pem = lambda key: key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption())
    for name, value in [('server.crt', pem(server_cert).encode()), ('server.key', key_pem(server_key)), ('expired.crt', pem(expired_cert).encode()), ('expired.key', key_pem(expired_key))]:
        (run / name).write_bytes(value)

    def tool(name, *args):
        with (run / (name + '.log')).open('ab') as log:
            p = subprocess.run([str(PG / (name + '.exe')), *args], env=pg_env, stdout=log, stderr=subprocess.STDOUT, creationflags=flags, timeout=40)
        assert p.returncode == 0, name

    def query(sql):
        p = subprocess.run([str(PG / 'psql.exe'), '-X', '-qAt', '-v', 'ON_ERROR_STOP=1', '-h', '127.0.0.1', '-p', str(port), '-U', 'postgres', '-d', 'postgres'], input=sql, env=pg_env, capture_output=True, text=True, encoding='utf-8', timeout=20, creationflags=flags)
        assert p.returncode == 0, p.stderr
        return p.stdout.strip()

    try:
        pw = run / 'synthetic-bootstrap.tmp'
        pw.write_text(password, encoding='ascii')
        try:
            tool('initdb', '-D', str(data), '-U', 'postgres', '-A', 'scram-sha-256', '--pwfile=' + str(pw))
        finally:
            pw.unlink(missing_ok=True)
        with (data / 'postgresql.conf').open('a', encoding='utf-8') as f:
            f.write("\nssl=on\nssl_cert_file='" + (run / 'server.crt').as_posix() + "'\nssl_key_file='" + (run / 'server.key').as_posix() + "'\n")
        tool('pg_ctl', '-D', str(data), '-l', str(run / 'server.log'), '-o', f'-h 127.0.0.1 -p {port}', '-w', 'start')
        started = True
        foundation = (ROOT / 'supabase/proposals/progress_foundation_v01.sql').read_text(encoding='utf-8')

        def table(name):
            return 'CREATE TABLE noura_progress_private.' + name + ' (' + foundation.split('CREATE TABLE noura_progress_private.' + name + ' (', 1)[1].split('\n);', 1)[0] + '\n);'

        query('CREATE ROLE anon NOLOGIN;CREATE ROLE authenticated NOLOGIN;CREATE ROLE service_role NOLOGIN BYPASSRLS;CREATE SCHEMA auth;CREATE TABLE auth.users(id uuid PRIMARY KEY,is_anonymous boolean,deleted_at timestamptz,banned_until timestamptz);CREATE TABLE auth.sessions(id uuid PRIMARY KEY,user_id uuid,not_after timestamptz);CREATE TABLE public.profiles(id uuid PRIMARY KEY,onboarding_completed_at timestamptz,nickname text);CREATE SCHEMA noura_progress_private;' + table('photos') + table('account_preferences'))
        for name in ['progress_media_grants_v01.sql', 'progress_photo_upload_intents.sql', 'progress_photo_upload_lookup.sql', 'progress_photo_erasure.sql', 'progress_photo_erasure_client_lookup.sql', 'progress_media_host_authority.sql']:
            query((ROOT / 'supabase/proposals' / name).read_text(encoding='utf-8'))
        # Disabled addon does not create runtime logins or enable backend gates.
        assert query("SELECT count(*)=2 AND bool_and(NOT rolcanlogin AND NOT rolsuper AND NOT rolbypassrls AND NOT rolinherit) FROM pg_roles WHERE rolname IN ('noura_media_gateway_runtime','noura_media_erasure_runtime');") == 't'
        checks.append({'name': 'addon creates exact two restricted NOLOGIN roles while gate remains false', 'status': 'PASS'})
        for n in range(1, 7):
            owner = f'00000000-0000-0000-0000-{n:012d}'
            session = f'10000000-0000-0000-0000-{n:012d}'
            query(f"INSERT INTO auth.users VALUES('{owner}',false,NULL,NULL);INSERT INTO auth.sessions VALUES('{session}','{owner}',NULL);INSERT INTO public.profiles VALUES('{owner}',now(),'Synthetic');")
        gateway_pw, worker_pw = secrets.token_urlsafe(32), secrets.token_urlsafe(32)
        # Synthetic fixture activation ONLY. Candidate SQL itself stays NOLOGIN.
        query(f"ALTER ROLE noura_media_gateway_runtime LOGIN PASSWORD '{gateway_pw}';ALTER ROLE noura_media_erasure_runtime LOGIN PASSWORD '{worker_pw}';")
        seed = {'port': port, 'caPem': pem(ca_cert), 'wrongCaPem': pem(wrong_ca), 'gatewayPassword': gateway_pw, 'workerPassword': worker_pw, 'adminPassword':password, 'expiredCert': str(run / 'expired.crt'), 'expiredKey': str(run / 'expired.key')}
        child = subprocess.run(['node', str(ROOT / 'tools/progress_runtime/test_media_host_postgres_tls.mjs')], input=json.dumps(seed), env=env, capture_output=True, text=True, encoding='utf-8', timeout=90, creationflags=flags)
        (run / 'node-TLS-role-tests.log').write_text(child.stdout + child.stderr, encoding='utf-8')
        assert child.returncode == 0, str(run / 'node-TLS-role-tests.log')
        answer = json.loads(child.stdout)
        checks.extend(answer['checks'])
        passed = True
        (run / 'results.json').write_text(json.dumps({'status': 'PASS', 'checks': checks, 'scope': 'REAL_LOCAL_PG17_SSL_SYNTHETIC_CREDENTIALS_NOT_DEV', 'remote_calls': 0}, indent=2) + '\n', encoding='utf-8')
        print(json.dumps({'status': 'PASS', 'checks': len(checks), 'evidence': str(run)}))
    finally:
        if started:
            tool('pg_ctl', '-D', str(data), '-m', 'immediate', '-w', 'stop')
        if not passed:
            (run / 'FAILED').write_text('Local test failed, preserve logs. No DEV execution.\n', encoding='utf-8')


if __name__ == '__main__':
    main()
