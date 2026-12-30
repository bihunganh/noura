"""Synthetic D1v3 protocol + actual loopback transport; no hosted requests."""
from copy import deepcopy
from datetime import timedelta
from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer
from pathlib import Path
import tempfile
import threading
import unittest
from unittest.mock import patch, MagicMock

import d1_deployment_v04 as d
import d1_https_v04 as w


def capability():
    from test_d1_policy_guard_offline_v04 import synthetic
    return synthetic()



def http_result(slot,expected=None):
    if slot.startswith('REST_CONFIG'):
        raw={'db_schema':'public,noura_progress_api','db_extra_search_path':'public,extensions','jwt_secret':'DO_NOT_PERSIST_JWT_SECRET'}
    elif slot.startswith('STORAGE_CONFIG'):
        raw={'fileSizeLimit':10485760,'capabilities':{'object_versioning':True},'migrationVersion':'synthetic-current'}
    elif slot=='BUCKET_CREATE':raw={'name':'progress-private'}
    else:raw={k:v for k,v in w.BUCKET.items() if k!='type'}
    case=d.diagnostic.FakeCase(status=404 if slot=='BUCKET_PRE' else 200,body=d.canonical(raw))
    result=d.diagnostic.simulate(slot,case)
    if expected is not None:assert result['summary']==expected
    return result

