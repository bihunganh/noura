"""Disposable loopback PG17, synthetic rows only. No hosted Auth/DB/Storage.

Reproduce helper EXECUTE denial, then compare the complete old/new snapshots
under honest postgres/read-only identities. Never grants helper execution.
"""
import json
import os
from pathlib import Path
import re
import sys
import unittest

import d1_readonly_preflight_offline_v01 as p
import d1_readonly_recorder_offline_v01 as recorder

ORIGIN=Path('C:/dev/noura-m2-workout-20261202-151651-verified')
sys.path.insert(0,str(ORIGIN/'test/supabase'))
from progress_api_postgres_harness import ProgressPostgres

PG=Path('C:/Users/naru miner/AppData/Local/NouraAI/validation/20261203-m2-postgres-runtime/pgsql/bin')
EVIDENCE=Path(os.environ['LOCALAPPDATA'])/'NouraAI/validation/20261209-m3-d1-readonly-fix-offline-v01'


class Tests(unittest.TestCase):
    def test_real_readonly_denial_projection_equivalence_and_audit_recording(self):
        lab=ProgressPostgres(PG,EVIDENCE)
        # Only this owned fixture's child environment; no provider credentials.
        lab.env={k:v for k,v in lab.env.items() if k.upper() in {
            'PATH','SYSTEMROOT','SYSTEMDRIVE','WINDIR','TEMP','TMP','USERPROFILE',
            'APPDATA','LOCALAPPDATA','PGPASSWORD','PGCONNECT_TIMEOUT','PGAPPNAME'}}
        with lab as db:
            db.query("""
CREATE ROLE anon NOLOGIN NOBYPASSRLS; CREATE ROLE authenticated NOLOGIN NOBYPASSRLS;
CREATE ROLE service_role NOLOGIN BYPASSRLS; CREATE ROLE supabase_storage_admin NOLOGIN;
CREATE ROLE supabase_read_only_user NOLOGIN BYPASSRLS;
GRANT pg_read_all_data TO supabase_read_only_user;
CREATE SCHEMA extensions; CREATE SCHEMA auth; CREATE SCHEMA storage;
CREATE FUNCTION auth.jwt() RETURNS jsonb LANGUAGE sql STABLE AS
 $$ SELECT coalesce(nullif(current_setting('request.jwt.claims',true),'')::jsonb,'{}') $$;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT (auth.jwt()->>'sub')::uuid $$;
CREATE TABLE auth.users(id uuid PRIMARY KEY,email text,is_anonymous boolean DEFAULT false,
 deleted_at timestamptz,banned_until timestamptz,email_confirmed_at timestamptz);
CREATE TABLE auth.sessions(id uuid PRIMARY KEY,user_id uuid,not_after timestamptz);
CREATE TABLE public.profiles(id uuid PRIMARY KEY,nickname text,onboarding_completed_at timestamptz);
CREATE SCHEMA supabase_migrations;
CREATE TABLE supabase_migrations.schema_migrations(version text PRIMARY KEY,name text);
CREATE TABLE storage.buckets(id text PRIMARY KEY,name text,public boolean DEFAULT false,
 type text DEFAULT 'STANDARD',file_size_limit bigint,allowed_mime_types text[],
 versioning_status text DEFAULT 'DISABLED',lifecycle_configuration jsonb);
CREATE TABLE storage.objects(id int PRIMARY KEY,bucket_id text,name text);
ALTER TABLE storage.objects OWNER TO supabase_storage_admin;
ALTER TABLE storage.buckets OWNER TO supabase_storage_admin;
ALTER TABLE storage.objects ENABLE ROW LEVEL SECURITY;ALTER TABLE storage.buckets ENABLE ROW LEVEL SECURITY;
""")
            for name in ('progress_extension_v01.sql','progress_foundation_v01.sql','progress_api_v01.sql'):
                db.query((p.ROOT/'supabase/proposals'/name).read_text(encoding='utf-8'))
            owners={k:v['owner_id'] for k,v in p.baseline()['accounts'].items()}
            aliases={'A':'hunganh@example.com','B':'dev-b@example.test'}
            for actor,uid in owners.items():
                db.query("INSERT INTO auth.users(id,email,email_confirmed_at) VALUES("+db.literal(uid)+','+db.literal(aliases[actor])+",now());"
                    "INSERT INTO public.profiles VALUES("+db.literal(uid)+",'Synthetic',now());"
                    "INSERT INTO noura_progress_private.account_preferences(owner_id,timezone_iana,version) VALUES("+db.literal(uid)+",'Asia/Ho_Chi_Minh',1);")
            for migration in p.baseline()['baseline']['expected_migrations']:
                db.query('INSERT INTO supabase_migrations.schema_migrations VALUES('+db.literal(migration['version'])+','+db.literal(migration['name'])+');')
            # IDs are fixed approved namespace identities, but all values are synthetic.
            old_sql=(p.ROOT/'tools/progress_runtime/sr2_v2_metadata.READONLY.sql').read_text(encoding='utf-8')
            wanted=json.loads(re.search(r"wanted AS \(SELECT '(.*?)'::jsonb AS j\)",old_sql,re.S)[1])
            ids=wanted['ids'];keys=wanted['keys'];a=owners['A'];b=owners['B']
            phase={'id':ids[0],'owner_id':a,'start_date':'2026-12-01','end_date':'2026-12-02',
                   'name':'Giai đoạn "Việt"','objective':'Dòng một\nDòng hai','note':'C:\\synthetic',
                   'version':2,'deleted_at':None}
            def insert(table,values):
                columns=','.join(values)
                literals=','.join('NULL' if v is None else db.literal(json.dumps(v,ensure_ascii=False) if isinstance(v,(dict,list)) else str(v)) for v in values.values())
                db.query('INSERT INTO '+table+'('+columns+') VALUES('+literals+');')
            insert('noura_progress_private.goal_phases',phase)
            insert('noura_progress_private.goal_phases',{**phase,'id':ids[1],'name':'Deleted phase',
                'deleted_at':'2026-12-01T01:00:00Z'})
            metric={'id':ids[2],'owner_id':a,'metric_date':'2026-12-01','timezone_snapshot':'Asia/Ho_Chi_Minh',
                    'weight_kg':'70.10','waist_cm':None,'version':3}
            insert('noura_progress_private.daily_metrics',metric)
            insert('noura_progress_private.daily_metrics',{**metric,'id':ids[3],'owner_id':b,
                'weight_kg':None,'waist_cm':None,'deleted_at':'2026-12-01T01:00:00Z'})
            # Preserve duplicate same-key previews rather than collapsing a set.
            for i in range(2):
                insert('noura_progress_private.previews',{'id':'80000000-0000-4000-8000-00000000000'+str(i),
                    'owner_id':a,'command_key':keys[0],'contract_version':'noura-progress-server-v1',
                    'operation':'metric_patch','canonical_envelope':'{}','expected_version':2,'warning_set':[],
                    'session_id':'90000000-0000-4000-8000-000000000001',
                    'issued_at':'2026-12-01T00:00:00Z','expires_at':'2026-12-01T00:05:00Z'})
            insert('noura_progress_private.mutation_receipts',{'owner_id':a,'command_key':keys[0],
                'contract_version':'noura-progress-server-v1','operation':'metric_patch','canonical_envelope':'{}',
                'result_snapshot':{'saved':{'id':ids[2],'version':3}}})
            db.check('helper execution is denied before and after observations',
                db.query("SELECT NOT has_function_privilege('supabase_read_only_user','noura_progress_api.phase_json(noura_progress_private.goal_phases)','EXECUTE') AND NOT has_function_privilege('supabase_read_only_user','noura_progress_api.metric_json(noura_progress_private.daily_metrics)','EXECUTE');")=='t')
            # New local connection only: PostgreSQL reports both session/current
            # identities honestly; no normalization of the observation payload.
            readonly='SET SESSION AUTHORIZATION supabase_read_only_user;BEGIN READ ONLY;'
            db.query(readonly+old_sql+'ROLLBACK;',state='42501')
            db.check('legacy full namespace reproduces SQLSTATE42501',True)
            old=json.loads(db.query('WITH original AS MATERIALIZED ('+old_sql.rstrip().removesuffix(';')+
                                    ') SELECT to_jsonb(x) FROM original x;'))
            new=json.loads(db.query(readonly+p.namespace_sql()+'ROLLBACK;'))
            who=p.observer(new['observer'])
            db.check('actual read-only role and readonly transaction are retained',who['current_user']==p.ROLE and who['transaction_read_only'] is True)
            ns=new['snapshot']['sdk_read_metadata']['namespace']
            db.check('complete namespace JSON matches legacy query executed by administrator',
                     p.same(ns,old['sdk_read_metadata']['namespace']))
            db.check('namespace hash equality across honest identities',p.digest(ns)==p.digest(old['sdk_read_metadata']['namespace']))
            db.check('business schema and count fields identical except actual observer',
                p.same({k:v for k,v in new['snapshot']['sdk_read_metadata']['base'].items() if k not in {'observed_at','current_user','schema'}},
                       {k:v for k,v in old['sdk_read_metadata']['base'].items() if k not in {'observed_at','current_user','schema'}}))
            schema=lambda row:{k:v for k,v in row['sdk_read_metadata']['base']['schema'].items() if k!='observed_at'}
            db.check('full schema catalog equality',p.same(schema(new['snapshot']),schema(old)))
            db.check('alias booleans and media-absence truth unchanged',new['snapshot']['aliases_match'] is True and new['snapshot']['media_absent'] is True)
            db.check('duplicate preview multiset retained',len(ns['previews'])==2 and ns['previews'][0]==ns['previews'][1])
            phase_result=next(x['row'] for x in ns['phases'] if x['row']['id']==ids[0])
            db.check('Unicode, quotes and embedded newline preserved',phase_result['name']==phase['name'] and phase_result['objective']==phase['objective'])
            db.check('nullable metric and deleted tombstone preserved',ns['metrics'][0]['row']['weight_kg']=='70.10' and ns['metrics'][1]['row']['deleted'] is True and ns['metrics'][1]['row']['waist_cm'] is None)
            for weight,waist in [('0.01','1000'),('70.10','80.00'),('999.99',None),(None,'0.01')]:
                db.query('UPDATE noura_progress_private.daily_metrics SET weight_kg='+('NULL' if weight is None else db.literal(weight))+',waist_cm='+('NULL' if waist is None else db.literal(waist))+' WHERE id='+db.literal(ids[2])+';')
                direct=p.METRIC_PROJECTION.replace('p.','m.')
                equal=db.query("SELECT noura_progress_api.metric_json(m)="+direct+" FROM noura_progress_private.daily_metrics m WHERE id="+db.literal(ids[2])+';')
                db.check('exact decimal projection '+str((weight,waist)),equal=='t')
            audit=json.loads(db.query(readonly+p.audit_sql()+'ROLLBACK;'))
            from d1_deployment_v06 import BLUEPRINT
            blue=json.loads(BLUEPRINT.read_text(encoding='utf-8'))
            observed=p.audit_observation(audit,blue)
            db.check('actual audit interpreted under readonly role',observed['stage']==0 and observed['observed_current_user']==p.ROLE)
            db.check('catalog writer and observed identity not conflated',audit['catalog_executor']['name']=='postgres' and audit['audit']['d1_audit']['current_user']==p.ROLE)
            db.check('false observer ownership remains false and DDL unproven',observed['preconditions']['policy_owner_ok'] is False and observed['executor_permission_proven'] is False and observed['mutation_permitted'] is False)
            rec=recorder.ObservationRecorder('SYNTHETIC-pg17');rec.reserve('AUDIT_POST','1'*64)
            event=rec.audit('AUDIT_POST',audit,blue)
            db.check('actual PG audit without PRE retained as partial observation',event['status']=='OBSERVED_NO_PRE_BASELINE' and not rec.assessment()['deployment_pass'])
            proc=db.raw(readonly+"INSERT INTO storage.buckets(id,name) VALUES('must-not-exist','synthetic');ROLLBACK;")
            db.check('read-only DML attempt denied',proc.returncode!=0 and re.search(r'ERROR:\s+(42501|25006)\b',proc.stderr) is not None)
            db.check('no bucket or object rows created',db.query('SELECT (SELECT count(*) FROM storage.buckets)+(SELECT count(*) FROM storage.objects);')=='0')
            db.check('no helper execute grant added',db.query("SELECT NOT has_function_privilege('supabase_read_only_user','noura_progress_api.phase_json(noura_progress_private.goal_phases)','EXECUTE');")=='t')
            # Loss of RLS visibility must never be normalized into a successful read.
            db.query('ALTER ROLE supabase_read_only_user NOBYPASSRLS;')
            try:
                filtered=json.loads(db.query(readonly+p.namespace_sql()+'ROLLBACK;'))
                with self.assertRaises(p.Rejected):p.observer(filtered['observer'])
                db.check('lost BYPASSRLS visibility rejected rather than accepting empty rows',filtered['observer']['role']['bypass'] is False)
            finally:
                db.query('ALTER ROLE supabase_read_only_user BYPASSRLS;')
            db.check('synthetic loopback only; zero hosted requests',True)


if __name__=='__main__':unittest.main()
