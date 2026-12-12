"""Disposable LOCAL PostgreSQL17 checks. No Supabase/DEV/Auth/Storage call.
Synthetic rows exist only in a newly created loopback test cluster; no old cluster
is started, reset or reused. The cluster is stopped and evidence retained.
"""
import hashlib,io,json,os,pathlib,secrets,socket,subprocess,sys,time,uuid
ROOT=pathlib.Path(__file__).resolve().parents[2]
PG=pathlib.Path('C:/Users/naru miner/AppData/Local/NouraAI/validation/20261203-m2-postgres-runtime/pgsql/bin')
BASE=pathlib.Path('C:/Users/naru miner/AppData/Local/NouraAI/validation/20261207-m3-grant-normalizer-sdk-v1')

def main():
    run=BASE/('local-pg-'+uuid.uuid4().hex);run.mkdir(parents=True,exist_ok=False);data=run/'data'
    allowed={'PATH','SYSTEMROOT','SYSTEMDRIVE','WINDIR','TEMP','TMP','USERPROFILE','APPDATA','LOCALAPPDATA'}
    env={k:v for k,v in os.environ.items() if k.upper() in allowed}
    password=secrets.token_urlsafe(32);env.update(PGPASSWORD=password,PGCONNECT_TIMEOUT='5',PGAPPNAME='noura_m3_media_offline_test')
    flags=subprocess.CREATE_NO_WINDOW if os.name=='nt' else 0
    with socket.socket() as s:s.bind(('127.0.0.1',0));port=s.getsockname()[1]
    checks=[];started=False
    def tool(name,*args):
        path=run/(name+'-'+uuid.uuid4().hex+'.log')
        with path.open('wb') as log:p=subprocess.run([str(PG/(name+'.exe')),*args],env=env,stdout=log,stderr=subprocess.STDOUT,timeout=30,creationflags=flags)
        assert p.returncode==0,(name,path);return path.read_text(encoding='utf-8',errors='replace')
    command=[str(PG/'psql.exe'),'-X','-h','127.0.0.1','-p',str(port),'-U','postgres','-d','postgres','-Atq','-v','ON_ERROR_STOP=1','-v','VERBOSITY=sqlstate']
    def query(sql,state=None):
        p=subprocess.run(command,input=sql,text=True,capture_output=True,env=env,timeout=20,creationflags=flags,encoding='utf-8',errors='replace')
        if state:assert p.returncode!=0 and state in p.stderr,(state,p.stderr)
        else:assert p.returncode==0,p.stderr
        return p.stdout.strip()
    def check(name,sql,expected='t',state=None):
        out=query(sql,state);assert state or out==expected,(name,out,expected)
        checks.append({'name':name,'status':'PASS','SQLSTATE':state})
    uid=lambda n:'00000000-0000-0000-0000-'+str(n).zfill(12)
    A,B,S,T,P,G,N=[uid(n) for n in [1,2,11,12,21,31,41]]
    proof='a'*64;exp=lambda:int(time.time())+300
    def args(owner=A,session=S,expiry=None,photo=P,version=2,grant=G,secret=proof,nonce=N):
        return f"'{owner}','{session}',{exp() if expiry is None else expiry},'{photo}',{version},'{grant}','{secret}','{nonce}'"
    def rpc(kind,a=None):return 'noura_media_api.'+{'mint':'mint_progress_media_grant_v01','read':'authorize_progress_media_read_v01'}[kind]+'('+(a or args())+')'
    service='SET ROLE service_role; '
    try:
        assert '17.' in tool('postgres','--version')
        pw=run/'init-password.txt';pw.write_text(password)
        try:tool('initdb','-D',str(data),'-U','postgres','--encoding=UTF8','--no-locale','--auth-local=trust','--auth-host=scram-sha-256','--pwfile='+str(pw))
        finally:pw.unlink(missing_ok=True)
        tool('pg_ctl','-D',str(data),'-l',str(run/'server.log'),'-o',f'-h 127.0.0.1 -p {port}','-w','start');started=True
        # Minimal synthetic local upstreams; photo table copied exactly from frozen
        # foundation proposal, not a replacement/rewrite of any DEV schema.
        foundation=(ROOT/'supabase/proposals/progress_foundation_v01.sql').read_text(encoding='utf-8')
        photos='CREATE TABLE noura_progress_private.photos ('+foundation.split('CREATE TABLE noura_progress_private.photos (',1)[1].split('\n);',1)[0]+'\n);'
        query('''CREATE ROLE anon NOLOGIN;CREATE ROLE authenticated NOLOGIN;CREATE ROLE service_role NOLOGIN BYPASSRLS;
CREATE SCHEMA auth;CREATE TABLE auth.users(id uuid PRIMARY KEY,is_anonymous boolean,deleted_at timestamptz,banned_until timestamptz);
CREATE TABLE auth.sessions(id uuid PRIMARY KEY,user_id uuid,not_after timestamptz);
CREATE TABLE public.profiles(id uuid PRIMARY KEY,onboarding_completed_at timestamptz,nickname text);
CREATE SCHEMA noura_progress_private;'''+photos)
        sql=ROOT/'supabase/proposals/progress_media_grants_v01.sql';query(sql.read_text())
        check('runtime starts disabled',"SELECT NOT enabled FROM noura_media_private.runtime_config;")
        check('anon has no RPC usage',"SET ROLE anon; SELECT noura_media_api.authorize_progress_media_read_v01(NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);",state='42501')
        check('authenticated cannot mint',"SET ROLE authenticated; SELECT noura_media_api.mint_progress_media_grant_v01(NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);",state='42501')
        check('service cannot bypass disabled gate',service+'SELECT '+rpc('mint')+';',state='42501')
        check('service has no direct grant DML',"SET ROLE service_role; INSERT INTO noura_media_private.runtime_config VALUES(false,true);",state='42501')
        check('all four private tables RLS',"SELECT count(*)=4 AND bool_and(relrowsecurity) FROM pg_class WHERE relnamespace='noura_media_private'::regnamespace AND relkind='r';")
        check('PUBLIC no helper execute',"SELECT NOT has_function_privilege('anon','noura_media_private.lock_actor(uuid,uuid,bigint)','EXECUTE');")
        # Actual normalizer decode/re-encode, held in RAM; never uploads bytes.
        sys.path.insert(0,str(ROOT/'supabase/proposals'));import media_normalize_v01 as normalizer
        from PIL import Image
        image=Image.new('RGB',(20,10),'blue');buf=io.BytesIO();image.save(buf,format='PNG');image.close()
        descriptor,jpeg=normalizer.normalize_in_worker(buf.getvalue());build=descriptor['normalizer_build_sha256'];digest=descriptor['content_sha256'];size=len(jpeg)
        query(f"INSERT INTO auth.users VALUES('{A}',false,NULL,NULL),('{B}',false,NULL,NULL);INSERT INTO auth.sessions VALUES('{S}','{A}',NULL),('{T}','{B}',NULL);INSERT INTO public.profiles VALUES('{A}',now(),'Synthetic A'),('{B}',now(),'Synthetic B');UPDATE noura_media_private.runtime_config SET enabled=true;INSERT INTO noura_media_private.normalizer_builds VALUES('{build}','noura-photo-proposal-v01',true);INSERT INTO noura_progress_private.photos(id,owner_id,photo_date,timezone_snapshot,object_key,state,version) VALUES('{P}','{A}','2026-12-07','UTC','{A}/{P}.jpg','processing',1);")
        def pub(owner=A,photo=P,version=1,expiry=None,content=digest,width=20,build_id=build):
            return f"noura_media_api.publish_progress_media_artifact_v01('{owner}','{S}',{exp() if expiry is None else expiry},'{photo}',{version},{size},{width},10,'{content}','{build_id}','noura-photo-proposal-v01')"
        check('publish foreign owner denies',service+'SELECT '+pub(owner=B)+' IS NULL;')
        check('unknown normalizer build denies',service+'SELECT '+pub(build_id='b'*64)+' IS NULL;')
        check('actual worker witness publishes version2',service+"SELECT ("+pub()+"->>'version')::int=2;")
        check('publisher replay same bytes retains version',service+"SELECT ("+pub()+"->>'version')::int=2;")
        check('publisher replay changed bytes denies',service+'SELECT '+pub(content='b'*64)+' IS NULL;')
        check('publisher oversize dimensions denies',service+'SELECT '+pub(width=2049)+' IS NULL;')
        check('ready bytes bound to artifact',f"SELECT p.content_sha256=a.content_sha256 AND p.version=a.photo_version AND a.normalizer_build_sha256='{build}' FROM noura_progress_private.photos p JOIN noura_media_private.normalized_artifacts a ON a.photo_id=p.id;")
        check('mint returns exact owner/session/version and max60s',service+f"SELECT j->>'ownerId'='{A}' AND j->>'sessionId'='{S}' AND (j->>'version')::int=2 AND (j->>'ttlMs')::int BETWEEN 1 AND 60000 FROM (SELECT {rpc('mint')} AS j) q;")
        deadline=query(f"SELECT expires_at::text FROM noura_media_private.read_grants WHERE id='{G}';")
        check('same mint ID never renews deadline',service+'SELECT '+rpc('mint')+' IS NOT NULL;')
        check('deadline identical after replay',f"SELECT expires_at::text='{deadline}' FROM noura_media_private.read_grants WHERE id='{G}';")
        check('changed mint nonce denies',service+'SELECT '+rpc('mint',args(nonce=uid(42)))+' IS NULL;')
        for name,a in [('foreign_owner',args(owner=B,session=T)),('foreign_session',args(session=T)),('wrong_photo',args(photo=uid(22))),('wrong_version',args(version=1)),('wrong_proof',args(secret='b'*64)),('expiredJWT',args(expiry=1))]:
            check('read denial '+name,service+'SELECT '+rpc('read',a)+' IS NULL;')
        check('read nonce bound in response',service+f"SELECT {rpc('read',args(nonce=uid(43)))}->>'requestNonce'='{uid(43)}';")
        for name,change,undo in [
            ('anonymous',f"UPDATE auth.users SET is_anonymous=true WHERE id='{A}';",f"UPDATE auth.users SET is_anonymous=false WHERE id='{A}';"),
            ('deleted_user',f"UPDATE auth.users SET deleted_at=now() WHERE id='{A}';",f"UPDATE auth.users SET deleted_at=NULL WHERE id='{A}';"),
            ('banned_user',f"UPDATE auth.users SET banned_until=now()+interval '1 hour' WHERE id='{A}';",f"UPDATE auth.users SET banned_until=NULL WHERE id='{A}';"),
            ('expired_session',f"UPDATE auth.sessions SET not_after=now()-interval '1 sec' WHERE id='{S}';",f"UPDATE auth.sessions SET not_after=NULL WHERE id='{S}';"),
            ('incomplete_profile',f"UPDATE public.profiles SET onboarding_completed_at=NULL WHERE id='{A}';",f"UPDATE public.profiles SET onboarding_completed_at=now() WHERE id='{A}';"),
            ('delete_pending',f"UPDATE noura_progress_private.photos SET state='delete_pending' WHERE id='{P}';",f"UPDATE noura_progress_private.photos SET state='ready' WHERE id='{P}';"),
            ('descriptor_drift',f"UPDATE noura_progress_private.photos SET content_sha256=repeat('b',64) WHERE id='{P}';",f"UPDATE noura_progress_private.photos SET content_sha256='{digest}' WHERE id='{P}';"),
            ('build_revoked',f"UPDATE noura_media_private.normalizer_builds SET enabled=false;",'UPDATE noura_media_private.normalizer_builds SET enabled=true;'),
            ('grant_revoked',f"UPDATE noura_media_private.read_grants SET revoked_at=now() WHERE id='{G}';",f"UPDATE noura_media_private.read_grants SET revoked_at=NULL WHERE id='{G}';")]:
            query(change);check(name+' denies final read',service+'SELECT '+rpc('read')+' IS NULL;');query(undo)
        # Real concurrent row-lock wait: signed-expiry argument expires while
        # waiting on photo lock. No host/server clock or configured TTL changed.
        holder_env={**env,'PGAPPNAME':'noura_media_expiry_lock_holder'}
        with (run/'lock-holder.log').open('wb') as log:
            hold=subprocess.Popen(command,stdin=subprocess.PIPE,stdout=log,stderr=subprocess.STDOUT,env=holder_env,creationflags=flags)
            hold.stdin.write(f"BEGIN;SELECT 1 FROM noura_progress_private.photos WHERE id='{P}' FOR UPDATE;SELECT pg_sleep(2);COMMIT;".encode());hold.stdin.close()
            until=time.monotonic()+3
            while query("SELECT EXISTS(SELECT 1 FROM pg_stat_activity WHERE application_name='noura_media_expiry_lock_holder' AND wait_event='PgSleep');")!='t':
                assert time.monotonic()<until;time.sleep(.02)
            check('expiry rechecked AFTER real photo lock wait',service+'SELECT '+rpc('read',args(expiry=int(time.time())+1))+' IS NULL;')
            assert hold.wait(timeout=5)==0
        # Post-write expiry rolls back photo+artifact atomically (local trigger
        # only, never part of production proposal).
        P2=uid(23);query(f"INSERT INTO noura_progress_private.photos(id,owner_id,photo_date,timezone_snapshot,object_key,state,version) VALUES('{P2}','{A}','2026-12-07','UTC','{A}/{P2}.jpg','processing',1);CREATE FUNCTION public.synthetic_delay() RETURNS trigger LANGUAGE plpgsql AS $$BEGIN PERFORM pg_sleep(2);RETURN NEW;END;$$;CREATE TRIGGER synthetic_delay AFTER INSERT ON noura_media_private.normalized_artifacts FOR EACH ROW EXECUTE FUNCTION public.synthetic_delay();")
        check('publish expiry after write rolls back transaction',service+'SELECT '+pub(photo=P2,expiry=int(time.time())+1)+';',state='42501')
        check('rollback retains processing version1',f"SELECT state='processing' AND version=1 FROM noura_progress_private.photos WHERE id='{P2}';")
        check('rollback no artifact',f"SELECT NOT EXISTS(SELECT 1 FROM noura_media_private.normalized_artifacts WHERE photo_id='{P2}');")
        result={'kind':'LOCAL_PG17_SYNTHETIC_MEDIA_GRANT_CHECKS','status':'PASS','checks':checks,'normalizer_build_sha256':build,'SQL_sha256':hashlib.sha256(sql.read_bytes()).hexdigest(),'DEV_Auth_Storage_calls':0,'cluster':str(run),'server_stopped_in_finally':True}
        (run/'result.json').write_text(json.dumps(result,indent=2)+'\n');print(json.dumps({'status':'PASS','checks':len(checks),'cluster':str(run),'normalizer_build_sha256':build}),flush=True)
    finally:
        if started:tool('pg_ctl','-D',str(data),'-m','fast','-w','stop')
if __name__=='__main__':main()
