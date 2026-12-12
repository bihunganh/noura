from copy import deepcopy
from datetime import timedelta
import getpass
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import Mock,patch
import warnings

import d1_private_input_v04_retry1 as bridge
import d1_launcher_v07_retry1 as launcher
import d1_readonly_test_fixtures_v01 as vectors

d=bridge.d
REAL_CHECK=d.check_package
KEYS={'management':'sbp_FAKE_4c546f','storage':'sb_secret_FAKE_4c546f'}


class Fixture:
    def __init__(self,p):
        self.tmp=tempfile.TemporaryDirectory(prefix='noura-d1v07-SYNTHETIC-');self.root=Path(self.tmp.name).resolve()
        self.p=deepcopy(p);self.p.update(planned_run_id='10000000-0000-4000-8000-000000000071',
            planned_input_id='10000000-0000-4000-8000-000000000072')
        self.input=self.root/'input';self.deploy=self.root/'deployment';self.auth=self.root/'owner.json';self.exec=self.root/'execution.json'
        self.patches=[patch.object(bridge,'input_root',return_value=self.input),patch.object(bridge,'grant_path',return_value=self.auth),
            patch.object(d,'root_for',return_value=self.deploy),patch.object(d,'permit_path',return_value=self.exec),
            patch.object(d,'check_package',side_effect=lambda:(REAL_CHECK(),deepcopy(self.p))[1])]
        for item in self.patches:item.start()
        now=d.now();self.grant={'kind':'NOURA_D1V07R1_EXPLICIT_TWO_PHASE_OWNER_START',
            'input_id':self.p['planned_input_id'],'run_id':self.p['planned_run_id'],'package_sha256':d.digest(d.PACKAGE),
            'target':d.s.PROJECT,'scope':'HIDDEN_INPUT_THEN_DISABLED_INFRASTRUCTURE_ONLY',
            'collection_approved':True,'execution_approved':True,'timing_policy_approved':True,'timing_policy':self.p['timing_policy'],
            'm2_idle':True,'owner_statement':'SYNTHETIC_OFFLINE_TEST_ONLY','issued_at':now.isoformat(),
            'expires_at':(now+timedelta(minutes=60)).isoformat(),'operations_manifest_sha256':d.digest(d.MANIFEST),
            'credential_scope_approved':True,'credential_policy':self.p['credential_policy'],
            'guarded_runtime_permission_attempt_approved':True}
        d.write(self.auth,self.grant);self.session=None;self.context=None;self.stage=0;self.rpc_patch=None

    def prepare(self):
        bridge.prepare(self.p);self.context=bridge.Context(self.p)
        d.write(self.input/'console-launch-intent.json',bridge.signed(launcher.intent_body(self.context),self.context.controller_seal))
        launcher.claim_spawn(self.p)
        d.write(self.input/'console-launched.json',bridge.signed({'kind':'D1V07R1_CONSOLE_LAUNCHED',
            'input_claim_sha256':self.context.claim_sha,'launch_intent_sha256':d.digest(self.input/'console-launch-intent.json'),
            'spawn_intent_sha256':d.digest(self.input/'console-spawn-intent.json'),'console_pid':os.getpid(),
            'started_at':d.now().isoformat(),'start_ticks':launcher.process_start_ticks(os.getpid()),
            'executable':self.p['console_host_executable'],'wrapper_sha256':d.digest(launcher.WRAPPER),
            'raw_output_captured':False,'automatic_retry':False},self.context.controller_seal))
        self.session=bridge.Session(self.context);return self.context

    def collect(self):
        reader=Mock(side_effect=list(KEYS.values()));self.session.collect(reader,True);return reader

    def rpc(self,context,command,payload):
        body={'kind':'D1V07R1_INPUT_CONTROL','binding':bridge.asdict(bridge.binding(self.p)),
            'input_claim_sha256':context.claim_sha,'pid':os.getpid(),'nonce':d.s.secrets.token_hex(16),'command':command,'payload':payload}
        result=bridge.verify(self.session.handle(bridge.signed(body,context.input_seal),os.getpid()),context.input_seal)
        d.need(result['request_sha256']==d.fp(body));return result['result']

    def begin(self):
        self.prepare();self.collect();self.rpc_patch=patch.object(bridge,'rpc',side_effect=self.rpc);self.rpc_patch.start()
        return bridge.begin(self.p)

    def raw(self,slot):
        if slot.startswith('PROJECT'):return d.s.PROJECT
        if slot.startswith('AUDIT'):return [{'d1_readonly_audit':vectors.audit(self.stage)[0]}]
        if slot.startswith('NAMESPACE'):return [{'d1_readonly_namespace':vectors.namespace(self.stage)}]
        return {'success':True}

    def step(self,slot):
        b=d.Broker.open(self.p,postflight=slot in d.POST);b.request(slot);result=b.accept(slot,self.raw(slot))
        if slot=='APPLY_DENY':self.stage=1
        if slot=='APPLY_RPC':self.stage=2
        return result

    def http(self,slot,status=None):
        if slot.startswith('REST_CONFIG'):
            raw={'db_schema':'public,noura_progress_api','db_extra_search_path':'public,extensions','jwt_secret':'SYNTHETIC_CONFIG_NEVER_PERSIST'}
        elif slot.startswith('STORAGE_CONFIG'):raw={'fileSizeLimit':10485760,'capabilities':{'object_versioning':True},'migrationVersion':'synthetic-current'}
        elif slot=='BUCKET_CREATE':raw={'name':'progress-private'}
        else:raw={k:v for k,v in d.wire.BUCKET.items() if k!='type'}
        from d1_https_diagnostic_offline_v01 import _FakeConnection
        case=d.diagnostic.FakeCase(status=(404 if slot=='BUCKET_PRE' else 200) if status is None else status,body=d.canonical(raw))
        with patch.object(d.wire.http.client,'HTTPSConnection',side_effect=lambda *a,**k:_FakeConnection(case)):
            result=bridge.http_slot(self.p,slot)
        if slot=='BUCKET_CREATE':self.stage=3
        return result

    def review(self):
        b=d.Broker.open(self.p);a=b.reply('AUDIT_PRE')
        b.review({'kind':'D1_MANUAL_PRIVILEGED_PATH_REVIEW','audit_reply_sha256':d.digest(self.deploy/'AUDIT_PRE.reply.json'),
            'inventory_sha256':a['inventory_sha256'],'reviewed':a['inventory'],'finding':'NO_STORAGE_BYPASS_AFTER_SOURCE_REVIEW'})

    def prefix(self):
        for slot in ('PROJECT_PRE','NAMESPACE_PRE','AUDIT_PRE'):self.step(slot)
        self.review()
        for slot in ('REST_CONFIG_PRE','STORAGE_CONFIG_PRE','BUCKET_PRE'):self.http(slot)
        for slot in ('NAMESPACE_READY','AUDIT_READY'):self.step(slot)

    def close(self):
        if self.session is not None:self.session.clear()
        if self.rpc_patch is not None:self.rpc_patch.stop()
        for item in reversed(self.patches):item.stop()
        assert self.root.parent==Path(tempfile.gettempdir()).resolve() and self.root.name.startswith('noura-d1v07-SYNTHETIC-')
        self.tmp.cleanup()


