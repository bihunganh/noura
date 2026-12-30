"""Synthetic D1 protocol + actual loopback HTTP adapter tests. No DEV calls."""
from copy import deepcopy
from datetime import timedelta
from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer
import json
import os
from pathlib import Path
import tempfile
import threading
import unittest
from unittest.mock import patch

import d1_deployment_v02 as d
import d1_https_v02 as w


def metadata():
    import test_sdk_read_runner as old
    return old.synthetic_metadata('post')['database']


class Model:
    def __init__(self,p,root):
        self.p=deepcopy(p);self.root=Path(root);self.stage=0;self.blue=d.read(d.BLUEPRINT)
        old=d.frozen_reader();db=metadata()
        self.p['SR2_namespace_stable_sha256']=d.s.sha(old.stable({'database':db}).encode())
        self.b=d.Broker(self.root,self.p,b'SYNTHETIC_D1_SEAL_NOT_REAL_KEY___')
        d.write(self.root/'claim.json',{'run_id':p['planned_run_id'],'synthetic':True})
        self.http={
          'REST_CONFIG_PRE':w.sanitize('REST_CONFIG_PRE',200,{'db_schema':'public,noura_progress_api','db_extra_search_path':'public,extensions','jwt_secret':'DO_NOT_PERSIST_JWT_SECRET'}),
          'STORAGE_CONFIG_PRE':w.sanitize('STORAGE_CONFIG_PRE',200,{'fileSizeLimit':10485760,'capabilities':{'object_versioning':True},'migrationVersion':'synthetic-current'}),
          'BUCKET_PRE':{'status':404,'bucket':None},
          'BUCKET_CREATE':{'status':200,'name':'progress-private'},
          'BUCKET_VERIFY':{'status':200,'bucket':{k:v for k,v in w.BUCKET.items() if k!='type'}},
        }
        self.http['REST_CONFIG_POST']=self.http['REST_CONFIG_PRE']
        self.http['STORAGE_CONFIG_POST']=self.http['STORAGE_CONFIG_PRE']
        self.http['BUCKET_POST']=self.http['BUCKET_VERIFY']

    def audit(self):
        media=self.blue['media_catalog'] if self.stage>=2 else {'schemas':[],'relations':[],'functions':[]}
        value={'observed_at':d.now().isoformat(),'current_user':'postgres',
          'd1':{'deny':self.blue['deny_catalog'] if self.stage>=1 else [],'media':deepcopy(media),
                'storage_rls':True,'policy_owner_ok':True,'client_role_graph_safe':True},
          'api_relations':[],'buckets':[{**w.BUCKET,'lifecycle_configuration':None}] if self.stage==3 else [],
          'object_counts':{},'bucket_columns':['id','name','public','type','file_size_limit','allowed_mime_types','versioning_status','lifecycle_configuration'],
          'role_graph':[],'roles':[],'policies':[],'default_acl':[],'api_overrides':[],
          'functions':[{'schema':'public','signature':'public.synthetic_safe()','definition':'SELECT 1','language':'sql','clients':['authenticated']}],
          'views':[],'triggers':[],'event_triggers':[]}
        for k in ('runtime_rows','enabled_rows','build_rows','artifact_rows','grant_rows'):value[k]=None if self.stage<2 else (1 if k=='runtime_rows' else 0)
        return value

    def row(self):
        db=metadata()
        if self.stage:
            for i,name in enumerate(d.MIGRATIONS[:min(self.stage,2)]):db['base']['migrations'].append({'name':name,'version':'2026120801010'+str(i)})
        db['base']['storage_bucket_count']=int(self.stage==3)
        return {'sdk_read_metadata':db,'aliases_match':True,'media_absent':self.stage==0}

    def review(self):
        summary=self.b.reply('AUDIT_PRE')
        self.b.review({'kind':'D1_MANUAL_PRIVILEGED_PATH_REVIEW','audit_reply_sha256':d.digest(self.root/'AUDIT_PRE.reply.json'),
                       'inventory_sha256':summary['inventory_sha256'],'reviewed':summary['inventory'],
                       'finding':'NO_STORAGE_BYPASS_AFTER_SOURCE_REVIEW'})

    def step(self,slot):
        req=self.b.request(slot)
        if slot.startswith('PROJECT'):raw=d.s.PROJECT
        elif slot.startswith('NAMESPACE'):raw=[self.row()]
        elif slot.startswith('AUDIT'):raw=[{'d1_audit':self.audit()}]
        elif slot in ('APPLY_DENY','APPLY_RPC'):
            self.stage=1 if slot=='APPLY_DENY' else 2;raw={'success':True}
        else:
            if slot=='BUCKET_CREATE':self.stage=3
            raw=self.http[slot]
        result=self.b.accept(slot,raw)
        if slot=='AUDIT_PRE':self.review()
        return req,result

    def through(self,slot):
        for x in d.SLOTS[:d.SLOTS.index(slot)+1]:self.step(x)


