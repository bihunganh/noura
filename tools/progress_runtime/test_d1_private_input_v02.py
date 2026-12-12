"""Hidden-reader and actual D1v05 adapter code paths, isolated synthetic grants.

All paths redirected to owned temp fixtures; TLS constructors/readers mocked.
No hosted request, real prompt or real authorization is issued by these tests.
"""
from copy import deepcopy
from datetime import timedelta
import getpass
import io
import os
from pathlib import Path
import socket
import tempfile
import unittest
from unittest.mock import patch,Mock,MagicMock
import warnings
import multiprocessing as mp
import time
import sys

import d1_private_input_v02 as bridge
d=bridge.d
KEYS={'management':'sbp_FAKE_6653f7','storage':'sb_secret_FAKE_6653f7'}
CANARY='SYNTHETIC_SECRET_DO_NOT_PERSIST'


def private_child(p,root,blocked,status):
    # Operational worker entrypoint with fake console/reader/TLS, real Windows IPC.
    root=Path(root)
    patches=[patch.object(bridge,'input_root',return_value=root/'input'),patch.object(bridge,'grant_path',return_value=root/'owner.json'),
        patch.object(d,'root_for',return_value=root/'deployment'),patch.object(d,'permit_path',return_value=root/'execution.json'),
        patch.object(d,'check_package',return_value=p),patch.object(sys.stdin,'isatty',return_value=True)]
    sys.stdout=sys.stderr=open(os.devnull,'w')
    values=iter(KEYS.values())
    def read(_):
        if blocked:time.sleep(30)
        return next(values)
    from d1_https_diagnostic_offline_v01 import _FakeConnection
    def connection(*args,**kwargs):
        return _FakeConnection(d.diagnostic.FakeCase(status=status,body=d.canonical({'db_schema':'public,noura_progress_api','db_extra_search_path':'public,extensions'})))
    patches.extend([patch.object(getpass,'getpass',side_effect=read),patch.object(d.wire.http.client,'HTTPSConnection',side_effect=connection)])
    try:
        for item in patches:item.start()
        bridge.worker(p)
    except BaseException:os._exit(73)
    finally:
        for item in reversed(patches):item.stop()


