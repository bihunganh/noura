import os
from pathlib import Path
import secrets
import socket
import subprocess

import uuid

ROOT = Path(__file__).resolve().parents[2]
PG = Path(os.environ['LOCALAPPDATA'])/'NouraAI/validation/20261203-m2-postgres-runtime/pgsql/bin'
BASE = ROOT / 'build/m6-8029'


def main():
    run = BASE / ('local-pg-' + uuid.uuid4().hex)
    run.mkdir(exist_ok=False)
    data = run / 'data'
    env = {k: v for k, v in os.environ.items() if k.upper() in {'PATH', 'SYSTEMROOT', 'SYSTEMDRIVE', 'WINDIR', 'TEMP', 'TMP', 'USERPROFILE', 'APPDATA', 'LOCALAPPDATA'}}
    password = secrets.token_urlsafe(32)
    env.update(PGPASSWORD=password, PGCONNECT_TIMEOUT='5', PGAPPNAME='noura_plans_synthetic')
    flags = subprocess.CREATE_NO_WINDOW if os.name == 'nt' else 0
    with socket.socket() as sock:
        sock.bind(('127.0.0.1', 0))
        port = sock.getsockname()[1]
    started = False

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
        query("""
        create role anon; create role authenticated;
        create schema auth;
        create table auth.users(id uuid primary key);
        create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
        grant usage on schema auth to authenticated;
        insert into auth.users values ('00000000-0000-4000-8000-000000000001'),('00000000-0000-4000-8000-000000000002');
        """)
        proposal=ROOT/'supabase/proposals'
        query((proposal/'m6_training_plans.sql').read_text(encoding='utf-8-sig'))
        a='00000000-0000-4000-8000-000000000001'
        b='00000000-0000-4000-8000-000000000002'
        payload='{"templates":[],"programs":[],"calendar":{},"settings":{}}'
        def as_user(user,sql):
            return query(f"set role authenticated; set request.jwt.claim.sub='{user}'; "+sql)
        def save(owner,revision,doc=payload):
            return f"select public.save_m6_training_plan('{owner}',{revision},'{doc}');"
        def denied(fn,expected):
            try:fn()
            except AssertionError as exc:
                assert expected in str(exc),str(exc)
                return
            raise RuntimeError("Unexpected grant")
        assert as_user(a,save(a,0))=='1'
        assert as_user(b,'select count(*) from public.m6_training_plans;')=='0'
        denied(lambda:as_user(b,save(a,1)),'training_owner_mismatch')
        assert as_user(b,save(b,0))=='1'
        assert as_user(a,save(a,1))=='2'
        denied(lambda:as_user(a,save(a,1)),'training_revision_conflict')
        denied(lambda:as_user(a,save(a,0)),'training_revision_conflict')
        denied(lambda:as_user(a,save(a,2,'{}')),'check constraint')
        denied(lambda:as_user(a,'update public.m6_training_plans set revision=8;'),'permission denied')
        denied(lambda:as_user(a,'delete from public.m6_training_plans;'),'permission denied')
        denied(lambda:query('set role anon; '+save(a,0)),'permission denied')
        assert as_user(a,'select revision from public.m6_training_plans;')=='2'
        assert as_user(b,'select revision from public.m6_training_plans;')=='1'
        query((proposal/'m6_training_plans_disable.sql').read_text(encoding='utf-8-sig'))
        denied(lambda:as_user(a,save(a,2)),'permission denied')
        denied(lambda:as_user(b,'select * from public.m6_training_plans;'),'permission denied')
        assert query('select count(*) from public.m6_training_plans;')=='2'
        print("PASS isolated PostgreSQL: own reads, cross-owner rejection, CAS, payload checks, grants, disable retains both rows")
    finally:
        if started:tool('pg_ctl','-D',str(data),'-m','fast','-w','stop')
if __name__=='__main__':main()
