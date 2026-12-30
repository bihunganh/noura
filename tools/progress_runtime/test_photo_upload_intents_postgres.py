"""New disposable loopback PG17 cluster, synthetic rows only; no DEV/Storage.
No historical cluster is reused/reset/deleted. Files and logs remain as evidence.
"""
import base64
import concurrent.futures
import hashlib
import io
import json
import os
from pathlib import Path
import secrets
import socket
import subprocess
import sys
import time
import uuid

ROOT=Path(__file__).resolve().parents[2]
PG=Path('C:/Users/naru miner/AppData/Local/NouraAI/validation/20261203-m2-postgres-runtime/pgsql/bin')
BASE=Path('C:/Users/naru miner/AppData/Local/NouraAI/validation/20261209-m3-media-product-offline')


def main():
    run=BASE/('local-photo-pg-'+uuid.uuid4().hex);run.mkdir(exist_ok=False);data=run/'data'
    env={k:v for k,v in os.environ.items() if k.upper() in {'PATH','SYSTEMROOT','SYSTEMDRIVE','WINDIR','TEMP','TMP','USERPROFILE','APPDATA','LOCALAPPDATA'}}
    password=secrets.token_urlsafe(32);env.update(PGPASSWORD=password,PGCONNECT_TIMEOUT='5',PGAPPNAME='noura_photo_intent_synthetic')
    flags=subprocess.CREATE_NO_WINDOW if os.name=='nt' else 0
    with socket.socket() as s:s.bind(('127.0.0.1',0));port=s.getsockname()[1]
    checks=[];started=False;passed=False
    def tool(name,*args):
        path=run/(name+'-'+uuid.uuid4().hex+'.log')
        with path.open('wb') as output:
            p=subprocess.run([str(PG/(name+'.exe')),*args],env=env,stdout=output,stderr=subprocess.STDOUT,creationflags=flags,timeout=35)
        assert p.returncode==0,(name,str(path))
        return path.read_text(encoding='utf-8',errors='replace')
    command=[str(PG/'psql.exe'),'-X','-h','127.0.0.1','-p',str(port),'-U','postgres','-d','postgres','-Atq','-v','ON_ERROR_STOP=1','-v','VERBOSITY=sqlstate']
    def query(sql,state=None):
        p=subprocess.run(command,input=sql,capture_output=True,text=True,encoding='utf-8',env=env,creationflags=flags,timeout=25)
        if state:assert p.returncode!=0 and state in p.stderr,(state,p.stdout,p.stderr)
        else:assert p.returncode==0,p.stderr
        return p.stdout.strip()
    def check(name,sql,expected='t',state=None):
        value=query(sql,state);assert state or value==expected,(name,value,expected)
        checks.append({'name':name,'status':'PASS','SQLSTATE':state})
    uid=lambda n:'00000000-0000-0000-0000-'+str(n).zfill(12)
    A,B,C,D=[uid(n) for n in (1,2,3,4)];S,T,U,V=[uid(n) for n in (11,12,13,14)]
    P,Q,R,Z=[uid(n) for n in (21,22,23,24)]
    exp=lambda:int(time.time())+300
    service='SET ROLE service_role; '
    def reserve(photo=P,owner=A,session=S,day='2026-12-09',zone='UTC',pref=1,expiry=None):
        return f"noura_media_api.reserve_progress_photo_upload('{owner}','{session}',{exp() if expiry is None else expiry},'{photo}','{day}','{zone}',{pref})"
    def begin(photo=P,version=1,expiry=None):
        return f"noura_media_api.begin_progress_photo_processing('{A}','{S}',{exp() if expiry is None else expiry},'{photo}',{version})"
    try:
        assert '17.' in tool('postgres','--version')
        pw=run/'init-password.txt';pw.write_text(password,encoding='utf-8')
        try:tool('initdb','-D',str(data),'-U','postgres','--encoding=UTF8','--no-locale','--auth-local=trust','--auth-host=scram-sha-256','--pwfile='+str(pw))
        finally:pw.unlink(missing_ok=True)
        tool('pg_ctl','-D',str(data),'-l',str(run/'server.log'),'-o',f'-h 127.0.0.1 -p {port}','-w','start');started=True
        foundation=(ROOT/'supabase/proposals/progress_foundation_v01.sql').read_text(encoding='utf-8')
        def table(name):return 'CREATE TABLE noura_progress_private.'+name+' ('+foundation.split('CREATE TABLE noura_progress_private.'+name+' (',1)[1].split('\n);',1)[0]+'\n);'
        query('''CREATE ROLE anon NOLOGIN;CREATE ROLE authenticated NOLOGIN;CREATE ROLE service_role NOLOGIN BYPASSRLS;
CREATE SCHEMA auth;CREATE TABLE auth.users(id uuid PRIMARY KEY,is_anonymous boolean,deleted_at timestamptz,banned_until timestamptz);
CREATE TABLE auth.sessions(id uuid PRIMARY KEY,user_id uuid,not_after timestamptz);
CREATE TABLE public.profiles(id uuid PRIMARY KEY,onboarding_completed_at timestamptz,nickname text);
CREATE SCHEMA noura_progress_private;'''+table('photos')+table('account_preferences'))
        query((ROOT/'supabase/proposals/progress_media_grants_v01.sql').read_text(encoding='utf-8'))
        proposal=ROOT/'supabase/proposals/progress_photo_upload_intents.sql'
        inputs=[proposal,Path(__file__),ROOT/'supabase/proposals/progress_media_artifact_ports.mjs',ROOT/'tools/progress_runtime/test_photo_artifact_postgres_flow.mjs']
        source_hashes={str(p):hashlib.sha256(p.read_bytes()).hexdigest() for p in inputs}
        query(proposal.read_text(encoding='utf-8'))
        check('backend gate remains disabled by default','SELECT NOT enabled FROM noura_media_private.runtime_config;')
        check('service cannot reserve while disabled',service+'SELECT '+reserve()+';',state='42501')
        for role in ('anon','authenticated'):
            check(role+' cannot call service reservation',f'SET ROLE {role}; SELECT '+reserve()+';',state='42501')
        check('service cannot read durable jobs directly','SET ROLE service_role;SELECT * FROM noura_media_private.photo_upload_jobs;',state='42501')
        check('service cannot overwrite dispatch intent','SET ROLE service_role;UPDATE noura_media_private.photo_upload_jobs SET intent_id=NULL;',state='42501')
        check('job RLS enabled',"SELECT relrowsecurity FROM pg_class WHERE oid='noura_media_private.photo_upload_jobs'::regclass;")
        for owner,session in [(A,S),(B,T),(C,U),(D,V)]:
            query(f"INSERT INTO auth.users VALUES('{owner}',false,NULL,NULL);INSERT INTO auth.sessions VALUES('{session}','{owner}',NULL);INSERT INTO public.profiles VALUES('{owner}',now(),'Synthetic');INSERT INTO noura_progress_private.account_preferences(owner_id,timezone_iana,version) VALUES('{owner}','UTC',1);")
        query('UPDATE noura_media_private.runtime_config SET enabled=true;') # ONLY this new local fixture.
        check('stale preference rejects',service+'SELECT '+reserve(pref=2)+' IS NULL;')
        check('wrong timezone rejects',service+'SELECT '+reserve(zone='Asia/Tokyo')+' IS NULL;')
        check('foreign session rejects',service+'SELECT '+reserve(session=T)+' IS NULL;')
        check('expired actor rejects',service+'SELECT '+reserve(expiry=1)+' IS NULL;')
        check('reserve saves exact logical date/zone/path',service+f"SELECT j->>'state'='reserved' AND (j->>'version')::int=1 AND j->>'date'='2026-12-09' AND j->>'timezone_snapshot'='UTC' FROM (SELECT {reserve()} AS j) q;")
        deadline=query(f"SELECT reservation_expires_at::text FROM noura_media_private.photo_upload_jobs WHERE photo_id='{P}';")
        check('reservation replay same target is idempotent',service+'SELECT '+reserve()+' IS NOT NULL;')
        check('reservation replay never renews fifteen minutes',f"SELECT reservation_expires_at::text='{deadline}' AND reservation_expires_at=reserved_at+interval '15 minutes' FROM noura_media_private.photo_upload_jobs WHERE photo_id='{P}';")
        check('changed date cannot rebind same photo',service+'SELECT '+reserve(day='2026-12-08')+' IS NULL;')
        check('foreign owner cannot claim existing photo',service+'SELECT '+reserve(owner=B,session=T)+' IS NULL;')
        check('server creates exact immutable object key',f"SELECT object_key='{A}/{P}.jpg' FROM noura_progress_private.photos WHERE id='{P}';")
        check('begin processing CAS increments once',service+f"SELECT ({begin()}->>'version')::int=2;")
        check('begin replay does not increment twice',service+f"SELECT ({begin()}->>'version')::int=2;")
        check('wrong begin version rejects',service+'SELECT '+begin(version=5)+' IS NULL;')
        sys.path.insert(0,str(ROOT/'supabase/proposals'));import media_normalize_v01 as normalizer
        from PIL import Image
        image=Image.new('RGB',(20,10),'blue');buf=io.BytesIO();image.save(buf,format='PNG');image.close()
        descriptor,jpeg=normalizer.normalize_in_worker(buf.getvalue());build=descriptor['normalizer_build_sha256'];content=descriptor['content_sha256'];size=len(jpeg)
        query(f"INSERT INTO noura_media_private.normalizer_builds VALUES('{build}','noura-photo-proposal-v01',true);")
        def claim(photo=P,version=2,sha=content,build_id=build,expiry=None):
            return f"noura_media_api.claim_progress_photo_upload('{A}','{S}',{exp() if expiry is None else expiry},'{photo}',{version},'{sha}',{size},20,10,'{build_id}','noura-photo-proposal-v01')"
        check('unknown build cannot mint intent',service+'SELECT '+claim(build_id='b'*64)+' IS NULL;')
        check('first claim permits exactly one dispatch',service+f"SELECT ({claim()}->>'dispatchAllowed')::boolean;")
        intent=query(f"SELECT intent_id::text FROM noura_media_private.photo_upload_jobs WHERE photo_id='{P}';")
        check('claim replay never grants resend',service+f"SELECT NOT ({claim()}->>'dispatchAllowed')::boolean;")
        check('claim original key/hash persisted',f"SELECT intent_id::text='{intent}' AND content_sha256='{content}' AND stored_bytes={size} AND dispatched_at IS NOT NULL FROM noura_media_private.photo_upload_jobs WHERE photo_id='{P}';")
        check('changed body under old photo cannot claim',service+'SELECT '+claim(sha='c'*64)+' IS NULL;')
        check('second reservation',service+'SELECT '+reserve(photo=Q)+' IS NOT NULL;')
        check('second processing',service+'SELECT '+begin(photo=Q)+' IS NOT NULL;')
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            results=list(pool.map(query,[service+f"SELECT {claim(photo=Q)}->>'dispatchAllowed';"]*2))
        assert sorted(results)==['false','true'],results;checks.append({'name':'concurrent claim has one durable dispatch winner','status':'PASS'})
        check('third slot available',service+'SELECT '+reserve(photo=R)+' IS NOT NULL;')
        check('fourth slot denied',service+'SELECT '+reserve(photo=Z)+' IS NULL;')
        query(f"UPDATE noura_media_private.photo_upload_jobs SET reserved_at=now()-interval '16 minutes',reservation_expires_at=now()-interval '1 minute' WHERE photo_id='{R}';")
        check('expiry alone does not free quota',service+'SELECT '+reserve(photo=Z)+' IS NULL;')
        check('expired reservation cannot start',service+'SELECT '+begin(photo=R)+' IS NULL;')
        query(f"UPDATE noura_progress_private.photos SET state='failed' WHERE id='{R}';")
        check('failed without physical absence proof still consumes quota',service+'SELECT '+reserve(photo=Z)+' IS NULL;')
        # Synthetic catalog predicate test ONLY. No production absence verifier
        # exists yet; this admin fixture update is NOT Storage erasure proof.
        query(f"UPDATE noura_media_private.photo_upload_jobs SET absence_verified_at=now() WHERE photo_id='{R}';")
        check('only explicit absence evidence can release failed slot',service+'SELECT '+reserve(photo=Z)+' IS NOT NULL;')
        publish=f"noura_media_api.publish_progress_media_artifact_v01('{A}','{S}',{exp()},'{P}',2,{size},20,10,'{content}','{build}','noura-photo-proposal-v01')"
        check('unchanged publisher accepts intent-normalizer descriptor',service+f"SELECT ({publish}->>'version')::int=3;")
        check('publisher replay remains idempotent',service+f"SELECT ({publish}->>'version')::int=3;")
        check('ready photo cannot re-grant upload dispatch',service+f"SELECT NOT ({claim()}->>'dispatchAllowed')::boolean;")
        guarded=lambda photo=P,sha=content:f"noura_media_api.publish_progress_photo_job_artifact('{A}','{S}',{exp()},'{photo}',2,{size},20,10,'{sha}','{build}','noura-photo-proposal-v01')"
        check('job publisher accepts exact committed intent idempotently',service+f"SELECT ({guarded()}->>'version')::int=3;")
        check('job publisher refuses changed intent descriptor',service+'SELECT '+guarded(sha='d'*64)+' IS NULL;')
        check('unclaimed job processing setup',service+'SELECT '+begin(photo=Z)+' IS NOT NULL;')
        check('readback without committed intent cannot publish through new job path',service+'SELECT '+guarded(photo=Z)+' IS NULL;')
        check('unclaimed job remains processing',f"SELECT state='processing' AND version=2 FROM noura_progress_private.photos WHERE id='{Z}';")
        for i in (51,52):check('quota setup '+str(i),service+'SELECT '+reserve(photo=uid(i),owner=C,session=U)+' IS NOT NULL;')
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            results=list(pool.map(query,[service+'SELECT '+reserve(photo=uid(i),owner=C,session=U)+' IS NOT NULL;' for i in (53,54)]))
        assert sorted(results)==['f','t'],results;checks.append({'name':'concurrent reservations cannot exceed three slots','status':'PASS'})
        check('concurrent owner count exactly three',f"SELECT count(*)=3 FROM noura_progress_private.photos WHERE owner_id='{C}';")
        for i in (61,62):check('expiry test setup '+str(i),service+'SELECT '+reserve(photo=uid(i),owner=B,session=T)+' IS NOT NULL;')
        # Actor expiry AFTER a real lock wait is checked before creating a row.
        holder_env={**env,'PGAPPNAME':'noura_photo_intent_lock_holder'}
        with (run/'lock-holder.log').open('wb') as log:
            hold=subprocess.Popen(command,stdin=subprocess.PIPE,stdout=log,stderr=subprocess.STDOUT,env=holder_env,creationflags=flags)
            hold.stdin.write(f"BEGIN;SELECT pg_advisory_xact_lock(hashtextextended('noura-photo-upload:{B}',0));SELECT pg_sleep(2);COMMIT;".encode());hold.stdin.close()
            until=time.monotonic()+3
            while query("SELECT EXISTS(SELECT 1 FROM pg_stat_activity WHERE application_name='noura_photo_intent_lock_holder' AND wait_event='PgSleep');")!='t':
                assert time.monotonic()<until;time.sleep(.02)
            check('expiry after owner lock wait denies reservation',service+'SELECT '+reserve(photo=uid(63),owner=B,session=T,expiry=int(time.time())+1)+' IS NULL;')
            assert hold.wait(timeout=5)==0
        check('no row after expired lock waiter',f"SELECT NOT EXISTS(SELECT 1 FROM noura_progress_private.photos WHERE id='{uid(63)}');")
        check('post-write expiry setup reserve',service+'SELECT '+reserve(photo=uid(64),owner=B,session=T)+' IS NOT NULL;')
        check('post-write expiry setup begin',service+f"SELECT noura_media_api.begin_progress_photo_processing('{B}','{T}',{exp()},'{uid(64)}',1) IS NOT NULL;")
        query("CREATE FUNCTION public.synthetic_intent_delay() RETURNS trigger LANGUAGE plpgsql AS $$BEGIN PERFORM pg_sleep(3);RETURN NEW;END;$$;CREATE TRIGGER synthetic_intent_delay AFTER UPDATE ON noura_media_private.photo_upload_jobs FOR EACH ROW WHEN (OLD.intent_id IS NULL AND NEW.intent_id IS NOT NULL) EXECUTE FUNCTION public.synthetic_intent_delay();")
        check('synthetic delayed-write trigger is active',"SELECT EXISTS(SELECT 1 FROM pg_trigger WHERE tgname='synthetic_intent_delay' AND tgenabled='O');")
        check('expiry AFTER intent write rolls back dispatch admission',service+f"SELECT noura_media_api.claim_progress_photo_upload('{B}','{T}',floor(extract(epoch FROM clock_timestamp()))::bigint+2,'{uid(64)}',2,'{content}',{size},20,10,'{build}','noura-photo-proposal-v01');",state='42501')
        check('expired post-write intent is absent after rollback',f"SELECT intent_id IS NULL AND dispatched_at IS NULL FROM noura_media_private.photo_upload_jobs WHERE photo_id='{uid(64)}';")
        check('rollback retains original processing state',f"SELECT state='processing' AND version=2 FROM noura_progress_private.photos WHERE id='{uid(64)}';")
        query('DROP TRIGGER synthetic_intent_delay ON noura_media_private.photo_upload_jobs;DROP FUNCTION public.synthetic_intent_delay();')
        # Actual new JS job/artifact adapters execute these same local SQL RPCs
        # through a fake fetch port. Storage is in RAM; no PostgREST/Auth claim.
        flow_env={**env,'NOURA_SYNTHETIC_LOCAL_PG':'1','NOURA_SYNTHETIC_LOCAL_PG_PORT':str(port)}
        flow=subprocess.run(['node',str(ROOT/'tools/progress_runtime/test_photo_artifact_postgres_flow.mjs')],input=json.dumps({'descriptor':descriptor,'jpeg':base64.b64encode(jpeg).decode()}),capture_output=True,text=True,encoding='utf-8',env=flow_env,creationflags=flags,timeout=30)
        (run/'artifact-sql-flow.log').write_text(flow.stdout+flow.stderr,encoding='utf-8')
        assert flow.returncode==0,flow.stderr
        flow_result=json.loads(flow.stdout);assert flow_result['status']=='PASS'
        checks.extend({'name':'ports plus actual local SQL: '+item['name'],'status':item['status']} for item in flow_result['checks'])
        assert all(hashlib.sha256(Path(p).read_bytes()).hexdigest()==h for p,h in source_hashes.items()),'SOURCE_CHANGED_DURING_TEST'
        passed=True
        (run/'result.json').write_text(json.dumps({'status':'PASS','checks':checks,'inputs_sha256':source_hashes,'proposal_sha256':source_hashes[str(proposal)],'normalizer_build_sha256':build,'cluster':str(run),'DEV_Auth_Storage_calls':0,'server_stopped_in_finally':True},indent=2)+'\n',encoding='utf-8')
        print(json.dumps({'status':'PASS','checks':len(checks),'cluster':str(run),'no_DEV_Auth_Storage':True}),flush=True)
    finally:
        if started:tool('pg_ctl','-D',str(data),'-m','fast','-w','stop')
        (run/'settled.json').write_text(json.dumps({'checks_completed':len(checks),'passed':passed,'stopped':started})+'\n',encoding='utf-8')


if __name__=='__main__':main()