class Model:
    def __init__(self,p,root):
        d.baseline.reader()  # resolve immutable original pure oracles before fixtures
        from test_sdk_read_runner import synthetic_metadata
        self.metadata=lambda:synthetic_metadata('post')['database']
        self.p=deepcopy(p);self.root=Path(root);self.stage=0;self.blue=d.read(d.BLUEPRINT)
        self.p['planned_run_id']='10000000-0000-4000-8000-000000000030'
        self.p['SR2_namespace_stable_sha256']=d.s.sha(d.baseline.reader().stable({'database':self.metadata()}).encode())
        self.b=d.Broker(root,self.p,b'SYNTHETIC_D1V03_LOCAL_SEAL_ONLY___',_test_source='SIMULATED');self.cap_edit=lambda x:x;self.audit_edit=lambda x:x
        d.write(self.root/'claim.json',{'run_id':self.p['planned_run_id'],'synthetic':True})
        self.http={
          'REST_CONFIG_PRE':w.sanitize('REST_CONFIG_PRE',200,{'db_schema':'public,noura_progress_api','db_extra_search_path':'public,extensions','jwt_secret':'DO_NOT_PERSIST_JWT_SECRET'}),
          'STORAGE_CONFIG_PRE':w.sanitize('STORAGE_CONFIG_PRE',200,{'fileSizeLimit':10485760,'capabilities':{'object_versioning':True},'migrationVersion':'synthetic-current'}),
          'BUCKET_PRE':{'status':404,'bucket':None},'BUCKET_CREATE':{'status':200,'name':'progress-private'},
          'BUCKET_VERIFY':{'status':200,'bucket':{k:v for k,v in w.BUCKET.items() if k!='type'}},
        }
        self.http['REST_CONFIG_POST']=self.http['REST_CONFIG_PRE'];self.http['STORAGE_CONFIG_POST']=self.http['STORAGE_CONFIG_PRE'];self.http['BUCKET_POST']=self.http['BUCKET_VERIFY']

    def audit(self):
        media=self.blue['media_catalog'] if self.stage>=2 else {'schemas':[],'relations':[],'functions':[]}
        value={'observed_at':d.now().isoformat(),'current_user':'postgres',
          'd1':{'deny':self.blue['deny_catalog'] if self.stage>=1 else [],'media':deepcopy(media),
                'storage_rls':True,'policy_owner_ok':False,'client_role_graph_safe':True},
          'api_relations':[],'buckets':[{**w.BUCKET,'lifecycle_configuration':None}] if self.stage==3 else [],
          'object_counts':{},'bucket_columns':['id','name','public','type','file_size_limit','allowed_mime_types','versioning_status','lifecycle_configuration'],
          'role_graph':[],'roles':[],'policies':[],'default_acl':[],'api_overrides':[],
          'functions':[{'schema':'public','signature':'public.synthetic_safe()','definition':'SELECT 1','language':'sql','clients':['authenticated']}],
          'views':[],'triggers':[],'event_triggers':[]}
        for k in ('runtime_rows','enabled_rows','build_rows','artifact_rows','grant_rows'):value[k]=None if self.stage<2 else (1 if k=='runtime_rows' else 0)
        return self.audit_edit(value)

    def row(self):
        db=self.metadata()
        for i,name in enumerate(d.MIGRATIONS[:min(self.stage,2)]):db['base']['migrations'].append({'name':name,'version':'2026120801234'+str(i)})
        db['base']['storage_bucket_count']=int(self.stage==3)
        return {'sdk_read_metadata':db,'aliases_match':True,'media_absent':self.stage==0}

    def review(self):
        a=self.b.reply('AUDIT_PRE')
        self.b.review({'kind':'D1_MANUAL_PRIVILEGED_PATH_REVIEW','audit_reply_sha256':d.digest(self.root/'AUDIT_PRE.reply.json'),
          'inventory_sha256':a['inventory_sha256'],'reviewed':a['inventory'],'finding':'NO_STORAGE_BYPASS_AFTER_SOURCE_REVIEW'})

    def step(self,slot,raw=None):
        with patch.object(d,'permit',return_value={'synthetic':True}):req=self.b.request(slot)
        if raw is None:
            if slot.startswith('PROJECT'):raw=d.s.PROJECT
            elif slot.startswith('NAMESPACE'):raw=[self.row()]
            elif slot.startswith('AUDIT'):raw=[{'d1_preflight_observation':{'d1_audit':self.audit(),'d1_owner_capability':self.cap_edit(capability())}}]
            elif slot.startswith('APPLY'):self.stage=1 if slot=='APPLY_DENY' else 2;raw={'success':True}
            else:
                if slot=='BUCKET_CREATE':self.stage=3
                raw=self.http[slot]
        summary=self.b.accept_http_outcome(slot,self.b.make_http_outcome(slot,http_result(slot,raw))) if slot in w.ROUTES else self.b.accept(slot,raw)
        if slot=='AUDIT_PRE' and summary.get('ready_for_planned_phase'):self.review()
        return req,summary

    def through(self,slot):
        for item in d.SLOTS[:d.SLOTS.index(slot)+1]:self.step(item)

    def post_no_keys(self):
        for slot in ('AUDIT_POST','NAMESPACE_POST','PROJECT_POST'):self.step(slot)
        return self.b.finalize()