class Fixture:
    def __init__(self,p):
        self.tmp=tempfile.TemporaryDirectory(prefix='noura-d1v05-SYNTHETIC-')
        self.root=Path(self.tmp.name).resolve();self.p=deepcopy(p)
        self.p['planned_run_id']='10000000-0000-4000-8000-000000000051'
        self.p['planned_input_id']='10000000-0000-4000-8000-000000000052'
        from test_sdk_read_runner import synthetic_metadata
        self.p['SR2_namespace_stable_sha256']=d.s.sha(d.baseline.reader().stable({'database':synthetic_metadata('post')['database']}).encode())
        self.input=self.root/'input';self.deploy=self.root/'deployment';self.auth=self.root/'owner.json';self.exec=self.root/'execution.json'
        self.real_now=d.now;self.offset=0
        self.patches=[patch.object(bridge,'input_root',return_value=self.input),patch.object(bridge,'grant_path',return_value=self.auth),
            patch.object(d,'root_for',return_value=self.deploy),patch.object(d,'permit_path',return_value=self.exec),
            patch.object(d,'check_package',return_value=self.p),patch.object(d,'now',side_effect=lambda:self.real_now()+timedelta(seconds=self.offset))]
        for item in self.patches:item.start()
        now=d.now()
        self.grant={'kind':'NOURA_D1V05_EXPLICIT_TWO_PHASE_OWNER_START','input_id':self.p['planned_input_id'],'run_id':self.p['planned_run_id'],
            'package_sha256':d.digest(d.PACKAGE),'target':d.s.PROJECT,'scope':'HIDDEN_INPUT_THEN_DISABLED_INFRASTRUCTURE_ONLY',
            'collection_approved':True,'execution_approved':True,'timing_policy_approved':True,'timing_policy':self.p['timing_policy'],
            'm2_idle':True,'owner_statement':'SYNTHETIC_OFFLINE_TEST_ONLY','issued_at':now.isoformat(),'expires_at':(now+timedelta(minutes=60)).isoformat()}
        d.write(self.auth,self.grant)
        self.session=None;self.rpc_patch=None

    def prepare(self):
        bridge.prepare(self.p);self.context=bridge.Context(self.p);self.session=bridge.Session(self.context)
        return self.context

    def collect(self):
        reader=Mock(side_effect=[KEYS['management'],KEYS['storage']])
        self.session.collect(reader,True);return reader

    def wire_rpc(self):
        self.rpc_patch=patch.object(bridge,'rpc',side_effect=self.rpc)
        self.rpc_patch.start()

    def rpc(self,context,command,payload):
        body={'kind':'D1V05_INPUT_CONTROL','binding':bridge.asdict(bridge.binding(self.p)),
            'input_claim_sha256':context.claim_sha,'pid':os.getpid(),'nonce':d.s.secrets.token_hex(16),'command':command,'payload':payload}
        response=self.session.handle(bridge.signed(body,context.input_seal),os.getpid())
        value=bridge.verify(response,context.input_seal)
        if value['request_sha256']!=d.fp(body):raise AssertionError('CONTEXT')
        return value['result']

    def begin(self):
        self.prepare();self.collect();self.wire_rpc();return bridge.begin(self.p)

    def prefix(self):
        from test_d1_deployment_v05 import Model
        # Only use frozen synthetic metadata helpers, no remote tool dispatch.
        (self.root/'metadata-helper').mkdir()
        model=Model(self.p,str(self.root/'metadata-helper'))
        model.p=self.p;model.root=self.deploy;model.b=d.Broker.open(self.p)
        model.through('AUDIT_PRE')
        return model

    def assert_private(self,test):
        for path in self.root.rglob('*.json'):
            test.assertNotIn(CANARY,path.read_text(encoding='utf-8'),str(path))

    def close(self):
        if self.session is not None:self.session.clear()
        if self.rpc_patch is not None:self.rpc_patch.stop()
        for item in reversed(self.patches):item.stop()
        assert self.root.parent==Path(tempfile.gettempdir()).resolve() and self.root.name.startswith('noura-d1v05-SYNTHETIC-')
        self.tmp.cleanup()  # Exact owned synthetic target checked before recursive cleanup.