class D1Tests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):cls.package=d.check_package()
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory();self.model=Model(self.package,self.temp.name);self.b=self.model.b
    def tearDown(self):self.temp.cleanup()

    def test_full20slot_controller_settles_and_never_reopens(self):
        self.model.through('PROJECT_POST');r=self.b.finalize()
        self.assertEqual(r['status'],'PASS_DISABLED_INFRA_EMPTY_BUCKET')
        self.assertEqual(len(list(self.b.root.glob('*.dispatched.json'))),20)
        with self.assertRaises(Exception):self.b.finalize()
        with self.assertRaises(Exception):self.b.request('BUCKET_CREATE')

    def test_exact_connector_arguments_and_source_bytes(self):
        req,_=self.model.step('PROJECT_PRE');self.assertEqual(req['arguments'],{'id':d.s.PROJECT['id']})
        self.model.through_remaining=['NAMESPACE_PRE','AUDIT_PRE','REST_CONFIG_PRE','STORAGE_CONFIG_PRE','BUCKET_PRE','NAMESPACE_READY','AUDIT_READY']
        for slot in self.model.through_remaining:self.model.step(slot)
        req=self.b.request('APPLY_DENY');self.assertEqual(req['arguments']['name'],d.MIGRATIONS[0])
        self.assertEqual(req['arguments']['query'].encode(),(d.ROOT/d.SQL_FILES[0]).read_bytes())

    def test_no_owner_start_denies_before_prompts_and_live_root(self):
        self.assertFalse(d.root_for(self.package).exists())
        with patch.object(d,'check_package',return_value=self.package),patch.object(d.getpass,'getpass',side_effect=AssertionError('must not prompt')):
            for args in (['--begin'],['--secret-worker'],['--http','BUCKET_CREATE'],['--request','APPLY_DENY']):self.assertEqual(d.main(args),2)
        self.assertFalse(d.root_for(self.package).exists())

    def test_audit_requires_manual_complete_inventory_review(self):
        self.model.step('PROJECT_PRE');self.model.step('NAMESPACE_PRE')
        self.b.request('AUDIT_PRE');self.b.accept('AUDIT_PRE',[{'d1_audit':self.model.audit()}])
        with self.assertRaises(Exception):self.b.request('REST_CONFIG_PRE')
        summary=self.b.reply('AUDIT_PRE')
        with self.assertRaises(Exception):self.b.review({'kind':'D1_MANUAL_PRIVILEGED_PATH_REVIEW','audit_reply_sha256':d.digest(self.b.root/'AUDIT_PRE.reply.json'),'inventory_sha256':summary['inventory_sha256'],'reviewed':[],'finding':'NO_STORAGE_BYPASS_AFTER_SOURCE_REVIEW'})

    def test_metadata_count_same_but_namespace_changed_rejected(self):
        self.model.step('PROJECT_PRE');self.b.request('NAMESPACE_PRE');row=self.model.row()
        row['sdk_read_metadata']['namespace']['phases'][0]['name']='CHANGED'
        with self.assertRaises(Exception):self.b.accept('NAMESPACE_PRE',[row])

    def test_inherited_owner_or_RLS_bypass_blocks_audit(self):
        for key in ('storage_rls','policy_owner_ok','client_role_graph_safe'):
            raw=self.model.audit();raw['d1'][key]=False
            with self.subTest(key=key),self.assertRaises(Exception):d.audit_summary(raw,self.model.blue)

    def test_unknown_api_override_or_wildcard_blocks(self):
        for value in ('pgrst.db_schemas=public,*','pgrst.db_schemas=public,noura_media_api','pgrst.db_pre_config=private.dynamic_loader'):
            raw=self.model.audit();raw['api_overrides']=[{'setting':value}]
            with self.subTest(value=value),self.assertRaises(Exception):d.audit_summary(raw,self.model.blue)

    def test_changed_old_function_inventory_stops_before_DDL(self):
        self.model.through('NAMESPACE_READY');self.b.request('AUDIT_READY');raw=self.model.audit();raw['functions'][0]['definition']='SELECT 2'
        with self.assertRaises(Exception):self.b.accept('AUDIT_READY',[{'d1_audit':raw}])
        with self.assertRaises(Exception):self.b.request('APPLY_DENY')

    def test_trigger_and_event_trigger_inventory_is_mandatory_and_stable(self):
        for key,row in [('triggers',{'schema':'storage','table':'objects','name':'unsafe','definition':'SELECT unsafe()'}),
                        ('event_triggers',{'name':'ddl_hook','function':'public.unsafe()'})]:
            with self.subTest(key=key):
                raw=self.model.audit();raw[key]=[row]
                result=d.audit_summary(raw,self.model.blue)
                self.assertNotEqual(result['inventory_sha256'],d.audit_summary(self.model.audit(),self.model.blue)['inventory_sha256'])
                self.assertTrue(any(x['kind'] in ('trigger','event_trigger') for x in result['inventory']))

    def test_live_transport_denies_before_any_socket_without_owner_start(self):
        transport=w.Wire({'management':'sbp_SYNTHETIC','storage':'sb_secret_SYNTHETIC'})
        with patch.object(d,'check_package',return_value=self.package),patch.object(w.http.client,'HTTPSConnection',side_effect=AssertionError('socket reached')) as connection:
            with self.assertRaises(w.Stop):transport.dispatch('REST_CONFIG_PRE')
            connection.assert_not_called()
        self.assertEqual(transport.used,set());transport.clear()

    def test_expired_config_proof_stops_before_mutation(self):
        self.model.through('AUDIT_READY')
        with patch.object(d,'now',return_value=d.now()+timedelta(minutes=6)),self.assertRaises(Exception):self.b.request('APPLY_DENY')

    def test_unknown_committed_SQL_containment_and_no_second_apply(self):
        self.model.through('AUDIT_READY');self.b.request('APPLY_DENY');self.model.stage=1
        with self.assertRaises(Exception):self.b.accept('APPLY_DENY',{'success':False,'secret':'NEVER_LOG'})
        with self.assertRaises(Exception):self.b.request('APPLY_RPC')
        # Readonly postflight remains available for prefix1 without rollback.
        self.model.step('AUDIT_POST');self.model.step('NAMESPACE_POST');self.model.step('PROJECT_POST')
        self.assertNotIn('NEVER_LOG',''.join(p.read_text() for p in self.b.root.iterdir()))

    def test_unknown_bucket_commit_no_retry_and_postflight_not_PASS(self):
        self.model.through('AUDIT_RPC');self.b.request('BUCKET_CREATE');self.model.stage=3
        with self.assertRaises(Exception):self.b.accept('BUCKET_CREATE',{'status':500})
        self.model.step('AUDIT_POST');self.model.step('NAMESPACE_POST')
        with self.assertRaises(Exception):self.b.finalize()

    def test_backend_enable_build_or_object_rows_cannot_pass(self):
        self.model.stage=3
        for key in ('enabled_rows','build_rows','artifact_rows','grant_rows'):
            raw=self.model.audit();raw[key]=1
            with self.subTest(key=key),self.assertRaises(Exception):d.audit_summary(raw,self.model.blue)
        raw=self.model.audit();raw['object_counts']={'progress-private':1}
        with self.assertRaises(Exception):d.audit_summary(raw,self.model.blue)

    def test_SUSPENDED_or_public_bucket_not_accepted_as_disabled(self):
        self.model.stage=3
        for key,value in [('public',True),('versioning_status','SUSPENDED'),('lifecycle_configuration',{})]:
            raw=self.model.audit();raw['buckets'][0][key]=value
            with self.subTest(key=key),self.assertRaises(Exception):d.audit_summary(raw,self.model.blue)

    def test_other_migration_cannot_be_hidden_in_normalization(self):
        self.model.through('AUDIT_POST');self.b.request('NAMESPACE_POST');row=self.model.row()
        row['sdk_read_metadata']['base']['migrations'].append({'name':'unapproved','version':'99999999999999'})
        with self.assertRaises(Exception):self.b.accept('NAMESPACE_POST',[row])

    def test_receipt_claim_or_request_tamper_rejected(self):
        self.model.step('PROJECT_PRE');path=self.b.root/'PROJECT_PRE.reserved.json';v=d.read(path);v['arguments']['id']='other';path.write_bytes(d.canonical(v))
        with self.assertRaises(Exception):self.b.reply('PROJECT_PRE')

    def test_private_input_nonTTY_rejected_without_reader(self):
        with self.assertRaises(Exception):d.private_keys(lambda _:self.fail('prompted'),False)

    def test_private_input_accepts_only_existing_PAT_and_server_key(self):
        fields=iter(['sbp_SYNTHETIC','sb_secret_SYNTHETIC']);self.assertEqual(d.private_keys(lambda _:next(fields),True),{'management':'sbp_SYNTHETIC','storage':'sb_secret_SYNTHETIC'})
        fields=iter(['sb_publishable_wrong','sb_secret_SYNTHETIC'])
        with self.assertRaises(Exception):d.private_keys(lambda _:next(fields),True)

    def test_config_secret_is_not_returned_and_version_capability_required(self):
        result=self.model.http['REST_CONFIG_PRE'];self.assertNotIn('DO_NOT_PERSIST_JWT_SECRET',str(result))
        for cap in (None,False):
            with self.assertRaises(Exception):w.sanitize('STORAGE_CONFIG_PRE',200,{'fileSizeLimit':10485760,'capabilities':{'object_versioning':cap},'migrationVersion':'x'})

    def test_real_GET_shape_can_omit_type_but_not_version_status(self):
        body={k:v for k,v in w.BUCKET.items() if k!='type'}
        self.assertEqual(w.sanitize('BUCKET_POST',200,body)['bucket'],body)
        del body['versioning_status']
        with self.assertRaises(Exception):w.sanitize('BUCKET_POST',200,body)

    def test_remote_or_credentials_in_synthetic_origin_rejected(self):
        for origin in ('https://'+w.STORAGE,'http://localhost:1234','http://x:y@127.0.0.1:1234'):
            with self.assertRaises(Exception):w.Wire({'management':'sbp_SYNTHETIC','storage':'sb_secret_SYNTHETIC'},test_origin=origin)

    def test_actual_loopback_HTTP_headers_paths_json_and_no_secret_output(self):
        seen=[];test=self
        class Handler(BaseHTTPRequestHandler):
            def log_message(self,*_):pass
            def do_GET(self):self.serve()
            def do_POST(self):self.serve()
            def serve(self):
                seen.append((self.command,self.path))
                upstream=self.headers['X-Synthetic-Upstream']
                if upstream==w.MGMT:
                    test.assertEqual(self.headers['Authorization'],'Bearer sbp_SYNTHETIC');test.assertIsNone(self.headers.get('apikey'))
                    raw={'db_schema':'public','db_extra_search_path':'extensions','jwt_secret':'HIDDEN'} if self.path.endswith('/postgrest') else {'fileSizeLimit':10485760,'capabilities':{'object_versioning':True},'migrationVersion':'x'}
                else:
                    test.assertEqual(self.headers['apikey'],'sb_secret_SYNTHETIC');test.assertIsNone(self.headers.get('Authorization'))
                    if self.command=='POST':
                        body=json.loads(self.rfile.read(int(self.headers['Content-Length'])));test.assertEqual(body,w.BUCKET);raw={'name':'progress-private'}
                    else:raw={k:v for k,v in w.BUCKET.items() if k!='type'}
                encoded=d.canonical(raw);self.send_response(200);self.send_header('Content-Type','application/json');self.send_header('Content-Length',str(len(encoded)));self.end_headers();self.wfile.write(encoded)
        server=ThreadingHTTPServer(('127.0.0.1',0),Handler);thread=threading.Thread(target=server.serve_forever,daemon=True);thread.start()
        try:
            transport=w.Wire({'management':'sbp_SYNTHETIC','storage':'sb_secret_SYNTHETIC'},test_origin='http://127.0.0.1:'+str(server.server_port))
            for slot in ('REST_CONFIG_PRE','STORAGE_CONFIG_PRE','BUCKET_CREATE','BUCKET_POST'):
                value=transport.dispatch(slot);d.validate_http(slot,value);self.assertNotIn('HIDDEN',str(value))
            with self.assertRaises(Exception):transport.dispatch('BUCKET_CREATE')
            self.assertEqual(len(seen),4);transport.clear()
        finally:server.shutdown();server.server_close();thread.join(5)

    def test_HTTP_redirect_rejected_no_second_request_or_retry(self):
        calls=[]
        class Handler(BaseHTTPRequestHandler):
            def log_message(self,*_):pass
            def do_GET(self):
                calls.append(self.path);self.send_response(302);self.send_header('Location','https://example.invalid/secret');self.end_headers()
        server=ThreadingHTTPServer(('127.0.0.1',0),Handler);thread=threading.Thread(target=server.serve_forever,daemon=True);thread.start()
        try:
            transport=w.Wire({'management':'sbp_SYNTHETIC','storage':'sb_secret_SYNTHETIC'},test_origin='http://127.0.0.1:'+str(server.server_port))
            with self.assertRaises(w.Stop):transport.dispatch('REST_CONFIG_PRE')
            with self.assertRaises(w.Stop):transport.dispatch('REST_CONFIG_PRE')
            self.assertEqual(len(calls),1);transport.clear()
        finally:server.shutdown();server.server_close();thread.join(5)


if __name__=='__main__':unittest.main()