class Tests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):cls.package=d.check_package();d.baseline.reader()
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory();self.m=Model(self.package,self.tmp.name);self.b=self.m.b
    def tearDown(self):self.tmp.cleanup()

    def test_replan_preserves701_sources_and_records_only_three_authorized_revisions(self):
        b=d.baseline.check()
        self.assertEqual(len(b['historical_sources_sha256']),701)
        self.assertEqual(len(b['current_sources_sha256']),706)
        self.assertEqual(set(b['approved_active_doc_changes']),d.baseline.APPROVED)
        for rel,h in b['historical_sources_sha256'].items():self.assertEqual(b['current_sources_sha256'][rel],h)
        self.assertFalse(self.package['owner_start_approved'])

    def test_new_baseline_rejects_unapproved_source_drift(self):
        b=deepcopy(d.read(d.baseline.BASELINE));rel=next(iter(b['historical_sources_sha256']))
        b['current_sources_sha256'][rel]='0'*64;path=Path(self.tmp.name)/'bad-baseline.json';d.write(path,b)
        with patch.object(d.baseline,'BASELINE',path):
            with self.assertRaises(Exception):d.baseline.check()

    def test_new_baseline_requires_original_history_snapshot(self):
        b=deepcopy(d.read(d.baseline.BASELINE));rel=next(iter(d.baseline.APPROVED))
        b['approved_active_doc_changes'][rel]['historical_snapshot']=str(d.baseline.BASELINE)
        path=Path(self.tmp.name)/'bad-snapshot.json';d.write(path,b)
        with patch.object(d.baseline,'BASELINE',path):
            with self.assertRaises(Exception):d.baseline.check()

    def test_full20flow_v04_false_native_owner_and_disabled_backend(self):
        self.m.through('PROJECT_POST');r=self.b.finalize()
        self.assertEqual(r['status'],'D1_DISABLED_INFRASTRUCTURE_VERIFIED');self.assertEqual(r['requests'],20)
        self.assertFalse(r['Flutter_write_gate']);self.assertFalse(r['policy_version_known'])
        a=self.b.reply('AUDIT_READY');self.assertFalse(a['preconditions']['policy_owner_ok']);self.assertTrue(a['classification']['declaration_candidate'])
        self.assertFalse(a['guard_component']['mutation_permitted'])

    def test_combined_query_and_SQL_bytes_exact_without_extra_capability_request(self):
        self.m.step('PROJECT_PRE');self.m.step('NAMESPACE_PRE');req,_=self.m.step('AUDIT_PRE')
        self.assertEqual(req['arguments']['query'].encode(),d.AUDIT_SQL.read_bytes())
        self.assertEqual(len(d.SLOTS),20);self.assertEqual(sum(x.startswith('AUDIT') for x in d.SLOTS),5)
        for x in d.SLOTS[3:8]:self.m.step(x)
        with patch.object(d,'permit',return_value={}):req=self.b.request('APPLY_DENY')
        self.assertEqual(req['arguments']['name'],d.MIGRATIONS[0]);self.assertEqual(req['arguments']['query'].encode(),(d.ROOT/d.SQL_FILES[0]).read_bytes())

    def test_unverified_declaration_records_pre_and_post_without_success_receipt(self):
        self.m.cap_edit=lambda r:{**r,'settings':[],'policy_grants':None,'supautils_version':None}
        self.m.through('AUDIT_PRE');self.assertTrue(self.b.stopped())
        self.assertEqual(self.b.reply('AUDIT_PRE')['classification']['status'],'UNVERIFIED_POLICY_DECLARATION')
        with self.assertRaises(Exception):self.b.request('REST_CONFIG_PRE')
        r=self.m.post_no_keys();self.assertEqual(r['requests'],6);self.assertFalse(r['deployment_pass'])
        self.assertTrue(self.b.reply('NAMESPACE_POST')['interpreted'])

    def test_RLS_or_client_graph_failure_is_observable_not_permission(self):
        self.m.audit_edit=lambda r:{**r,'d1':{**r['d1'],'storage_rls':False}}
        self.m.through('AUDIT_PRE');a=self.b.reply('AUDIT_PRE')
        self.assertFalse(a['preconditions']['storage_rls']);self.assertTrue(a['interpreted'])
        self.assertFalse(self.m.post_no_keys()['deployment_pass'])

    def test_uninterpretable_audit_keeps_post_namespace_unknown_instead_of_fabricating(self):
        def bad(raw):raw['d1']['deny']=[{'name':'unapproved'}];return raw
        self.m.audit_edit=bad;self.m.through('AUDIT_PRE');r=self.m.post_no_keys()
        self.assertFalse(r['deployment_pass']);self.assertFalse(self.b.reply('NAMESPACE_POST')['interpreted'])

    def test_unknown_SQL_commit_prefix_observed_without_retry_or_second_mutation(self):
        self.m.through('AUDIT_READY')
        with patch.object(d,'permit',return_value={}):self.b.request('APPLY_DENY')
        self.m.stage=1
        with self.assertRaises(Exception):self.b.accept('APPLY_DENY',{'success':False,'error':'NEVER_PERSIST'})
        with self.assertRaises(Exception):self.b.request('APPLY_RPC')
        r=self.m.post_no_keys();self.assertFalse(r['deployment_pass']);self.assertEqual(r['mutations_dispatched'],1)
        self.assertEqual(self.b.reply('AUDIT_POST')['stage'],1);self.assertEqual(self.b.reply('NAMESPACE_POST')['rows'],34)

    def test_unknown_bucket_commit_still_records_exact_prefix3_but_never_PASS(self):
        self.m.through('AUDIT_RPC')
        with patch.object(d,'permit',return_value={}):self.b.request('BUCKET_CREATE')
        self.m.stage=3;self.b.reject('BUCKET_CREATE')
        r=self.m.post_no_keys();self.assertFalse(r['deployment_pass']);self.assertEqual(self.b.reply('AUDIT_POST')['stage'],3)

    def test_stale_capability_blocks_before_mutation_but_postflight_is_recorded(self):
        self.m.cap_edit=lambda r:{**r,'observed_at':(d.now()-timedelta(minutes=6)).isoformat()}
        self.m.through('AUDIT_PRE');self.assertTrue(self.b.stopped());self.assertFalse(self.m.post_no_keys()['deployment_pass'])

    def test_GUC_drift_at_ready_stops_and_preserves_native_flag(self):
        self.m.through('NAMESPACE_READY')
        def changed(raw):raw['settings'][0]['setting']='changed_library';return raw
        self.m.cap_edit=changed;self.m.step('AUDIT_READY')
        self.assertFalse(self.b.reply('AUDIT_READY')['baseline_invariants_match'])
        with self.assertRaises(Exception):self.b.request('APPLY_DENY')

    def test_old_source_function_drift_not_ignored(self):
        self.m.through('NAMESPACE_READY')
        def changed(raw):raw['functions'][0]['definition']='SELECT 99';return raw
        self.m.audit_edit=changed;self.m.step('AUDIT_READY');self.assertTrue(self.b.stopped())

    def test_manual_review_cannot_omit_inventory(self):
        self.m.step('PROJECT_PRE');self.m.step('NAMESPACE_PRE')
        self.b.request('AUDIT_PRE');self.b.accept('AUDIT_PRE',[{'d1_preflight_observation':{'d1_audit':self.m.audit(),'d1_owner_capability':capability()}}])
        a=self.b.reply('AUDIT_PRE')
        with self.assertRaises(Exception):self.b.review({'kind':'D1_MANUAL_PRIVILEGED_PATH_REVIEW','audit_reply_sha256':d.digest(self.b.root/'AUDIT_PRE.reply.json'),'inventory_sha256':a['inventory_sha256'],'reviewed':[],'finding':'NO_STORAGE_BYPASS_AFTER_SOURCE_REVIEW'})
        with self.assertRaises(Exception):self.b.request('REST_CONFIG_PRE')

    def test_actual_owner_start_required_even_with_every_synthetic_preflight_passed(self):
        self.m.through('AUDIT_READY')
        with self.assertRaises(Exception):self.b.request('APPLY_DENY')
        self.assertFalse((self.b.root/'APPLY_DENY.dispatched.json').exists())

    def test_default_CLI_and_worker_deny_before_prompt_or_production_root(self):
        self.assertFalse(d.root_for(self.package).exists());self.assertFalse(d.permit_path(self.package).exists())
        with patch.object(d.getpass,'getpass',side_effect=AssertionError('must not prompt')):
            for args in (['--begin'],['--secret-worker'],['--request','APPLY_DENY'],['--http','BUCKET_CREATE']):self.assertEqual(d.main(args),2)
        self.assertFalse(d.root_for(self.package).exists())

    def test_historical_assessment_cannot_substitute_fresh_raw_capability(self):
        self.m.cap_edit=lambda r:d.policy.read(d.policy.RESULT)
        self.m.through('AUDIT_PRE');self.assertTrue(self.b.stopped())

    def test_early_POST_fences_all_new_normal_requests(self):
        self.m.through('AUDIT_PRE');self.m.step('PROJECT_POST')
        with self.assertRaises(Exception):self.b.request('REST_CONFIG_PRE')
        self.assertFalse(self.b.finalize()['deployment_pass'])

    def test_request_query_tamper_even_updated_dispatch_hash_is_rejected(self):
        self.m.through('NAMESPACE_PRE');req=self.b.request('AUDIT_PRE');req['arguments']['query']='SELECT MUTATING_FUNCTION()'
        (self.b.root/'AUDIT_PRE.reserved.json').write_bytes(d.canonical(req));(self.b.root/'AUDIT_PRE.dispatched.json').write_bytes(d.canonical({'slot':'AUDIT_PRE','request_sha256':d.fp(req)}))
        with self.assertRaises(Exception):self.b.accept('AUDIT_PRE',[])

    def test_settled_run_and_callbacks_cannot_be_rewritten(self):
        self.m.through('PROJECT_POST');self.b.finalize();before={x.name:d.digest(x) for x in self.b.root.iterdir()}
        with self.assertRaises(Exception):self.b.finalize()
        with self.assertRaises(Exception):self.b.reject('APPLY_DENY')
        with self.assertRaises(Exception):self.b.accept('PROJECT_POST',d.s.PROJECT)
        self.assertEqual(before,{x.name:d.digest(x) for x in self.b.root.iterdir()})

    def test_new_migration_delta_only_no_other_namespace_change_hidden(self):
        self.m.through('AUDIT_POST');row=self.m.row();row['sdk_read_metadata']['base']['migrations'].append({'name':'unapproved','version':'99999'})
        self.b.request('NAMESPACE_POST')
        with self.assertRaises(Exception):self.b.accept('NAMESPACE_POST',[row])

    def test_non_disabled_bucket_and_backend_enabled_never_interpreted_as_success(self):
        self.m.stage=3
        for key,value in [('enabled_rows',1),('grant_rows',1)]:
            raw=self.m.audit();raw[key]=value
            r=d.audit_observation({'d1_audit':raw,'d1_owner_capability':capability()});self.assertFalse(r['interpreted'])
        raw=self.m.audit();raw['buckets'][0]['versioning_status']='SUSPENDED'
        self.assertFalse(d.audit_observation({'d1_audit':raw,'d1_owner_capability':capability()})['interpreted'])

    def test_HTTP_summary_hash_basis_is_not_misreported_as_provider_body_hash(self):
        self.m.through('REST_CONFIG_PRE');body=d.read(self.b.root/'REST_CONFIG_PRE.reply.json')['body']
        self.assertEqual(body['reply_hash_basis'],'SANITIZED_HTTP_SUMMARY_CANONICAL')
        self.assertNotIn('DO_NOT_PERSIST_JWT_SECRET',str(body))

    def test_live_transport_missing_start_denies_before_TLS_socket(self):
        transport=w.Wire({'management':'sbp_SYNTHETIC','storage':'sb_secret_SYNTHETIC'})
        with patch.object(w.http.client,'HTTPSConnection',side_effect=AssertionError('socket reached')) as connection:
            with self.assertRaises(w.Stop):transport.dispatch('REST_CONFIG_PRE')
            connection.assert_not_called()

    def test_transport_restart_cannot_repeat_persisted_send_intent(self):
        self.m.through('AUDIT_PRE');self.b.request('REST_CONFIG_PRE')
        connection=MagicMock();response=connection.getresponse.return_value
        response.status=200;response.getheader.return_value='application/json'
        response.read.return_value=d.canonical({'db_schema':'public','db_extra_search_path':'extensions'})
        keys={'management':'sbp_SYNTHETIC','storage':'sb_secret_SYNTHETIC'}
        with patch.object(d,'check_package',return_value=self.m.p),patch.object(d,'permit',return_value={}),patch.object(d.Broker,'open',return_value=self.b),patch.object(w.http.client,'HTTPSConnection',return_value=connection) as factory:
            w.Wire(keys).dispatch('REST_CONFIG_PRE')
            self.assertTrue((self.b.root/'REST_CONFIG_PRE.https-sent.json').exists())
            with self.assertRaises(w.Stop):w.Wire(keys).dispatch('REST_CONFIG_PRE')
            self.assertEqual(factory.call_count,1);self.assertEqual(connection.request.call_count,1)

    def test_changed_namespace_stops_and_cannot_dispatch_mutation(self):
        self.m.through('BUCKET_PRE');self.b.request('NAMESPACE_READY');row=self.m.row()
        row['sdk_read_metadata']['base']['storage_bucket_count']=1
        with self.assertRaises(Exception):self.b.accept('NAMESPACE_READY',[row])
        with self.assertRaises(Exception):self.b.request('APPLY_DENY')
        self.assertFalse((self.b.root/'APPLY_DENY.dispatched.json').exists())

    def test_owner_capability_inconsistency_is_recorded_as_blocked(self):
        def changed(raw):
            # Native audit uses bool_and over both targets; both must differ
            # to contradict its false aggregate. A mixed pair still means false.
            for target in raw['targets']:target['owner_usage']=True
            return raw
        self.m.cap_edit=changed;self.m.through('AUDIT_PRE')
        a=self.b.reply('AUDIT_PRE');self.assertFalse(a['ready_for_planned_phase'])
        self.assertIn('OWNERSHIP_OBSERVATION_MISMATCH',a['guard_component']['blockers'])

    def test_sealed_reply_replay_cannot_move_between_slots(self):
        self.m.through('NAMESPACE_PRE');source=self.b.root/'PROJECT_PRE.reply.json'
        (self.b.root/'AUDIT_PRE.reply.json').write_bytes(source.read_bytes())
        with self.assertRaises(Exception):self.b.reply('AUDIT_PRE')

    def test_loopback_fixed_transport_HEADERS_BODY_no_retry_no_secret_output(self):
        seen=[];test=self
        class Handler(BaseHTTPRequestHandler):
            def log_message(self,*_):pass
            def do_GET(self):self.serve()
            def do_POST(self):self.serve()
            def serve(self):
                seen.append((self.command,self.path));host=self.headers['X-Synthetic-Upstream']
                if host==w.MGMT:
                    test.assertEqual(self.headers['Authorization'],'Bearer sbp_SYNTHETIC')
                    raw={'db_schema':'public','db_extra_search_path':'extensions','jwt_secret':'NEVER_RETURN_RAW'}
                else:
                    test.assertEqual(self.headers['apikey'],'sb_secret_SYNTHETIC');test.assertIsNone(self.headers.get('Authorization'))
                    if self.command=='POST':
                        test.assertEqual(d.s.decode(self.rfile.read(int(self.headers['Content-Length']))),w.BUCKET);raw={'name':'progress-private'}
                    else:raw={k:v for k,v in w.BUCKET.items() if k!='type'}
                encoded=d.canonical(raw);self.send_response(200);self.send_header('Content-Type','application/json');self.end_headers();self.wfile.write(encoded)
        server=ThreadingHTTPServer(('127.0.0.1',0),Handler);thread=threading.Thread(target=server.serve_forever,daemon=True);thread.start()
        try:
            transport=w.Wire({'management':'sbp_SYNTHETIC','storage':'sb_secret_SYNTHETIC'},test_origin='http://127.0.0.1:'+str(server.server_port))
            for slot in ('REST_CONFIG_PRE','BUCKET_CREATE','BUCKET_POST'):self.assertNotIn('NEVER_RETURN_RAW',str(transport.dispatch(slot)))
            with self.assertRaises(Exception):transport.dispatch('BUCKET_CREATE')
            self.assertEqual(len(seen),3);transport.clear()
        finally:server.shutdown();server.server_close();thread.join(5)


if __name__=='__main__':unittest.main()
