"""NEW disposable PG17 synthetic cluster + actual D1 controller/loopback bridge.
No hosted SQL/Auth/fixture/Storage. Never starts/resets any old cluster.
"""
import hashlib
import json
import os
from pathlib import Path
import secrets
import socket
import subprocess
import threading
import uuid

import d1_offline_v01 as d
from test_d1_offline_v01 import Lab

PG = Path('C:/Users/naru miner/AppData/Local/NouraAI/validation/20261203-m2-postgres-runtime/pgsql/bin')
BASE = Path('C:/Users/naru miner/AppData/Local/NouraAI/validation/20261208-m3-d1-activation-v2')


def main():
    run = BASE/('pg-'+uuid.uuid4().hex); run.mkdir(parents=True, exist_ok=False)
    data = run/'data'
    with socket.socket() as sock:
        sock.bind(('127.0.0.1', 0)); port = sock.getsockname()[1]
    env = {k:v for k,v in os.environ.items() if k.upper() in
           {'PATH','SYSTEMROOT','SYSTEMDRIVE','WINDIR','TEMP','TMP','USERPROFILE','APPDATA','LOCALAPPDATA'}}
    env.update(PGPASSWORD=secrets.token_urlsafe(32), PGCONNECT_TIMEOUT='5', PGAPPNAME='noura_d1_synthetic')
    flags = subprocess.CREATE_NO_WINDOW if os.name == 'nt' else 0
    started = False
    checks = []
    lock = threading.Lock()
    deny = (d.ROOT/'supabase/proposals/progress_media_storage_deny_v01.sql').read_bytes().decode('utf-8')
    media = (d.ROOT/'supabase/proposals/progress_media_grants_v01.sql').read_bytes().decode('utf-8')
    oracle_sql = (d.ROOT/'supabase/proposals/progress_media_d1_catalog_v01.sql').read_text(encoding='utf-8')

    def tool(name, *args):
        log = run/(name+'-'+uuid.uuid4().hex+'.log')
        with log.open('wb') as out:
            p = subprocess.run([str(PG/(name+'.exe')), *args], env=env, stdout=out,
                               stderr=subprocess.STDOUT, timeout=30, creationflags=flags)
        assert p.returncode == 0, (name, str(log))
        return log.read_text(encoding='utf-8', errors='replace')

    def query(sql, db='postgres', state=None, user='postgres'):
        command = [str(PG/'psql.exe'), '-X','-h','127.0.0.1','-p',str(port),'-U',user,
                   '-d',db,'-Atq','-v','ON_ERROR_STOP=1','-v','VERBOSITY=sqlstate']
        p = subprocess.run(command, input=sql, text=True, encoding='utf-8',
                           capture_output=True, env=env, timeout=20, creationflags=flags)
        if state: assert p.returncode != 0 and state in p.stderr, (state,p.stderr)
        else: assert p.returncode == 0, p.stderr
        return p.stdout.strip()

    def check(name, sql, expected='t', state=None, db='oracle'):
        value = query(sql,db,state)
        assert state or value == expected,(name,value,expected)
        checks.append({'name':name,'status':'PASS','SQLSTATE':state})

    foundation = (d.ROOT/'supabase/proposals/progress_foundation_v01.sql').read_text(encoding='utf-8')
    photos = 'CREATE TABLE noura_progress_private.photos ('+foundation.split('CREATE TABLE noura_progress_private.photos (',1)[1].split('\n);',1)[0]+'\n);'
    setup = '''
CREATE SCHEMA auth; CREATE TABLE auth.users(id uuid PRIMARY KEY,is_anonymous boolean,deleted_at timestamptz,banned_until timestamptz);
CREATE TABLE auth.sessions(id uuid PRIMARY KEY,user_id uuid,not_after timestamptz);
CREATE TABLE public.profiles(id uuid PRIMARY KEY,onboarding_completed_at timestamptz,nickname text);
CREATE SCHEMA noura_progress_private;
CREATE SCHEMA storage;
CREATE TABLE storage.buckets(id text PRIMARY KEY,name text NOT NULL,public boolean NOT NULL DEFAULT false,
 type text NOT NULL DEFAULT 'STANDARD',file_size_limit bigint,allowed_mime_types text[],
 versioning_status text NOT NULL DEFAULT 'DISABLED',lifecycle_configuration jsonb);
CREATE TABLE storage.objects(id int PRIMARY KEY,bucket_id text NOT NULL,name text,owner_id text);
ALTER TABLE storage.buckets OWNER TO storage_owner; ALTER TABLE storage.objects OWNER TO storage_owner;
ALTER TABLE storage.objects ENABLE ROW LEVEL SECURITY; ALTER TABLE storage.buckets ENABLE ROW LEVEL SECURITY;
GRANT USAGE ON SCHEMA storage TO anon,authenticated,service_role;
GRANT ALL ON storage.objects,storage.buckets TO anon,authenticated,service_role;
CREATE POLICY existing_broad_objects ON storage.objects FOR ALL TO PUBLIC USING(true) WITH CHECK(true);
CREATE POLICY existing_broad_buckets ON storage.buckets FOR ALL TO PUBLIC USING(true) WITH CHECK(true);
INSERT INTO storage.buckets(id,name) VALUES('other','other');
INSERT INTO storage.objects VALUES(1,'other','a.jpg','syntheticA'),(2,'other','b.jpg','syntheticB');
'''+photos

    def database(name): query('CREATE DATABASE '+name+';');query(setup,name)
    def facts(db): return json.loads(query("SET search_path='';"+oracle_sql,db))
    def sha(v): return hashlib.sha256(d.canonical(v)).hexdigest()
    def add_target(db='oracle'):
        query("INSERT INTO storage.buckets(id,name,file_size_limit,allowed_mime_types) VALUES('progress-private','progress-private',5242880,ARRAY['image/jpeg']);INSERT INTO storage.objects VALUES(3,'progress-private','a.jpg','syntheticA'),(4,'progress-private','b.jpg','syntheticB');",db)

    try:
        assert '17.' in tool('postgres','--version')
        pw = run/'password.txt'; pw.write_text(env['PGPASSWORD'],encoding='utf-8')
        try: tool('initdb','-D',str(data),'-U','synthetic_admin','--encoding=UTF8','--no-locale','--auth-host=scram-sha-256','--auth-local=scram-sha-256','--pwfile='+str(pw))
        finally: pw.unlink()
        tool('pg_ctl','-D',str(data),'-l',str(run/'server.log'),'-o',f'-h 127.0.0.1 -p {port}','-w','start');started=True
        # Bootstrap role attributes cannot be changed in PostgreSQL. A separate
        # synthetic bootstrap permits an honest non-superuser postgres scenario.
        query("CREATE ROLE postgres LOGIN SUPERUSER PASSWORD '"+env['PGPASSWORD']+"';",user='synthetic_admin')
        query('CREATE ROLE anon NOLOGIN;CREATE ROLE authenticated NOLOGIN;CREATE ROLE service_role NOLOGIN BYPASSRLS;CREATE ROLE storage_owner NOLOGIN;')
        database('oracle'); query(deny,'oracle'); query(media,'oracle')
        f = facts('oracle')
        expected_deny,expected_media = sha(f['deny']),sha(f['media'])
        assert len(f['deny']) == 2 and all(not p['permissive'] and p['command']=='*' and p['roles']==['anon','authenticated'] for p in f['deny'])
        checks.append({'name':'exact new restrictive policy catalog, old broad policies coexist','status':'PASS'})
        check('four RLS media tables disabled one config seed',"SELECT (SELECT count(*) FROM pg_class WHERE relnamespace='noura_media_private'::regnamespace AND relkind='r' AND relrowsecurity)=4 AND (SELECT count(*)=1 AND bool_and(NOT enabled) FROM noura_media_private.runtime_config);")
        check('build artifact and grant rows empty',"SELECT (SELECT count(*) FROM noura_media_private.normalizer_builds)+(SELECT count(*) FROM noura_media_private.normalized_artifacts)+(SELECT count(*) FROM noura_media_private.read_grants)=0;")
        check('service-only nine functions ACL',"SELECT count(*)=9 AND bool_and(NOT has_function_privilege('anon',p.oid,'execute') AND NOT has_function_privilege('authenticated',p.oid,'execute')) FROM pg_proc p WHERE pronamespace IN ('noura_media_private'::regnamespace,'noura_media_api'::regnamespace);")
        # New audit runtime path, including XML exact counts and private role graph.
        import d1_deployment_v02 as deployment
        new_sql=(d.ROOT/'tools/progress_runtime/d1_audit_v02.READONLY.sql').read_text(encoding='utf-8')
        audit=json.loads(query(new_sql,'oracle'))
        assert audit['runtime_rows']==1 and audit['enabled_rows']==0
        assert all(audit[k]==0 for k in ['build_rows','artifact_rows','grant_rows'])
        assert audit['api_relations']==[] and audit['d1']['client_role_graph_safe'] is True
        checks.append({'name':'NEW audit actual PG exact XML counts/config and role graph','status':'PASS'})
        candidate={'kind':'NOURA_D1_CANONICAL_CATALOG_BLUEPRINT_V2',
          'deny_catalog':audit['d1']['deny'],'media_catalog':audit['d1']['media'],
          'deny_catalog_sha256':deployment.definition_fp(audit['d1']['deny']),
          'media_catalog_sha256':deployment.definition_fp(audit['d1']['media']),
          'deny_source_sha256':d.digest(d.ROOT/'supabase/proposals/progress_media_storage_deny_v01.sql'),
          'media_source_sha256':d.digest(d.ROOT/'supabase/proposals/progress_media_grants_v01.sql'),
          'catalog_query_sha256':d.digest(d.ROOT/'tools/progress_runtime/d1_audit_v02.READONLY.sql'),
          'normalization':'SQL definition CRLF to LF only, never namespace data'}
        (run/'candidate-blueprint.json').write_text(json.dumps(candidate,indent=2)+'\n',encoding='utf-8')
        public_path=json.loads(query("SET search_path='public';"+new_sql,'oracle'))
        empty_path=json.loads(query("SET search_path='';"+new_sql,'oracle'))
        assert deployment.definition_fp(public_path['d1']['media'])==deployment.definition_fp(empty_path['d1']['media'])
        checks.append({'name':'NEW canonical media catalog independent of incoming search_path','status':'PASS'})
        database('audit_empty')
        empty=json.loads(query(new_sql,'audit_empty'))
        assert empty['runtime_rows'] is None and empty['d1']['deny']==[] and empty['d1']['media']['schemas']==[]
        checks.append({'name':'NEW audit absent-schema branch safe before DDL','status':'PASS'})
        query(deny,'audit_empty');empty=json.loads(query(new_sql,'audit_empty'))
        assert empty['runtime_rows'] is None and len(empty['d1']['deny'])==2
        checks.append({'name':'NEW audit deny-only prefix has no media-state SQL errors','status':'PASS'})
        query("CREATE PROCEDURE public.audit_proc() LANGUAGE sql AS 'SELECT 1';CREATE FUNCTION public.audit_trigger() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN RETURN NEW; END';CREATE TRIGGER audit_hook BEFORE INSERT ON storage.objects FOR EACH ROW EXECUTE FUNCTION public.audit_trigger();CREATE FUNCTION public.audit_event() RETURNS event_trigger LANGUAGE plpgsql AS 'BEGIN NULL; END';CREATE EVENT TRIGGER audit_ddl ON ddl_command_end EXECUTE FUNCTION public.audit_event();",'audit_empty')
        paths=json.loads(query(new_sql,'audit_empty'))
        assert any('audit_proc' in f['signature'] for f in paths['functions'])
        assert any(t['name']=='audit_hook' for t in paths['triggers'])
        assert any(t['name']=='audit_ddl' for t in paths['event_triggers'])
        checks.append({'name':'NEW audit inventories procedures table triggers and DDL event triggers','status':'PASS'})
        add_target()
        for role in ('anon','authenticated'):
            prefix='SET ROLE '+role+';'
            check(role+' cannot see either owner target objects',prefix+"SELECT count(*)=0 FROM storage.objects WHERE bucket_id='progress-private';")
            check(role+' other bucket objects preserved',prefix+"SELECT count(*)=2 FROM storage.objects WHERE bucket_id='other';")
            check(role+' bucket metadata target hidden',prefix+"SELECT count(*)=0 FROM storage.buckets WHERE id='progress-private';")
            check(role+' target insert denied',prefix+"INSERT INTO storage.objects VALUES(5,'progress-private','x','syntheticA');",state='42501')
            check(role+' other-to-target move denied',prefix+"UPDATE storage.objects SET bucket_id='progress-private' WHERE id=1;",state='42501')
            check(role+' target-to-other move hidden',prefix+"WITH a AS(UPDATE storage.objects SET bucket_id='other' WHERE id=3 RETURNING id) SELECT count(*)=0 FROM a;")
            check(role+' target delete hidden',prefix+"WITH a AS(DELETE FROM storage.objects WHERE id=3 RETURNING id) SELECT count(*)=0 FROM a;")
            check(role+' target overwrite hidden',prefix+"WITH a AS(UPDATE storage.objects SET name='x' WHERE id=3 RETURNING id) SELECT count(*)=0 FROM a;")
            check(role+' target bucket create denied',prefix+"INSERT INTO storage.buckets(id,name) VALUES('progress-private','x');",state='42501')
            check(role+' target bucket public update hidden',prefix+"WITH a AS(UPDATE storage.buckets SET public=true WHERE id='progress-private' RETURNING id) SELECT count(*)=0 FROM a;")
            check(role+' target bucket delete hidden',prefix+"WITH a AS(DELETE FROM storage.buckets WHERE id='progress-private' RETURNING id) SELECT count(*)=0 FROM a;")
            check(role+' other bucket delete remains allowed rollback',prefix+"BEGIN;WITH a AS(DELETE FROM storage.objects WHERE id=1 RETURNING id) SELECT count(*)=1 FROM a;ROLLBACK;")
            check(role+' other object insert remains allowed rollback',prefix+"BEGIN;WITH a AS(INSERT INTO storage.objects VALUES(6,'other','x','syntheticA') RETURNING id) SELECT count(*)=1 FROM a;ROLLBACK;")
        check('service bypass remains server-only',"SET ROLE service_role;SELECT count(*)=2 FROM storage.objects WHERE bucket_id='progress-private';")
        check('disabled service grant cannot execute body',"SET ROLE service_role;SELECT noura_media_api.mint_progress_media_grant_v01(NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);",state='42501')
        check('same SQL cannot reapply',deny,state='P0001')
        database('bad_rls');query('ALTER TABLE storage.objects DISABLE ROW LEVEL SECURITY;','bad_rls')
        check('RLS off rejects before any policy creation',deny,state='P0001',db='bad_rls')
        check('failed transaction no first policy',"SELECT NOT EXISTS(SELECT 1 FROM pg_policy WHERE polname LIKE 'noura_media%');",db='bad_rls')
        database('collision');add_target('collision')
        check('existing target collision denied',deny,state='P0001',db='collision')
        database('bad_role');query('GRANT service_role TO authenticated;')
        try: check('service role inheritance denied',deny,state='P0001',db='bad_role')
        finally: query('REVOKE service_role FROM authenticated;')
        query('ALTER ROLE authenticated BYPASSRLS;')
        try: check('BYPASS role denied',deny,state='P0001',db='bad_role')
        finally: query('ALTER ROLE authenticated NOBYPASSRLS;')
        database('owner_graph');query('GRANT storage_owner TO authenticated;')
        try:
            assert facts('owner_graph')['client_role_graph_safe'] is False
            checks.append({'name':'catalog detects inherited Storage-owner bypass that candidate SQL alone does not cover','status':'PASS'})
        finally: query('REVOKE storage_owner FROM authenticated;')
        # Non-superuser postgres has no managed-table ownership: transactional
        # permission failure, no fallback ALTER OWNER or role elevation by runner.
        database('no_owner')
        query('ALTER ROLE postgres NOSUPERUSER;',user='synthetic_admin')
        try:
            assert facts('no_owner')['policy_owner_ok'] is False
            check('non-owner postgres permission failure rolls back candidate',deny,state='42501',db='no_owner')
            check('non-owner failure leaves no partial policy',"SELECT NOT EXISTS(SELECT 1 FROM pg_policy WHERE polname LIKE 'noura_media%');",db='no_owner')
        finally: query('ALTER ROLE postgres SUPERUSER;',user='synthetic_admin')
        # Concurrent candidates: exactly one wins, the other's transaction stops.
        database('race');barrier=threading.Barrier(2);outcomes=[]
        def racer():
            barrier.wait()
            try: query(deny,'race');outcomes.append('PASS')
            except AssertionError: outcomes.append('STOP')
        threads=[threading.Thread(target=racer) for _ in range(2)]
        for t in threads:t.start()
        for t in threads:t.join(25)
        assert sorted(outcomes)==['PASS','STOP'],outcomes
        check('concurrent apply exactly two owned policies no partial duplicates',"SELECT count(*)=2 FROM pg_policy WHERE polname LIKE 'noura_media%';",db='race')
        # Real controller uses HTTP bridge, actual local SQL and catalog digests.
        database('runnerlab')
        with Lab() as lab:
            lab.recipe=d.Recipe('1'*64,'2'*64,'3'*64,expected_deny,expected_media)
            lab.sql_apply=lambda i,s:query(s,'runnerlab')
            original_catalog=lab.catalog
            def catalog():
                with lock:
                    fact=facts('runnerlab');base=original_catalog()
                    base.update(deny_catalog_sha256=sha(fact['deny']) if fact['deny'] else None,
                        media_catalog_sha256=sha(fact['media']) if fact['media']['schemas'] else None,
                        storage_rls=fact['storage_rls'],policy_owner_ok=fact['policy_owner_ok'],
                        client_bypass_absent=fact['client_role_graph_safe'])
                    if fact['media']['schemas']:
                        base['runtime_enabled']=query('SELECT enabled FROM noura_media_private.runtime_config;','runnerlab')=='t'
                        base['other_media_rows']=int(query('SELECT (SELECT count(*) FROM noura_media_private.normalizer_builds)+(SELECT count(*) FROM noura_media_private.normalized_artifacts)+(SELECT count(*) FROM noura_media_private.read_grants);','runnerlab'))
                    return base
            # Avoid calling the hook recursively; get baseline model once per
            # snapshot by temporarily disabling only its synthetic hook.
            def hooked_catalog():
                lab.catalog_hook=None
                try:return catalog()
                finally:lab.catalog_hook=hooked_catalog
            lab.catalog_hook=hooked_catalog
            journal=d.Journal(run/'runner-claim',lab.recipe)
            result=d.Runner(lab.recipe,lab.admin,lab.storage,journal).run()
            assert result['status']=='PASS',result
            assert len(lab.calls)==12
            checks.append({'name':'12slot controller with actual SQL and canonical PG catalog matches oracle','status':'PASS'})
        # v2 controller consumes actual local PG audit replies and executes both
        # exact SQL candidates. Namespace/project/config/Storage HTTP remain
        # explicitly synthetic; bucket DML below is only a LOCAL API surrogate.
        from test_d1_deployment_v02 import Model
        database('v2lab');query('DELETE FROM storage.objects;DELETE FROM storage.buckets;','v2lab')
        v2root=run/'v2-model';v2root.mkdir()
        model=Model(deployment.read(deployment.PACKAGE),v2root)
        for slot in deployment.SLOTS:
            if slot.startswith('AUDIT'):
                model.b.request(slot)
                model.b.accept(slot,[{'d1_audit':json.loads(query(new_sql,'v2lab'))}])
                if slot=='AUDIT_PRE':model.review()
            elif slot in ('APPLY_DENY','APPLY_RPC'):
                model.b.request(slot);query(deny if slot=='APPLY_DENY' else media,'v2lab')
                model.stage=1 if slot=='APPLY_DENY' else 2
                model.b.accept(slot,{'success':True})
            else:
                if slot=='BUCKET_CREATE':
                    query("INSERT INTO storage.buckets(id,name,type,public,file_size_limit,allowed_mime_types,versioning_status) VALUES('progress-private','progress-private','STANDARD',false,5242880,ARRAY['image/jpeg'],'DISABLED');",'v2lab')
                model.step(slot)
        assert model.b.finalize()['status']=='PASS_DISABLED_INFRA_EMPTY_BUCKET'
        assert len(list(v2root.glob('*.dispatched.json')))==20
        checks.append({'name':'NEW20slot controller actual PG SQL/catalog integration; namespace/config/Storage synthetic','status':'PASS'})
        result={'kind':'D1_LOCAL_PG17_SYNTHETIC_ONLY','status':'PASS','checks':checks,
                'SQL_sha256':d.digest(d.ROOT/'supabase/proposals/progress_media_storage_deny_v01.sql'),
                'expected_deny_catalog_sha256':expected_deny,'expected_media_catalog_sha256':expected_media,
                'hosted_Auth_DEV_Storage_requests':0,'cluster':str(run)}
        (run/'result.json').write_text(json.dumps(result,indent=2)+'\n',encoding='utf-8')
        print(json.dumps({'status':'PASS','checks':len(checks),'cluster':str(run)}),flush=True)
    finally:
        if started:
            tool('pg_ctl','-D',str(data),'-m','fast','-w','stop')
            (run/'stopped.json').write_text('{"server_stopped":true}\n',encoding='utf-8')


if __name__=='__main__':main()
