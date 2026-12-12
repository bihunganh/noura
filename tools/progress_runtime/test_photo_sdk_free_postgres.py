"""Disposable local PG using synthetic auth/Storage-operation context.
SQL catalog/RLS/trigger proof ONLY, not actual Storage API/file erasure proof.
No DEV, credentials, Docker, bucket API, provider objects or D2 bundle replay.
"""
import concurrent.futures
import argparse
import hashlib
import json
import os
from pathlib import Path
import secrets
import socket
import subprocess
import time
import uuid

ROOT = Path(__file__).resolve().parents[2]
PG = Path('C:/Users/naru miner/AppData/Local/NouraAI/validation/20261203-m2-postgres-runtime/pgsql/bin')
BASE = Path('C:/Users/naru miner/AppData/Local/NouraAI/validation/20261210-m3-supabase-free-core')
uid = lambda n: f'00000000-0000-0000-0000-{n:012d}'


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--read-info-proposal', action='store_true',
                        help='Test the local-only guarded C4 read-info proposal')
    parser.add_argument('--edge-read-proposal', action='store_true')
    parser.add_argument('--strict-edge-origin-proposal', action='store_true')
    args=parser.parse_args()
    read_info=args.read_info_proposal
    edge_read=args.edge_read_proposal
    if edge_read and not read_info:parser.error('edge transition requires read-info baseline')
    if args.strict_edge_origin_proposal and not edge_read:parser.error('strict origin requires edge transition')
    out = BASE / ('sql-' + uuid.uuid4().hex)
    out.mkdir(exist_ok=False)
    data = out / 'data'
    pw = secrets.token_urlsafe(32)
    env = {k: v for k, v in os.environ.items() if k.upper() in {'PATH','SYSTEMROOT','SYSTEMDRIVE','WINDIR','TEMP','TMP','USERPROFILE','APPDATA','LOCALAPPDATA'}}
    env.update(PGPASSWORD=pw, PGCONNECT_TIMEOUT='5', PGTZ='UTC')
    flags = subprocess.CREATE_NO_WINDOW
    with socket.socket() as sock:
        sock.bind(('127.0.0.1', 0))
        port = sock.getsockname()[1]
    started = passed = False
    checks = []

    def tool(name, *args):
        with (out / (name + '.log')).open('ab') as log:
            p = subprocess.run([str(PG / (name + '.exe')), *args], env=env, stdout=log, stderr=subprocess.STDOUT, creationflags=flags, timeout=35)
        assert p.returncode == 0, name

    def query(sql, ok=True):
        p = subprocess.run([str(PG / 'psql.exe'), '-X','-qAt','-v','ON_ERROR_STOP=1','-h','127.0.0.1','-p',str(port),'-U','postgres','-d','postgres'], input=sql, env=env, capture_output=True, text=True, encoding='utf-8', creationflags=flags, timeout=20)
        if ok:
            assert p.returncode == 0, p.stderr
        else:
            assert p.returncode != 0, 'expected deny'
        return p.stdout.strip()

    def actor(sql, owner=1, operation='', role='authenticated', ok=True, anonymous=False):
        claims = json.dumps({'sub':uid(owner),'session_id':uid(100+owner),'exp':4102444800,'role':role,'is_anonymous':anonymous})
        return query(f"BEGIN;SET LOCAL ROLE {role};SET LOCAL request.jwt.claims='{claims}';SET LOCAL storage.operation='{operation}';" + sql + ';COMMIT;',ok)

    def rpc(name,args,**kwargs):
        value=actor('SELECT noura_progress_api.sdk_photo_'+name+'('+args+')',**kwargs)
        return json.loads(value) if value else None

    def reserve(n, owner=1, confirmed=True, ok=True):
        return rpc('reserve',f"'{uid(n)}',current_date,'UTC',1,1024,21,13,'{'a'*64}',{str(confirmed).lower()}",owner=owner,ok=ok)

    def obj(n, owner=1, role='storage_fixture_admin', metadata=None, ok=True, operation='storage.object.upload'):
        meta=json.dumps(metadata or {'size':1024,'mimetype':'image/jpeg'})
        return actor(f"INSERT INTO storage.objects(id,bucket_id,name,owner_id,version,metadata) VALUES('{uid(10000+n)}','progress-private','{uid(owner)}/{uid(n)}.jpg','{uid(owner)}','{uid(20000+n)}','{meta}')",owner=owner,operation=operation,role=role,ok=ok)

    def count(n, operation, owner=1, state_owner=1):
        return actor(f"SELECT count(*) FROM storage.objects WHERE name='{uid(state_owner)}/{uid(n)}.jpg'",owner=owner,operation=operation)

    def mark(name):
        checks.append({'name':name,'status':'PASS'})

    try:
        tmp=out/'synthetic-password.tmp';tmp.write_text(pw,encoding='ascii')
        try:tool('initdb','-D',str(data),'-U','postgres','-A','scram-sha-256','--pwfile='+str(tmp))
        finally:tmp.unlink(missing_ok=True)
        tool('pg_ctl','-D',str(data),'-l',str(out/'server.log'),'-o',f'-h 127.0.0.1 -p {port}','-w','start');started=True
        source=(ROOT/'supabase/proposals/progress_foundation_v01.sql').read_text(encoding='utf-8')
        table=lambda name:'CREATE TABLE noura_progress_private.'+name+' ('+source.split('CREATE TABLE noura_progress_private.'+name+' (',1)[1].split('\n);',1)[0]+'\n);'
        query("CREATE ROLE anon NOLOGIN;CREATE ROLE authenticated NOLOGIN;CREATE ROLE service_role NOLOGIN BYPASSRLS;CREATE ROLE storage_fixture_admin NOLOGIN BYPASSRLS;CREATE SCHEMA auth;CREATE TABLE auth.users(id uuid PRIMARY KEY,is_anonymous boolean,deleted_at timestamptz,banned_until timestamptz);CREATE TABLE auth.sessions(id uuid PRIMARY KEY,user_id uuid,not_after timestamptz);CREATE TABLE public.profiles(id uuid PRIMARY KEY,onboarding_completed_at timestamptz,nickname text);CREATE SCHEMA noura_progress_private;"+table('photos')+table('account_preferences'))
        query("CREATE SCHEMA noura_progress_api;CREATE SCHEMA noura_media_private;CREATE TABLE noura_media_private.runtime_config(singleton boolean,enabled boolean);INSERT INTO noura_media_private.runtime_config VALUES(true,false);CREATE FUNCTION auth.jwt() RETURNS jsonb LANGUAGE sql STABLE AS $$SELECT current_setting('request.jwt.claims',true)::jsonb$$;CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$SELECT (auth.jwt()->>'sub')::uuid$$;")
        api=(ROOT/'supabase/proposals/progress_api_v01.sql').read_text(encoding='utf-8')
        for name in ['uid(j jsonb)','owner()']:
            fn='CREATE FUNCTION noura_progress_api.'+name
            query(fn+api.split(fn,1)[1].split('END;$f$;',1)[0]+'END;$f$;')
        # Synthetic trusted route context, NOT proof of hosted helper version.
        query("CREATE SCHEMA storage;CREATE TABLE storage.buckets(id text PRIMARY KEY,name text,public boolean,file_size_limit bigint,allowed_mime_types text[],versioning_status text);CREATE TABLE storage.objects(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),bucket_id text REFERENCES storage.buckets(id),name text,owner_id text,version text,metadata jsonb,UNIQUE(bucket_id,name));ALTER TABLE storage.objects ENABLE ROW LEVEL SECURITY;ALTER TABLE storage.buckets ENABLE ROW LEVEL SECURITY;GRANT USAGE ON SCHEMA storage TO anon,authenticated,storage_fixture_admin;GRANT ALL ON storage.objects,storage.buckets TO anon,authenticated,storage_fixture_admin;CREATE FUNCTION storage.allow_only_operation(wanted text) RETURNS boolean LANGUAGE sql STABLE AS $$SELECT replace(coalesce(current_setting('storage.operation',true),''),'storage.','')=replace(wanted,'storage.','')$$;")
        query((ROOT/'supabase/proposals/progress_media_storage_deny_v01.sql').read_text(encoding='utf-8'))
        query("INSERT INTO storage.buckets VALUES('progress-private','progress-private',false,5242880,ARRAY['image/jpeg'],'DISABLED'),('other','other',false,NULL,NULL,'DISABLED');CREATE POLICY other_objects ON storage.objects FOR ALL TO authenticated USING(bucket_id='other') WITH CHECK(bucket_id='other');")
        for n in [1,2,3]:
            query(f"INSERT INTO auth.users VALUES('{uid(n)}',false,NULL,NULL);INSERT INTO auth.sessions VALUES('{uid(100+n)}','{uid(n)}',NULL);INSERT INTO public.profiles VALUES('{uid(n)}',now(),'Synthetic');INSERT INTO noura_progress_private.account_preferences VALUES('{uid(n)}','UTC',1,now());")
        query('ALTER TABLE noura_progress_private.photos ENABLE ROW LEVEL SECURITY;')
        # Projection syntax/count preservation only; no M2/M3 fixture replay.
        query('CREATE TABLE noura_progress_private.goal_phases(id uuid);CREATE TABLE noura_progress_private.daily_metrics(id uuid);')
        delta=ROOT/'supabase/proposals/progress_photo_sdk_free_delta.sql'
        delta_text=delta.read_text(encoding='utf-8')
        # Baseline cannot be inferred from NOT EXISTS(enabled): a missing old
        # gate row is not proof that the closed D2 singleton is intact.
        query(delta_text.replace('BEGIN;', 'BEGIN;\nDELETE FROM noura_media_private.runtime_config;', 1),ok=False)
        assert query('SELECT count(*) FROM noura_media_private.runtime_config')=='1'
        mark('missing legacy runtime singleton fails atomically before delta install')
        query(delta_text.replace('BEGIN;', "BEGIN;\nCREATE FUNCTION noura_progress_private.hidden_fixture() RETURNS int LANGUAGE sql SECURITY DEFINER AS $$SELECT 1$$;", 1),ok=False)
        assert query("SELECT to_regprocedure('noura_progress_private.hidden_fixture()') IS NULL")=='t'
        mark('schema USAGE does not silently expose an old default-PUBLIC private routine')
        pre=json.loads(query((ROOT/'supabase/proposals/progress_photo_sdk_free_preflight.sql').read_text(encoding='utf-8')))
        query(delta_text)
        if read_info:
            proposal = (ROOT / 'supabase/proposals/progress_photo_read_info_compatibility.sql').read_text(encoding='utf-8')
            query(proposal)
            query(proposal, ok=False)
            mark('read-info proposal installs only on exact closed baseline; replay fails atomically')
        post=json.loads(query((ROOT/'supabase/proposals/progress_photo_sdk_free_postflight.sql').read_text(encoding='utf-8')))
        for k in ['legacy_runtime','bucket','bucket_admin_guard','other_storage_policy_md5','non_delta_progress_routine_md5','photo_state_counts','phase_rows','metric_rows','client_roles','target_object_count']:
            assert pre[k]==post[k],k
        assert pre['existing_sdk_tables']==0 and post['existing_sdk_tables']==2
        assert pre['read_only']==post['read_only']=='on' and post['target_object_count']==0
        role_ids={x['name']:str(x['oid']) for x in post['client_roles']}
        assert all(x['roles']=='{'+role_ids['authenticated']+'}' for x in post['target_object_policies'] if x['name'].startswith('noura_sdk_photo_'))
        assert post['sdk_runtime']=={'rows':1,'closed_singleton':1} and post['sdk_intent_rows']==0
        assert len(post['sdk_api_acl'])==4 and all(x['auth_exec'] and not x['anon_exec'] and not x['service_exec'] and x['secdef'] for x in post['sdk_api_acl'])
        assert {x['name'] for x in post['private_client_reachability'] if x['authenticated_exec']}=={'sdk_photo_allowed'}
        assert not any(x['anon_exec'] for x in post['private_client_reachability'])
        (out/'preflight.json').write_text(json.dumps(pre,indent=2)+'\n',encoding='utf-8')
        (out/'postflight.json').write_text(json.dumps(post,indent=2)+'\n',encoding='utf-8')
        mark('read-only pre/post projections validate delta ACL and unchanged bucket/policies/functions/counts')
        reserve(100,ok=False);mark('new backend gate is disabled; reserve denied before local synthetic activation')
        query('UPDATE noura_progress_private.sdk_photo_runtime SET enabled=true;')
        reserve(100,confirmed=False,ok=False);assert query('SELECT count(*) FROM noura_progress_private.photos')=='0';mark('preview/cancel/unconfirmed command creates no metadata or slot')
        reserve(100);reserve(100);assert rpc('begin',f"'{uid(100)}'")['dispatch_allowed'];assert not rpc('begin',f"'{uid(100)}'")['dispatch_allowed'];mark('reserve stable ID replay and begin one-dispatch fence')
        reserve(100,owner=2,ok=False);assert rpc('inspect',f"'{uid(100)}'",owner=2) is None;mark('B cannot reserve/finalize A ID; owner derived from session')
        obj(100,owner=2,role='authenticated',ok=False)
        obj(100,role='authenticated');value=rpc('inspect',f"'{uid(100)}'");assert value['state']=='ready' and value['version']==3;mark('upload catalog committed then lost finalize ACK/restart resolves same ID/version3')
        assert count(100,'storage.object.get_authenticated')=='1';assert count(100,'storage.object.get_authenticated',owner=2)=='0';assert actor('SELECT count(*) FROM storage.objects',role='anon')=='0';mark('ready download A allowed B and anon denied by SQL RLS')
        if read_info:
            for op in ['object.get_authenticated_info', 'storage.object.get_authenticated_info']:
                assert count(100, op) == '1'
                assert count(100, op, owner=2) == '0'
                assert actor('SELECT count(*) FROM storage.objects', role='anon', operation=op) == '0'
            mark('ready info permits exact owner A only, with prefixed and unprefixed operations')
            query('UPDATE noura_progress_private.sdk_photo_runtime SET enabled=false;')
            assert count(100, 'object.get_authenticated_info') == '0'
            query('UPDATE noura_progress_private.sdk_photo_runtime SET enabled=true;')
            mark('closing SDK gate denies info as well as downloads')
        for op in ['storage.object.list','storage.object.list_v2','storage.object.sign','storage.object.sign_many','storage.object.get_signed','storage.object.copy','storage.object.move','']:
            assert count(100,op)=='0'
        mark('list/sign/copy/move/unknown SELECT contexts denied even for A')
        actor(f"UPDATE storage.objects SET metadata='{{}}' WHERE name='{uid(1)}/{uid(100)}.jpg'",operation='storage.object.upload_update')
        assert query(f"SELECT metadata->>'size' FROM storage.objects WHERE id='{uid(10100)}'")=='1024'
        obj(100,ok=False);mark('overwrite/upsert/immutable identity cannot replace existing object')
        deletion=rpc('delete',f"'{uid(100)}',3,'{uid(501)}',true");assert deletion['state']=='delete_pending' and not deletion['absence_verified']
        if read_info:
            assert count(100, 'object.get_authenticated_info') == '0'
            mark('delete-pending denies info before object removal')
        assert count(100,'storage.object.get_authenticated')=='0';assert count(100,'storage.object.sign')=='0';assert count(100,'storage.object.list')=='0';assert count(100,'storage.object.delete_many')=='1';mark('tombstone denies download/list/sign while remove-only SELECT remains available')
        actor(f"DELETE FROM storage.objects WHERE name='{uid(1)}/{uid(100)}.jpg'",operation='storage.object.delete_many')
        deletion=rpc('inspect',f"'{uid(100)}'");assert deletion['state']=='deleted' and deletion['absence_verified'] and deletion['version']==5;mark('lost remove ACK/restart privileged exact catalog absence completes once')
        obj(100,ok=False);assert not rpc('begin',f"'{uid(100)}'")['dispatch_allowed'];mark('late privileged catalog insert and immutable path reuse blocked after deleted')
        reserve(110);rpc('begin',f"'{uid(110)}'");pending=rpc('delete',f"'{uid(110)}',2,'{uid(502)}',true");assert pending['state']=='delete_pending' and not pending['absence_verified'];obj(110,ok=False);assert rpc('inspect',f"'{uid(110)}'")['state']=='delete_pending';mark('unknown/in-flight writer plus empty catalog stays pending; late upload cannot revive')
        reserve(111);rpc('begin',f"'{uid(111)}'")
        if read_info:
            assert actor(f"SELECT noura_progress_private.sdk_photo_allowed('{uid(1)}/{uid(111)}.jpg',false)", operation='object.get_authenticated_info') == 'f'
            mark('uploading state does not gain info access')
        # Storage's upsert permission probe uses RETURNING under caller RLS.
        # No upload-context SELECT/UPDATE policy exists, even for a new key.
        actor(f"INSERT INTO storage.objects(id,bucket_id,name,owner_id,version,metadata) VALUES('{uid(10111)}','progress-private','{uid(1)}/{uid(111)}.jpg','{uid(1)}','{uid(20111)}','{{\"size\":1024,\"mimetype\":\"image/jpeg\"}}') ON CONFLICT(bucket_id,name) DO UPDATE SET metadata=EXCLUDED.metadata RETURNING *",operation='storage.object.upload',ok=False)
        assert query(f"SELECT count(*) FROM storage.objects WHERE name='{uid(1)}/{uid(111)}.jpg'")=='0'
        mark('caller upsert probe with RETURNING denied for even an empty reserved path')
        for op in ['storage.object.copy','storage.object.sign_upload_url','storage.s3.upload']:
            obj(111,role='authenticated',operation=op,ok=False)
        obj(111,metadata={'size':5242881,'mimetype':'image/jpeg'},ok=False)
        obj(111,metadata={'size':1024,'mimetype':'image/png'},ok=False)
        mark('signed upload/copy/S3 and oversized or non-JPEG catalog writes denied')
        query("CREATE ROLE proof_fixture_owner NOLOGIN;GRANT USAGE ON SCHEMA noura_progress_private,storage TO proof_fixture_owner;GRANT SELECT,UPDATE ON noura_progress_private.photos,noura_progress_private.sdk_photo_intents TO proof_fixture_owner;GRANT SELECT ON storage.objects TO proof_fixture_owner;GRANT EXECUTE ON FUNCTION noura_progress_private.sdk_photo_actor() TO proof_fixture_owner;ALTER FUNCTION noura_progress_api.sdk_photo_inspect(uuid) OWNER TO proof_fixture_owner;")
        rpc('inspect',f"'{uid(110)}'",ok=False)
        query('ALTER FUNCTION noura_progress_api.sdk_photo_inspect(uuid) OWNER TO postgres;')
        mark('catalog proof fails closed when function owner would be RLS-masked')
        # Hold the actual catalog INSERT transaction after its triggers settled
        # the writer, then race a tombstone on another connection. The same
        # owner lock must make deletion wait, see the committed object, and
        # preserve pending until the Storage API removes it. This is catalog
        # concurrency proof, not an HTTP upload or provider deletion test.
        reserve(112);rpc('begin',f"'{uid(112)}'")
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            insert=pool.submit(actor,
                f"INSERT INTO storage.objects(id,bucket_id,name,owner_id,version,metadata) VALUES('{uid(10112)}','progress-private','{uid(1)}/{uid(112)}.jpg','{uid(1)}','{uid(20112)}','{{\"size\":1024,\"mimetype\":\"image/jpeg\"}}');SELECT pg_sleep(1.5)",
                operation='storage.object.upload',role='storage_fixture_admin')
            for attempt in range(100):
                if query("SELECT count(*) FROM pg_stat_activity WHERE wait_event='PgSleep' AND pid<>pg_backend_pid()")=='1':break
                time.sleep(.01)
            else:raise AssertionError('synthetic writer did not reach held transaction')
            tombstone=pool.submit(rpc,'delete',f"'{uid(112)}',2,'{uid(504)}',true")
            insert.result();d=tombstone.result()
        assert d['state']=='delete_pending' and d['object_present'] and d['writer_settled'] and not d['absence_verified']
        actor(f"DELETE FROM storage.objects WHERE name='{uid(1)}/{uid(112)}.jpg'",operation='storage.object.delete_many')
        assert rpc('inspect',f"'{uid(112)}'")['state']=='deleted'
        obj(112,ok=False)
        mark('concurrent catalog commit then tombstone serialized; no completion before exact absence or late revival')
        reserve(120);d=rpc('delete',f"'{uid(120)}',1,'{uid(503)}',true");assert d['state']=='deleted';mark('never-dispatched intent can retire by privileged absence without fabricating file deletion')
        for n in [201,202]:reserve(n,owner=3)
        def racer(n):
            try:reserve(n,owner=3);return True
            except AssertionError:return False
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:answers=list(pool.map(racer,[203,204]))
        assert sum(answers)==1;assert query(f"SELECT count(*) FROM noura_progress_private.photos WHERE owner_id='{uid(3)}' AND state<>'deleted'")=='3';mark('concurrent final slot serialized in real PostgreSQL; only one third reservation')
        actor("INSERT INTO storage.objects(bucket_id,name,metadata) VALUES('other','keep','{}')",operation='storage.object.upload');assert actor("SELECT count(*) FROM storage.objects WHERE bucket_id='other'",operation='storage.object.list')=='1';mark('other bucket policy behavior preserved')
        actor("SELECT count(*) FROM storage.buckets WHERE id='progress-private'",operation='storage.bucket.list');assert actor("SELECT count(*) FROM storage.buckets WHERE id='progress-private'",operation='storage.bucket.list')=='0';mark('bucket administration guard remains restrictive')
        query(f"UPDATE auth.users SET is_anonymous=true WHERE id='{uid(2)}'");reserve(300,owner=2,ok=False);mark('anonymous authenticated-role JWT/user cannot reserve')
        query(f"DELETE FROM auth.sessions WHERE id='{uid(101)}'");rpc('inspect',f"'{uid(110)}'",ok=False);mark('revoked session cannot reconcile pending metadata')
        if read_info:
            assert actor(f"SELECT noura_progress_private.sdk_photo_allowed('{uid(1)}/{uid(111)}.jpg',false)", operation='object.get_authenticated_info') == 'f'
            query('UPDATE noura_progress_private.sdk_photo_runtime SET enabled=false;')
            query((ROOT / 'supabase/proposals/progress_photo_read_info_rollback.sql').read_text(encoding='utf-8'))
            assert query("SELECT md5(pg_get_functiondef('noura_progress_private.sdk_photo_allowed(text,boolean)'::regprocedure))") == '3166873ab0dd9537dd60cd93d71689e4'
            mark('revoked actor denied and rollback restores exact baseline function')
        if edge_read:
            query((ROOT/'supabase/proposals/progress_photo_read_info_compatibility.sql').read_text(encoding='utf8'))
            edge=(ROOT/'supabase/proposals/progress_photo_edge_read.sql').read_text(encoding='utf8')
            query('UPDATE noura_progress_private.sdk_photo_runtime SET enabled=true;')
            query(edge,ok=False)
            query('UPDATE noura_progress_private.sdk_photo_runtime SET enabled=false;')
            query(edge)
            query(edge,ok=False)
            mark('edge transition exact baseline and closed gates; replay/active install fail atomically')
            query(f"INSERT INTO auth.sessions VALUES('{uid(101)}','{uid(1)}',NULL);")
            query('UPDATE noura_progress_private.sdk_photo_runtime SET enabled=true;')
            # Make a fresh owner3 ready fixture on a distinct day to retain its
            # existing final-slot proof and all owner1 unsettled intents.
            actor(f"SELECT noura_progress_api.sdk_photo_reserve('{uid(400)}',current_date-1,'UTC',1,1024,21,13,'{'a'*64}',true)",owner=3)
            rpc('begin',f"'{uid(400)}'",owner=3);obj(400,owner=3,role='authenticated')
            assert rpc('inspect',f"'{uid(400)}'",owner=3)['state']=='ready'
            assert count(400,'object.get_authenticated',owner=3,state_owner=3)=='0'
            assert count(400,'object.get_authenticated_info',owner=3,state_owner=3)=='1'
            mark('user byte GET denied while exact-owner info/upload still compatible')
            actor(f"SELECT noura_progress_api.edge_photo_inspect('{uid(400)}')",owner=3,ok=False)
            query("UPDATE noura_progress_private.sdk_photo_runtime SET edge_read_not_before=clock_timestamp()-interval '1second';")
            actor(f"SELECT noura_progress_api.edge_photo_inspect('{uid(400)}')",owner=3,ok=False)
            mark('edge reader denied before retirement floor and without explicit cache attestation')
            query("UPDATE noura_progress_private.sdk_photo_runtime SET edge_read_attested_at=clock_timestamp();")
            value=json.loads(actor(f"SELECT noura_progress_api.edge_photo_inspect('{uid(400)}')",owner=3));assert value['owner_id']==uid(3) and value['object_verified']
            actor(f"SELECT noura_progress_api.edge_photo_inspect('{uid(400)}')",owner=1,ok=False)
            actor(f"SELECT noura_progress_api.edge_photo_inspect('{uid(400)}')",owner=3,role='anon',ok=False)
            mark('edge witness exact owner ready3; B/anon denied, no service-role RPC grant')
            assert query("SELECT has_function_privilege('service_role','noura_progress_api.edge_photo_inspect(uuid)','EXECUTE')")=='f'
            query(f"DELETE FROM auth.sessions WHERE id='{uid(103)}'")
            actor(f"SELECT noura_progress_api.edge_photo_inspect('{uid(400)}')",owner=3,ok=False)
            mark('edge witness rejects old unexpired JWT after actual session deletion')
            query('UPDATE noura_progress_private.sdk_photo_runtime SET enabled=false;')
            actor(f"SELECT noura_progress_api.edge_photo_inspect('{uid(400)}')",owner=3,ok=False)
            if args.strict_edge_origin_proposal:
                strict=(ROOT/'supabase/proposals/progress_photo_edge_origin_strict.sql').read_text(encoding='utf8')
                query('UPDATE noura_progress_private.sdk_photo_runtime SET enabled=true;')
                query(strict,ok=False)
                query('UPDATE noura_progress_private.sdk_photo_runtime SET enabled=false,edge_read_attested_at=NULL;')
                query(strict);query(strict,ok=False)
                mark('strict origin closed-only/exact baseline install and replay guard')
                query(f"INSERT INTO auth.sessions VALUES('{uid(103)}','{uid(3)}',NULL);")
                query('UPDATE noura_progress_private.sdk_photo_runtime SET enabled=true;')
                for op in ['object.get_authenticated','object.get_authenticated_info','object.get','object.info','object.list','object.sign','object.copy','object.move','s3.get_object','s3.head_object']:
                    assert count(400,op,owner=3,state_owner=3)=='0'
                mark('strict ready client SELECT denied for every tested byte/info/list/sign/copy/move/S3 operation even with SDK gate open')
                actor(f"SELECT noura_progress_api.sdk_photo_reserve('{uid(401)}',current_date-2,'UTC',1,1024,21,13,'{'a'*64}',true)",owner=3)
                rpc('begin',f"'{uid(401)}'",owner=3);obj(401,owner=3,role='authenticated')
                assert rpc('inspect',f"'{uid(401)}'",owner=3)['object_verified'] is True
                assert count(401,'object.get_authenticated_info',owner=3,state_owner=3)=='0'
                mark('strict mode preserves authenticated upload and privileged owner RPC catalog verification')
                actor(f"SELECT noura_progress_api.edge_photo_inspect('{uid(400)}')",owner=3,ok=False)
                # This pending writer has no object. Check the policy predicate
                # itself, not an empty catalog result mistaken for permission.
                path=f'{uid(1)}/{uid(110)}.jpg'
                assert actor(f"SELECT noura_progress_private.sdk_photo_allowed('{path}',false)",operation='object.delete_many')=='t'
                assert actor(f"SELECT noura_progress_private.sdk_photo_allowed('{path}',false)",operation='object.get_authenticated_info')=='f'
                query('UPDATE noura_progress_private.sdk_photo_runtime SET enabled=false;')
                mark('strict reset requires fresh retirement attestation; pending SELECT is remove-only and stays pending')
            query((ROOT/'supabase/proposals/progress_photo_edge_read_rollback.sql').read_text(encoding='utf8'))
            assert query("SELECT has_function_privilege('authenticated','noura_progress_api.edge_photo_inspect(uuid)','EXECUTE')")=='f'
            assert query(f"SELECT state FROM noura_progress_private.photos WHERE id='{uid(110)}'")=='delete_pending'
            assert count(400,'object.get_authenticated',owner=3,state_owner=3)=='0'
            mark('safe rollback closes/revokes edge, preserves pending and never reopens canonical user GET')
        answer={'status':'PASS_LOCAL_SQL_ONLY','checks':checks,'Storage_API':'NOT_RUN','physical_erasure':'NOT_PROVED','source_sha256':hashlib.sha256(delta.read_bytes()).hexdigest(),'read_info_proposal':read_info,'DEV_calls':0}
        (out/'results.json').write_text(json.dumps(answer,indent=2)+'\n',encoding='utf-8');passed=True;print(json.dumps({'status':answer['status'],'checks':len(checks),'evidence':str(out)}))
    finally:
        if started:tool('pg_ctl','-D',str(data),'-m','immediate','-w','stop')
        if not passed:(out/'FAILED').write_text('Preserve local fixture failure; no DEV.\n',encoding='utf-8')


if __name__=='__main__':main()