class Tests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):cls.p=REAL_CHECK()
    def setUp(self):self.f=Fixture(self.p)
    def tearDown(self):self.f.close()

    def test_package_manifest_20_exact_arguments_and_no_current_approval(self):
        p=REAL_CHECK();manifest=d.read(d.MANIFEST)
        self.assertFalse(p['owner_start_approved']);self.assertFalse(manifest['owner_start_approved'])
        b=d.Broker(self.f.root/'args',self.f.p,b'SYNTHETIC_D1V03_LOCAL_SEAL_ONLY___',_test_source='SIMULATED')
        for row,slot in zip(manifest['slots'],d.SLOTS,strict=True):
            tool,args=b.arguments(slot);self.assertEqual(row['operation'],tool);self.assertEqual(row['arguments_sha256'],d.fp(args))
        self.assertEqual(sum(x['mutating'] for x in manifest['slots']),3)

    def test_no_grant_or_false_template_can_open_reader_controller_or_TLS(self):
        self.f.auth.unlink()
        with patch.object(bridge.getpass,'getpass',side_effect=AssertionError('INPUT')) as reader,patch.object(d.wire.http.client,'HTTPSConnection',side_effect=AssertionError('TLS')) as tls:
            with self.assertRaises(Exception):bridge.worker(self.f.p)
            with self.assertRaises(Exception):d.wire.Wire(KEYS).dispatch('REST_CONFIG_PRE')
        reader.assert_not_called();tls.assert_not_called()
        self.f.auth.write_bytes(d.canonical(d.read(d.ROOT/'docs/m3/PROGRESS_M3_D1_V07_RETRY1_OWNER_GRANT_TEMPLATE_20261209.json')))
        with self.assertRaises(Exception):bridge.prepare(self.f.p)
        self.assertFalse(self.f.input.exists())

    def test_old_grant_wrong_manifest_or_unapproved_guarded_attempt_rejected(self):
        for edit in ({'kind':'NOURA_D1V06_EXPLICIT_TWO_PHASE_OWNER_START'},
            {'operations_manifest_sha256':'0'*64},{'guarded_runtime_permission_attempt_approved':False},
            {'credential_scope_approved':False},{'timing_policy_approved':False},{'m2_idle':False}):
            self.f.auth.write_bytes(d.canonical({**self.f.grant,**edit}))
            with self.assertRaises(Exception):bridge.prepare(self.f.p)

    def test_two_phase_ready_binds_without_backend_and_keys_stay_private(self):
        self.f.begin();self.assertEqual(self.f.session.flow.poll(),'BOUND')
        d.require_input_binding(d.Broker.open(self.f.p))
        for path in self.f.root.rglob('*.json'):self.assertNotIn('SYNTHETIC_PRIVATE_CANARY',path.read_text(encoding='utf-8'))

    def test_noTTY_echo_warning_and_invalid_header_never_collect(self):
        self.f.prepare()
        self.f.session.collect(Mock(side_effect=AssertionError('READ')),False)
        self.assertIn(self.f.session.flow.poll(),bridge.model.TERMINAL)
        self.assertFalse(self.f.session.flow._keys)

    def test_full20_fixed_TLS_stub_receipts_with_honest_readonly_role(self):
        self.f.begin();self.f.prefix()
        for slot in ('APPLY_DENY','AUDIT_DENY','APPLY_RPC','AUDIT_RPC'):self.f.step(slot)
        self.f.http('BUCKET_CREATE');self.f.http('BUCKET_VERIFY')
        for slot in d.POST:
            self.f.http(slot) if slot in d.wire.ROUTES else self.f.step(slot)
        b=d.Broker.open(self.f.p,postflight=True);result=b.finalize()
        self.assertTrue(result['deployment_pass']);self.assertEqual(result['requests'],20)
        self.assertEqual(result['mutations_dispatched'],3);self.assertFalse(result['Flutter_write_gate'])
        a=b.reply('AUDIT_POST');self.assertEqual(a['observed_current_user'],'supabase_read_only_user')
        self.assertFalse(a['preconditions']['policy_owner_ok']);self.assertFalse(a['executor_permission_preproven'])
        self.assertEqual(b.reply('NAMESPACE_POST')['namespace_sha256'],self.p['SR2_namespace_stable_sha256'])
        with self.assertRaises(Exception):b.request('APPLY_DENY')

    def test_stop_before_metadata_and_POST_missing_PRE_are_observations(self):
        self.f.begin();self.f.step('PROJECT_PRE');b=d.Broker.open(self.f.p)
        b.request('NAMESPACE_PRE');b.reject('NAMESPACE_PRE')
        for slot in d.POST:self.f.http(slot) if slot in d.wire.ROUTES else self.f.step(slot)
        result=b.finalize();self.assertFalse(result['deployment_pass']);self.assertEqual(result['requests'],8)
        self.assertEqual(result['http_evaluations']['REST_CONFIG_POST'],'NO_PRE_BASELINE')
        self.assertTrue((self.f.deploy/'REST_CONFIG_POST.observation.json').exists())
        self.assertEqual(b.reply('NAMESPACE_POST')['observation_status'],'OBSERVED_NO_PRE_BASELINE')

    def test_HTTP400_is_rejected_not_bucket_absence_or_channel_missing(self):
        self.f.begin();self.f.step('PROJECT_PRE');b=d.Broker.open(self.f.p);b.stop('PROJECT_PRE','SYNTHETIC_STOP')
        for slot in ('AUDIT_POST','NAMESPACE_POST'):self.f.step(slot)
        for slot in ('REST_CONFIG_POST','STORAGE_CONFIG_POST'):self.f.http(slot)
        with self.assertRaises(Exception):self.f.http('BUCKET_POST',400)
        self.f.step('PROJECT_POST');result=b.finalize()
        self.assertEqual(result['http_evaluations']['BUCKET_POST'],'TRANSPORT_REJECTED')
        self.assertFalse(result['deployment_pass'])

    def test_source_review_and_fresh_namespace_are_needed_before_write(self):
        self.f.begin()
        for slot in ('PROJECT_PRE','NAMESPACE_PRE','AUDIT_PRE'):self.f.step(slot)
        b=d.Broker.open(self.f.p)
        with self.assertRaises(Exception):b.request('REST_CONFIG_PRE')
        with self.assertRaises(Exception):b.request('APPLY_DENY')
        self.assertFalse((self.f.deploy/'APPLY_DENY.dispatched.json').exists())

    def test_guarded_payloads_change_only_added_guard_not_original_DDL(self):
        for slot in ('APPLY_DENY','APPLY_RPC'):
            plan=d.operating.migration.migration_proposal(slot)
            original=(d.ROOT/plan['source']).read_text(encoding='utf-8')
            self.assertEqual(plan['arguments']['query'].replace(d.operating.migration.GUARD,'',1),original)

    def test_POST_order_is_stable_and_failed_audit_does_not_invent_stage(self):
        self.assertEqual(d.POST,('AUDIT_POST','NAMESPACE_POST','REST_CONFIG_POST','STORAGE_CONFIG_POST','BUCKET_POST','PROJECT_POST'))
        self.f.begin();self.f.step('PROJECT_PRE');b=d.Broker.open(self.f.p)
        with self.assertRaises(Exception):b.request('NAMESPACE_POST')
        b.request('AUDIT_POST');b.reject('AUDIT_POST')
        b.request('NAMESPACE_POST');result=b.accept('NAMESPACE_POST',self.f.raw('NAMESPACE_POST'))
        self.assertFalse(result['interpreted']);self.assertEqual(result['code'],'AUDIT_STAGE_UNAVAILABLE')


if __name__=='__main__':unittest.main()