class Tests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):cls.p=d.check_package();d.baseline.reader()
    def setUp(self):self.f=Fixture(self.p)
    def tearDown(self):self.f.close()

    def test_input_before_execution_and_fresh_READY_derives_permit(self):
        self.f.prepare();self.assertFalse(self.f.exec.exists());self.assertFalse(self.f.deploy.exists())
        self.f.collect();self.f.wire_rpc()
        self.assertEqual(bridge.status(self.f.p)['body']['state'],'READY')
        self.assertFalse(self.f.exec.exists())
        self.assertEqual(bridge.begin(self.f.p)['DEV_calls'],0)
        self.assertEqual(self.f.session.flow.poll(),'BOUND')
        d.require_input_binding(d.Broker.open(self.f.p))
        self.f.assert_private(self)

    def test_31minute_input_delay_does_not_expire_future_execution(self):
        self.f.prepare();self.f.offset=1860;self.f.collect();self.f.wire_rpc();bridge.begin(self.f.p)
        a=bridge.execution_permit(self.f.p)
        self.assertEqual(a['expires_at'],self.f.grant['expires_at'])
        self.assertLess((d.stamp(a['expires_at'])-d.stamp(a['issued_at'])).total_seconds(),1740)
        self.assertFalse((self.f.deploy/'PROJECT_PRE.dispatched.json').exists())

    def test_missing_owner_grant_denies_before_hidden_reader_or_socket(self):
        self.f.auth.unlink()
        with patch.object(getpass,'getpass',side_effect=AssertionError('PROMPT')) as reader,patch.object(socket,'socket',side_effect=AssertionError('SOCKET')) as net:
            for args in (['--input-prepare'],['--secret-worker'],['--begin']):self.assertEqual(d.main(args),2)
            reader.assert_not_called();net.assert_not_called()
        self.assertFalse(self.f.input.exists());self.assertFalse(self.f.deploy.exists())

    def test_old_or_wrong_target_grant_cannot_collect(self):
        for field,value in [('kind','NOURA_D1V04_EXPLICIT_OWNER_START'),('target',{}),('collection_approved',False),('execution_approved',False),
                            ('timing_policy_approved',False),('m2_idle',False),('package_sha256','0'*64)]:
            a={**self.f.grant,field:value};self.f.auth.write_bytes(d.canonical(a))
            with self.assertRaises(Exception):bridge.grant(self.f.p)

    def test_expired_overlong_or_changed_timing_policy_denied(self):
        now=d.now()
        for changes in [{'expires_at':(now-timedelta(seconds=1)).isoformat()},
                        {'expires_at':(now+timedelta(seconds=3601)).isoformat()},
                        {'timing_policy':{**self.f.p['timing_policy'],'execution_max_seconds':3600}}]:
            self.f.auth.write_bytes(d.canonical({**self.f.grant,**changes}))
            with self.assertRaises(Exception):bridge.grant(self.f.p)

    def test_reader_requires_interactive_and_authorization_before_first_read(self):
        reader=Mock(return_value=KEYS['management'])
        with self.assertRaises(bridge.header.SafeError):bridge.private_keys(reader,False,lambda:None)
        with self.assertRaises(bridge.header.SafeError):bridge.private_keys(reader,True,lambda:(_ for _ in ()).throw(RuntimeError(CANARY)))
        reader.assert_not_called()

    def test_GetPassWarning_never_falls_back_to_echo(self):
        def warning(_):warnings.warn(CANARY,getpass.GetPassWarning);return KEYS['management']
        with self.assertRaises(bridge.header.SafeError) as error:bridge.private_keys(warning,True,lambda:None)
        self.assertNotIn(CANARY,str(error.exception))

    def test_reader_toxic_exception_or_keyboard_interrupt_redacted(self):
        class Toxic(Exception):
            def __str__(self):raise AssertionError('STRINGIFIED')
        for error in (Toxic(CANARY),KeyboardInterrupt()):
            with self.assertRaises(bridge.header.SafeError) as caught:bridge.private_keys(Mock(side_effect=error),True,lambda:None)
            self.assertNotIn(CANARY,str(caught.exception))

    def test_expiry_after_A_prevents_B_read(self):
        calls=[]
        def admit():
            calls.append(1)
            if len(calls)>1:raise RuntimeError(CANARY)
        reader=Mock(return_value=KEYS['management'])
        with self.assertRaises(bridge.header.SafeError):bridge.private_keys(reader,True,admit)
        self.assertEqual(reader.call_count,1)

    def test_invalid_unicode_header_stops_before_second_prompt_and_safe_record(self):
        self.f.prepare();reader=Mock(side_effect=['sbp_'+CANARY+'…',KEYS['storage']])
        self.f.session.collect(reader,True)
        self.assertEqual(reader.call_count,1)
        code=d.read(self.f.input/'input-diagnostic.json')
        self.assertEqual(code['code'],'NON_ASCII');self.assertFalse(code['provider_verified'])
        self.assertFalse(self.f.session.flow._keys);self.f.assert_private(self)

    def test_duplicate_prepare_or_input_does_not_replace_keys(self):
        self.f.prepare();self.f.collect()
        with self.assertRaises(Exception):bridge.prepare(self.f.p)
        self.f.session.collect(Mock(side_effect=list(KEYS.values())),True)
        self.assertNotEqual(self.f.session.flow.poll(),'READY');self.assertFalse(self.f.session.flow._keys)

    def test_stale_READY_cannot_issue_execution_artifacts(self):
        self.f.prepare();self.f.collect();self.f.wire_rpc();status=bridge.status(self.f.p);self.f.offset=31
        with patch.object(bridge,'status',return_value=status):
            with self.assertRaises(Exception):bridge.begin(self.f.p)
        self.assertFalse(self.f.exec.exists());self.assertFalse(self.f.deploy.exists())

    def test_Bind_ack_loss_preserves_claim_and_blocks_normal_MCP(self):
        self.f.prepare();self.f.collect();self.f.wire_rpc()
        original=self.f.rpc
        def dropped(context,command,payload):
            value=original(context,command,payload)
            if command=='BIND':raise OSError(CANARY)
            return value
        with patch.object(bridge,'rpc',side_effect=dropped):
            with self.assertRaises(Exception):bridge.begin(self.f.p)
        self.assertTrue((self.f.deploy/'claim.json').exists());self.assertFalse((self.f.deploy/'input-bound-ack.json').exists())
        with self.assertRaises(Exception):d.Broker.open(self.f.p).request('PROJECT_PRE')
        with self.assertRaises(Exception):bridge.begin(self.f.p)
        self.assertFalse((self.f.deploy/'PROJECT_PRE.dispatched.json').exists())

    def test_input_seal_cannot_forge_controller_bind(self):
        self.f.begin();broker=d.Broker.open(self.f.p)
        body=d.read(self.f.deploy/'input-binding.json')['body']
        with self.assertRaises(Exception):bridge.validate_bind(self.f.context,broker,bridge.signed(body,self.f.context.input_seal))

    def test_cancel_during_bind_proof_cannot_resurrect_worker(self):
        self.f.prepare();self.f.collect();self.f.wire_rpc()
        original=bridge.validate_bind
        def cancelled(*args):
            result=original(*args)
            self.f.session.flow.cancel(bridge.binding(self.f.p).input_id)
            return result
        with patch.object(bridge,'validate_bind',side_effect=cancelled):
            with self.assertRaises(Exception):bridge.begin(self.f.p)
        self.assertEqual(self.f.session.flow.poll(),'CANCELLED')
        self.assertFalse((self.f.deploy/'input-bound-ack.json').exists())

    def test_claim_permit_or_owner_tamper_blocks_even_after_BIND(self):
        self.f.begin();broker=d.Broker.open(self.f.p)
        a=d.read(self.f.exec);a['expires_at']=(d.now()+timedelta(hours=2)).isoformat();self.f.exec.write_bytes(d.canonical(a))
        with self.assertRaises(Exception):d.require_input_binding(broker)
        self.assertFalse((self.f.deploy/'PROJECT_PRE.dispatched.json').exists())

    def test_missing_bound_ack_is_not_accepted_as_worker_admission(self):
        self.f.begin();(self.f.deploy/'input-bound-ack.json').unlink()
        with self.assertRaises(Exception):d.Broker.open(self.f.p).request('PROJECT_PRE')

    def test_READY_replay_cross_PID_or_bad_seal_rejected(self):
        self.f.prepare();self.f.collect();self.f.wire_rpc();packet=bridge.status(self.f.p)
        with self.assertRaises(Exception):bridge.attestation(self.f.context,packet,controller_pid=os.getpid()+1)
        bad=deepcopy(packet);bad['seal']='0'*64
        with self.assertRaises(Exception):bridge.attestation(self.f.context,bad)

    def test_real_adapter_code_after_bound_and_actual_preflight_uses_mock_TLS(self):
        self.f.begin();self.f.prefix()
        connection=MagicMock();response=connection.getresponse.return_value
        response.status=200;response.getheader.return_value='application/json'
        response.read.return_value=d.canonical({'db_schema':'public,noura_progress_api','db_extra_search_path':'public,extensions'})
        def request(*args):
            self.assertTrue((self.f.deploy/'REST_CONFIG_PRE.https-sent.json').exists())
        connection.request.side_effect=request
        with patch.object(d.wire.http.client,'HTTPSConnection',return_value=connection) as factory,patch.object(socket,'socket',side_effect=AssertionError('REAL_SOCKET')):
            summary=bridge.http_slot(self.f.p,'REST_CONFIG_PRE')
        self.assertEqual(summary['status'],200);self.assertEqual(factory.call_count,1)
        self.assertFalse(self.f.session.flow._keys)
        self.f.assert_private(self)

    def test_no_bound_or_no_preflight_never_reaches_TLS(self):
        self.f.begin()
        with patch.object(d.wire.http.client,'HTTPSConnection',side_effect=AssertionError('TLS')) as factory:
            with self.assertRaises(Exception):bridge.http_slot(self.f.p,'REST_CONFIG_PRE')
            factory.assert_not_called()

    def test_expired_execution_allows_only_remaining_MCP_postflight(self):
        self.f.begin();self.f.prefix();self.f.offset=1801
        with self.assertRaises(Exception):d.Broker.open(self.f.p)
        broker=d.Broker.open(self.f.p,postflight=True)
        self.assertEqual(broker.request('PROJECT_POST')['slot'],'PROJECT_POST')
        with patch.object(d.wire.http.client,'HTTPSConnection',side_effect=AssertionError('TLS')) as factory:
            with self.assertRaises(Exception):d.wire.Wire(KEYS).dispatch('REST_CONFIG_POST')
            factory.assert_not_called()

    def test_input_control_nonce_and_kernel_PID_binding(self):
        self.f.prepare()
        body={'kind':'D1V05_INPUT_CONTROL','binding':bridge.asdict(bridge.binding(self.f.p)),'input_claim_sha256':self.f.context.claim_sha,
              'pid':os.getpid(),'nonce':'e'*32,'command':'STATUS','payload':{'challenge':'f'*32}}
        packet=bridge.signed(body,self.f.context.input_seal)
        with self.assertRaises(Exception):self.f.session.handle(packet,os.getpid()+1)
        self.f.session.handle(packet,os.getpid())
        with self.assertRaises(Exception):self.f.session.handle(packet,os.getpid())

    def test_class_only_REQUEST_encoding_diagnostic_is_versioned_and_safe(self):
        error=UnicodeEncodeError('ascii',CANARY,0,1,CANARY)
        # Direct fake connection raises an actual encoding exception without network.
        connection=MagicMock();connection.request.side_effect=error
        observed=d.diagnostic.observe('REST_CONFIG_PRE',connection,'FIXED_TLS',{})
        self.assertEqual(observed['diagnostic']['code'],'HEADER_ENCODING_FAILURE')
        self.assertNotIn(CANARY,d.canonical(observed).decode())
        bad={**observed['diagnostic'],'phase':'BODY'}
        with self.assertRaises(Exception):d.diagnostic.encode(bad)

    def test_raw_key_or_live_flag_cannot_enter_diagnostic_codec(self):
        observation=d.diagnostic.observation('REST_CONFIG_PRE','FIXED_TLS')
        for field,value in [('raw_key',CANARY),('live_allowed',True),('code',CANARY)]:
            with self.assertRaises(Exception):d.diagnostic.encode({**observation,field:value})

    def test_header_failure_before_TLS_constructor(self):
        with patch.object(d.wire.http.client,'HTTPSConnection',side_effect=AssertionError('TLS')) as factory:
            with self.assertRaises(Exception):d.wire.Wire({**KEYS,'management':'sbp_…'})
            factory.assert_not_called()

    def test_no_provider_keys_in_DPAPI_metadata_or_receipts(self):
        self.f.begin();self.f.assert_private(self)
        decoded=bridge.decode(d.s.dpapi((self.f.input/'control-caps.dpapi').read_bytes(),False))
        self.assertEqual(set(decoded),{'input','controller'})
        self.assertNotIn(CANARY,str(decoded))

    def child(self,blocked=False,status=200):
        child=mp.get_context('spawn').Process(target=private_child,args=(self.f.p,str(self.f.root),blocked,status),daemon=True)
        child.start()
        deadline=time.monotonic()+10
        while not (self.f.input/'worker-endpoint.json').exists() and time.monotonic()<deadline:
            self.assertTrue(child.is_alive());time.sleep(0.05)
        self.assertTrue((self.f.input/'worker-endpoint.json').exists())
        return child

    def test_actual_private_worker_entrypoint_RPC_bind_and_D1_mock_TLS(self):
        self.f.prepare();child=self.child()
        try:
            deadline=time.monotonic()+5
            while time.monotonic()<deadline:
                status=bridge.status(self.f.p)
                if status['body']['state']=='READY':break
                time.sleep(0.05)
            self.assertEqual(status['body']['worker_pid'],child.pid)
            self.assertEqual(status['body']['state'],'READY')
            bridge.begin(self.f.p);self.f.prefix()
            result=bridge.http_slot(self.f.p,'REST_CONFIG_PRE')
            self.assertEqual(result['status'],200);self.f.assert_private(self)
            bridge.close_worker(self.f.p);child.join(3)
            self.assertEqual(child.exitcode,0)
        finally:
            if child.is_alive():child.terminate();child.join(2)

    def test_actual_worker_exits_on_expiry_while_reader_blocked(self):
        self.f.grant['expires_at']=(d.now()+timedelta(seconds=5)).isoformat()
        self.f.auth.write_bytes(d.canonical(self.f.grant));self.f.prepare();child=self.child(blocked=True)
        try:
            self.assertEqual(bridge.status(self.f.p)['body']['state'],'WAITING_INPUT')
            child.join(8);self.assertEqual(child.exitcode,74)
            self.assertFalse(self.f.exec.exists());self.f.assert_private(self)
        finally:
            if child.is_alive():child.terminate();child.join(2)

    def test_HTTP403_stops_normal_but_worker_preserves_only_authorized_POST(self):
        self.f.prepare();child=self.child(status=403)
        try:
            deadline=time.monotonic()+5
            while bridge.status(self.f.p)['body']['state']!='READY' and time.monotonic()<deadline:time.sleep(0.05)
            bridge.begin(self.f.p);self.f.prefix()
            with self.assertRaises(Exception):bridge.http_slot(self.f.p,'REST_CONFIG_PRE')
            b=d.Broker.open(self.f.p)
            self.assertEqual(b.http_record('REST_CONFIG_PRE')['evaluation'],'TRANSPORT_REJECTED')
            self.assertTrue(child.is_alive())
            with self.assertRaises(Exception):b.request('STORAGE_CONFIG_PRE')
            with self.assertRaises(Exception):bridge.http_slot(self.f.p,'REST_CONFIG_POST')
            self.assertEqual(b.http_record('REST_CONFIG_POST')['packet']['body']['result']['diagnostic']['status'],403)
            bridge.close_worker(self.f.p);child.join(3);self.assertEqual(child.exitcode,0)
            self.f.assert_private(self)
        finally:
            if child.is_alive():child.terminate();child.join(2)

    def test_early_finalize_does_not_close_POST_worker(self):
        fake=Mock();fake.finalize.side_effect=RuntimeError('INCOMPLETE')
        with patch.object(d.Broker,'open',return_value=fake),patch.object(bridge,'close_worker') as close:
            with self.assertRaises(RuntimeError):bridge.finalize(self.f.p)
            close.assert_not_called()

    def test_finalize_keeps_assessment_and_marks_unknown_worker_close(self):
        self.f.begin();b=d.Broker.open(self.f.p)
        d.write(self.f.deploy/'assessment.json',{'status':'SYNTHETIC_SETTLED'})
        with patch.object(d.Broker,'open',return_value=b),patch.object(b,'finalize',return_value={'status':'SYNTHETIC_SETTLED'}):
            result=bridge.finalize(self.f.p)
        self.assertEqual(result['worker_close_code'],'WORKER_CLOSE_UNCONFIRMED')
        self.assertEqual(result['assessment_sha256'],d.digest(self.f.deploy/'assessment.json'))
        self.f.assert_private(self)


if __name__=='__main__':unittest.main()
