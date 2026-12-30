"""New local PG17 combined-query/negative-recorder integration, no supautils."""
import os
from pathlib import Path
import secrets
import socket
import subprocess
import uuid

import d1_deployment_v03_retry1 as d

PG=Path('C:/Users/naru miner/AppData/Local/NouraAI/validation/20261203-m2-postgres-runtime/pgsql/bin')
BASE=Path(os.environ['LOCALAPPDATA'])/'NouraAI/validation/20261208-m3-d1-v03-retry1'


def main():
    run=BASE/('pg-'+uuid.uuid4().hex);run.mkdir(parents=True,exist_ok=False);data=run/'data';started=False;checks=[]
    with socket.socket() as sock:sock.bind(('127.0.0.1',0));port=sock.getsockname()[1]
    env={k:v for k,v in os.environ.items() if k.upper() in ('PATH','SYSTEMROOT','SYSTEMDRIVE','WINDIR','TEMP','TMP','USERPROFILE','APPDATA','LOCALAPPDATA')}
    env.update(PGPASSWORD=secrets.token_urlsafe(32),PGCONNECT_TIMEOUT='5',PGAPPNAME='noura_d1_v03_offline')
    def tool(name,*args):
        path=run/(name+'-'+uuid.uuid4().hex+'.log')
        with path.open('wb') as out:r=subprocess.run([str(PG/(name+'.exe')),*args],env=env,creationflags=subprocess.CREATE_NO_WINDOW,stdout=out,stderr=subprocess.STDOUT,timeout=30)
        assert r.returncode==0,(name,str(path))
    def query(sql,user='synthetic_admin'):
        r=subprocess.run([str(PG/'psql.exe'),'-X','-h','127.0.0.1','-p',str(port),'-U',user,'-d','postgres','-Atq','-v','ON_ERROR_STOP=1'],input=sql,text=True,encoding='utf8',capture_output=True,env=env,creationflags=subprocess.CREATE_NO_WINDOW,timeout=20)
        assert r.returncode==0,r.stderr
        return r.stdout.strip()
    try:
        pw=run/'password.txt';pw.write_text(env['PGPASSWORD'],encoding='utf8')
        try:tool('initdb','-D',str(data),'-U','synthetic_admin','--encoding=UTF8','--no-locale','--auth-host=scram-sha-256','--auth-local=scram-sha-256','--pwfile='+str(pw))
        finally:pw.unlink()
        tool('pg_ctl','-D',str(data),'-l',str(run/'server.log'),'-o',f'-h 127.0.0.1 -p {port}','-w','start');started=True
        query("CREATE ROLE postgres LOGIN NOSUPERUSER BYPASSRLS PASSWORD '"+env['PGPASSWORD']+"';CREATE ROLE anon NOLOGIN;CREATE ROLE authenticated NOLOGIN;CREATE ROLE service_role NOLOGIN BYPASSRLS;CREATE ROLE supabase_storage_admin NOLOGIN;")
        query("CREATE SCHEMA storage;CREATE TABLE storage.buckets(id text PRIMARY KEY,name text,public boolean DEFAULT false,type text DEFAULT 'STANDARD',file_size_limit bigint,allowed_mime_types text[],versioning_status text DEFAULT 'DISABLED',lifecycle_configuration jsonb);CREATE TABLE storage.objects(id int,bucket_id text);ALTER TABLE storage.buckets OWNER TO supabase_storage_admin;ALTER TABLE storage.objects OWNER TO supabase_storage_admin;ALTER TABLE storage.buckets ENABLE ROW LEVEL SECURITY;ALTER TABLE storage.objects ENABLE ROW LEVEL SECURITY;GRANT USAGE ON SCHEMA storage TO postgres;GRANT SELECT ON storage.buckets,storage.objects TO postgres;")
        sql=d.AUDIT_SQL.read_text(encoding='utf8');raw=d.s.decode(query(sql,'postgres').encode())
        assert set(raw)=={'d1_audit','d1_owner_capability'};checks.append('Combined query actual PG17 single JSON schema')
        assert raw['d1_audit']['d1']['policy_owner_ok'] is False and raw['d1_owner_capability']['role']['super'] is False
        checks.append('Nonowner metadata consistent across audit and capability')
        assert raw['d1_owner_capability']['policy_grants'] is None;checks.append('Missing provider GUC returned without side-effect probe')
        observed=d.audit_observation(raw);assert observed['interpreted'] is True and not d.observation_ready(observed,0)
        checks.append('Actual query records false native owner/unverified capability, does not admit DDL')
        d.baseline.reader()
        from test_d1_deployment_v03_retry1 import Model
        root=run/'recorder';root.mkdir();m=Model(d.read(d.PACKAGE),root)
        m.step('PROJECT_PRE');m.step('NAMESPACE_PRE');m.step('AUDIT_PRE',[{'d1_preflight_observation':raw}])
        assert m.b.stopped() and m.b.reply('AUDIT_PRE')['preconditions']['policy_owner_ok'] is False
        checks.append('Integrated broker accepts failed preflight observation and stops')
        post=d.s.decode(query(sql,'postgres').encode());m.step('AUDIT_POST',[{'d1_preflight_observation':post}]);m.step('NAMESPACE_POST');m.step('PROJECT_POST');r=m.b.finalize()
        assert r['status']=='D1_STOPPED_OR_UNRESOLVED' and r['mutations_dispatched']==0 and r['requests']==6
        assert m.b.reply('NAMESPACE_POST')['rows']==34
        checks.append('Actual combined audit negative POST + synthetic namespace/project closes6reads,0mutation')
        assert d.fp({k:v for k,v in raw['d1_audit'].items() if k!='observed_at'})==d.fp({k:v for k,v in post['d1_audit'].items() if k!='observed_at'})
        checks.append('Actual local audit catalog unchanged PRE/POST')
        assert query("SELECT count(*) FROM pg_policy WHERE polrelid IN ('storage.objects'::regclass,'storage.buckets'::regclass);")=='0'
        assert query('SELECT count(*) FROM storage.objects;')=='0' and query('SELECT count(*) FROM storage.buckets;')=='0'
        checks.append('No policy/bucket/object mutation in local recorder integration')
        d.write(run/'result.json',{'status':'PASS','checks':checks,'DEV_calls':0,'supautils_installed':False,'actual_policy_hook_tested':False,'namespace_project_are_synthetic':True,'cluster':str(run)})
        print(d.canonical({'status':'PASS','checks':len(checks),'cluster':str(run)}).decode())
    finally:
        if started:tool('pg_ctl','-D',str(data),'-m','fast','-w','stop');d.write(run/'stopped.json',{'server_stopped':True})


if __name__=='__main__':main()
