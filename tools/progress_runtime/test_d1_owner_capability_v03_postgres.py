"""New disposable local PG17 only. No supautils install or hosted capability claim."""
import json
import os
from pathlib import Path
import secrets
import socket
import subprocess
import uuid

import d1_postflight_offline_v03 as p

PG=Path('C:/Users/naru miner/AppData/Local/NouraAI/validation/20261203-m2-postgres-runtime/pgsql/bin')
BASE=Path(os.environ['LOCALAPPDATA'])/'NouraAI/validation/20261208-m3-d1-owner-postflight-v03'


def main():
    run=BASE/('pg-'+uuid.uuid4().hex);run.mkdir(parents=True,exist_ok=False)
    data=run/'data';checks=[];started=False
    with socket.socket() as sock:sock.bind(('127.0.0.1',0));port=sock.getsockname()[1]
    env={k:v for k,v in os.environ.items() if k.upper() in ('PATH','SYSTEMROOT','SYSTEMDRIVE','WINDIR','TEMP','TMP','USERPROFILE','APPDATA','LOCALAPPDATA')}
    env.update(PGPASSWORD=secrets.token_urlsafe(32),PGCONNECT_TIMEOUT='5',PGAPPNAME='noura_d1_owner_offline')
    flags=subprocess.CREATE_NO_WINDOW

    def tool(name,*args):
        path=run/(name+'-'+uuid.uuid4().hex+'.log')
        with path.open('wb') as out:result=subprocess.run([str(PG/(name+'.exe')),*args],env=env,creationflags=flags,stdout=out,stderr=subprocess.STDOUT,timeout=30)
        assert result.returncode==0,(name,str(path))

    def query(sql,user='synthetic_admin'):
        result=subprocess.run([str(PG/'psql.exe'),'-X','-h','127.0.0.1','-p',str(port),'-U',user,'-d','postgres','-Atq','-v','ON_ERROR_STOP=1'],input=sql,text=True,encoding='utf8',capture_output=True,env=env,creationflags=flags,timeout=15)
        assert result.returncode==0,result.stderr
        return result.stdout.strip()

    sql=(p.ROOT/'tools/progress_runtime/d1_owner_capability_v03.READONLY.sql').read_text(encoding='utf8')
    audit=p.old.AUDIT_SQL.read_text(encoding='utf8');blue=p.old.read(p.old.BLUEPRINT)
    try:
        pw=run/'password.txt';pw.write_text(env['PGPASSWORD'],encoding='utf8')
        try:tool('initdb','-D',str(data),'-U','synthetic_admin','--encoding=UTF8','--no-locale','--auth-host=scram-sha-256','--auth-local=scram-sha-256','--pwfile='+str(pw))
        finally:pw.unlink()
        tool('pg_ctl','-D',str(data),'-l',str(run/'server.log'),'-o',f'-h 127.0.0.1 -p {port}','-w','start');started=True
        query("CREATE ROLE postgres LOGIN NOSUPERUSER BYPASSRLS PASSWORD '"+env['PGPASSWORD']+"';CREATE ROLE anon NOLOGIN;CREATE ROLE authenticated NOLOGIN;CREATE ROLE service_role NOLOGIN BYPASSRLS;CREATE ROLE storage_owner NOLOGIN;")
        missing=json.loads(query(sql,'postgres'))
        assert missing['targets']==[] and missing['supautils_version'] is None
        checks.append('Discovery query tolerates absent Storage tables and absent supautils')
        query("CREATE SCHEMA storage;CREATE TABLE storage.buckets(id text PRIMARY KEY,name text,public boolean DEFAULT false,type text DEFAULT 'STANDARD',file_size_limit bigint,allowed_mime_types text[],versioning_status text DEFAULT 'DISABLED',lifecycle_configuration jsonb);CREATE TABLE storage.objects(id int,bucket_id text);ALTER TABLE storage.buckets OWNER TO storage_owner;ALTER TABLE storage.objects OWNER TO storage_owner;ALTER TABLE storage.buckets ENABLE ROW LEVEL SECURITY;ALTER TABLE storage.objects ENABLE ROW LEVEL SECURITY;")
        # Synthetic fixture read privileges only; no owner membership/DDL right.
        query('GRANT USAGE ON SCHEMA storage TO postgres;GRANT SELECT ON storage.buckets,storage.objects TO postgres;')
        before=query("SELECT jsonb_agg(jsonb_build_object('name',c.relname,'owner',c.relowner,'rls',c.relrowsecurity) ORDER BY c.relname) FROM pg_class c WHERE relnamespace='storage'::regnamespace;")
        discovery=json.loads(query(sql,'postgres'))
        assert len(discovery['targets'])==2 and all(not t['owner_usage'] and not t['owner_member'] for t in discovery['targets'])
        assert discovery['role']['super'] is False and discovery['role']['bypass'] is True
        checks.append('Actual nonowner BYPASSRLS role distinct from effective owner role')
        assert p.policy_capability_observation(discovery)['status']=='UNVERIFIED_POLICY_CAPABILITY'
        checks.append('Vanilla PG without provider capability is never upgraded to candidate')
        spoofed=json.loads(query("SET supautils.version='fake';SET supautils.policy_grants='{\"postgres\":[\"storage.objects\",\"storage.buckets\"]}';"+sql,'postgres'))
        assert p.policy_capability_observation(spoofed)['status']=='UNVERIFIED_POLICY_CAPABILITY'
        checks.append('User custom-GUC spoof has no internal registered version and cannot attest library')
        raw=json.loads(query(audit,'postgres'));observation=p.audit_observation(raw,blue)
        assert observation['interpreted'] and observation['failed_preconditions']==['policy_owner_ok'] and observation['stage']==0
        assert not observation['mutation_permitted'] and not observation['deployment_pass']
        checks.append('NEW observer records actual PG owner-false audit without granting mutation')
        try:p.old.audit_summary(raw,blue)
        except Exception:pass
        else:raise AssertionError('old guard unexpectedly changed')
        checks.append('Frozen v2 owner guard remains rejecting same actual audit')
        post=json.loads(query(audit,'postgres'));assert p.fp({k:v for k,v in raw.items() if k!='observed_at'})==p.fp({k:v for k,v in post.items() if k!='observed_at'})
        checks.append('Full actual PRE/POST audit unchanged apart from observer timestamp')
        after=query("SELECT jsonb_agg(jsonb_build_object('name',c.relname,'owner',c.relowner,'rls',c.relrowsecurity) ORDER BY c.relname) FROM pg_class c WHERE relnamespace='storage'::regnamespace;")
        assert before==after and query("SELECT count(*) FROM pg_policy WHERE polrelid IN ('storage.objects'::regclass,'storage.buckets'::regclass);")=='0'
        checks.append('Discovery and observer perform no policy/table/owner change')
        query('ALTER TABLE storage.objects DISABLE ROW LEVEL SECURITY;')
        bad=json.loads(query(audit,'postgres'));assert 'storage_rls' in p.audit_observation(bad,blue)['failed_preconditions']
        checks.append('Actual failed RLS precondition is still recordable as failure')
        result={'kind':'D1_OWNER_POSTFLIGHT_LOCAL_PG17_ONLY','status':'PASS','checks':checks,'hosted_requests':0,'supautils_loaded':False,'provider_capability_proven':False,'cluster':str(run)}
        p.old.write(run/'result.json',result)
        print(json.dumps({'status':'PASS','checks':len(checks),'cluster':str(run)}))
    finally:
        if started:tool('pg_ctl','-D',str(data),'-m','fast','-w','stop');p.old.write(run/'stopped.json',{'server_stopped':True})


if __name__=='__main__':main()
