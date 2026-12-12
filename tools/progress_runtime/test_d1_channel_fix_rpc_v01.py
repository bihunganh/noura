"""Inherited guards plus full source validator through real Windows RPC."""
from contextlib import ExitStack,redirect_stdout
import getpass
import io
import json
import multiprocessing as mp
import os
from pathlib import Path
import time
import threading
import unittest
from unittest.mock import patch,MagicMock

import d1_private_input_channel_fix_offline_v01 as replacement
import test_d1_private_input_v02 as base
import test_d1_deployment_v05 as metadata_fixture
from d1_retry2_channel_diagnostic_offline_v01 import loopback_only,synthetic_root

d=replacement.d
ORIGINAL_CHILD=base.private_child
REAL_CHECK=d.check_package


def retry_child(p,root,blocked,status):
    base.bridge=replacement;base.d=d
    return ORIGINAL_CHILD(p,root,blocked,status)


def full_source_child(p,root_value,status,events,entered=None,release=None):
    root=synthetic_root(root_value);values=iter(base.KEYS.values())
    def check():
        result=REAL_CHECK()
        if result['planned_run_id']==p['planned_run_id']:raise AssertionError('REAL_ID')
        return p
    from d1_https_diagnostic_offline_v01 import _FakeConnection
    def fake(*args,**kwargs):
        events.put({'kind':'FAKE_TLS'})
        if entered is not None and not entered.is_set():
            entered.set()
            if not release.wait(12):raise TimeoutError('SYNTHETIC_GATE')
        return _FakeConnection(d.diagnostic.FakeCase(status=status,body=d.canonical({
            'db_schema':'public,noura_progress_api','db_extra_search_path':'public,extensions'})))
    try:
        with open(os.devnull,'w') as discard,redirect_stdout(discard),ExitStack() as stack:
            for owner,name,value in [(replacement,'input_root',lambda _:root/'input'),
                (replacement,'grant_path',lambda _:root/'owner.json'),(d,'root_for',lambda _:root/'deployment'),
                (d,'permit_path',lambda _:root/'execution.json'),(d,'check_package',check),
                (getpass,'getpass',lambda _:next(values))]:
                stack.enter_context(patch.object(owner,name,value))
            import sys
            stack.enter_context(patch.object(sys.stdin,'isatty',return_value=True))
            stack.enter_context(patch.object(d.wire.http.client,'HTTPSConnection',side_effect=fake))
            stack.enter_context(loopback_only())
            replacement.worker(p)
            events.put({'kind':'SOURCE_METADATA','value':d._sources.metadata()})
    except BaseException:raise SystemExit(73) from None


class Tests(base.Tests):
    @classmethod
    def setUpClass(cls):cls.p=REAL_CHECK();d.baseline.reader()

    def setUp(self):
        self.extra=[patch.object(base,'bridge',replacement),patch.object(base,'d',d),
                    patch.object(base,'private_child',retry_child),patch.object(metadata_fixture,'d',d)]
        for item in self.extra:item.start()
        super().setUp()

    def tearDown(self):
        try:super().tearDown()
        finally:
            for item in reversed(self.extra):item.stop()

    def test_offline_entrypoint_cannot_collect_real_keys(self):
        with patch.object(getpass,'getpass',side_effect=AssertionError('PROMPT')):
            for args in (['--secret-worker'],['--http','REST_CONFIG_PRE'],['--input-prepare']):
                self.assertEqual(d.main(args),2)

    def test_default_namespaced_root_is_denied_before_prompt_or_write(self):
        with patch.object(replacement,'input_root',return_value=Path(os.environ['LOCALAPPDATA'])/'NouraAI/validation/NO_REAL_INPUT'):
            with self.assertRaises(Exception):replacement.prepare(self.f.p)

    def test_package_change_after_verification_cannot_replace_disabled_plan(self):
        path=self.f.root/'race-package.json'
        path.write_text(json.dumps({'owner_start_approved':False}))
        class Guard:
            def verify(self):path.write_text(json.dumps({'owner_start_approved':True}))
        with patch.object(d,'PACKAGE',path),patch.object(d,'_sources',Guard()), \
             patch.object(d,'_prepared_package',{'owner_start_approved':False,'mode':'SYNTHETIC_OFFLINE_ONLY'}):
            value=REAL_CHECK();self.assertFalse(value['owner_start_approved'])
            value['owner_start_approved']=True
            self.assertFalse(REAL_CHECK()['owner_start_approved'])

    def test_rpc_connect_timeout_has_safe_phase_record(self):
        self.f.prepare()
        d.write(self.f.input/'worker-endpoint.json',{'port':1,'pid':os.getpid(),'input_claim_sha256':self.f.context.claim_sha})
        with patch.object(replacement.socket,'create_connection',side_effect=TimeoutError(base.CANARY)):
            with self.assertRaises(replacement.phase.ChannelRejected) as error:
                replacement.rpc(self.f.context,'STATUS',{'challenge':'a'*32})
        self.assertEqual(error.exception.code,'RPC_CONNECT_TIMEOUT')
        files=list(self.f.input.glob('phase-*.json'));self.assertEqual(len(files),1)
        body=replacement.verify(d.read(files[0]),self.f.context.input_seal)
        self.assertEqual(body['phase'],'CONNECT');self.f.assert_private(self)

    def test_rpc_read_timeout_is_distinct_from_connect_timeout(self):
        self.f.prepare()
        d.write(self.f.input/'worker-endpoint.json',{'port':1,'pid':os.getpid(),'input_claim_sha256':self.f.context.claim_sha})
        conn=MagicMock();conn.__enter__.return_value=conn
        conn.getsockname.return_value=('127.0.0.1',2)
        with patch.object(replacement.socket,'create_connection',return_value=conn), \
             patch.object(d.s,'peer_pid',return_value=os.getpid()), \
             patch.object(d.s,'send_frame'),patch.object(d.s,'receive_frame',side_effect=TimeoutError(base.CANARY)):
            with self.assertRaises(replacement.phase.ChannelRejected) as error:
                replacement.rpc(self.f.context,'STATUS',{'challenge':'a'*32})
        self.assertEqual(error.exception.code,'RPC_READ_TIMEOUT');self.f.assert_private(self)

    def test_lost_ack_uses_durable_outcome_without_HTTP_retry(self):
        self.f.begin();self.f.prefix();original=self.f.rpc;count=[]
        def lost(context,command,payload):
            value=original(context,command,payload)
            if command=='HTTP':count.append(1);raise TimeoutError(base.CANARY)
            return value
        from d1_https_diagnostic_offline_v01 import _FakeConnection
        def fake(*args,**kwargs):return _FakeConnection(d.diagnostic.FakeCase(body=d.canonical({
            'db_schema':'public,noura_progress_api','db_extra_search_path':'public,extensions'})))
        with patch.object(replacement,'rpc',side_effect=lost),patch.object(d.wire.http.client,'HTTPSConnection',side_effect=fake) as factory:
            summary=replacement.http_slot(self.f.p,'REST_CONFIG_PRE')
        self.assertEqual(summary['status'],200);self.assertEqual(count,[1]);self.assertEqual(factory.call_count,1)
        self.assertTrue((self.f.deploy/'REST_CONFIG_PRE.worker-outcome.json').exists())
        self.assertFalse((self.f.deploy/'REST_CONFIG_PRE.rejected.json').exists());self.f.assert_private(self)

    def test_tampered_durable_outcome_is_not_accepted(self):
        self.f.begin();self.f.prefix();original=self.f.rpc
        def lost(context,command,payload):
            value=original(context,command,payload)
            if command=='HTTP':
                path=self.f.deploy/'REST_CONFIG_PRE.worker-outcome.json';packet=d.read(path);packet['seal']='0'*64
                path.write_bytes(d.canonical(packet));raise TimeoutError(base.CANARY)
            return value
        from d1_https_diagnostic_offline_v01 import _FakeConnection
        with patch.object(replacement,'rpc',side_effect=lost),patch.object(d.wire.http.client,'HTTPSConnection',
                return_value=_FakeConnection(d.diagnostic.FakeCase(body=d.canonical({
                    'db_schema':'public,noura_progress_api','db_extra_search_path':'public,extensions'})))):
            with self.assertRaises(Exception):replacement.http_slot(self.f.p,'REST_CONFIG_PRE')
        self.assertTrue((self.f.deploy/'REST_CONFIG_PRE.rejected.json').exists())
        self.assertFalse((self.f.deploy/'REST_CONFIG_PRE.reply.json').exists());self.f.assert_private(self)

    def test_unknown_missing_outcome_does_not_replay_or_clear_rejection(self):
        self.f.begin();self.f.prefix()
        with patch.object(replacement,'rpc',side_effect=TimeoutError(base.CANARY)), \
             patch.object(d.wire.http.client,'HTTPSConnection',side_effect=AssertionError('REPLAY')) as factory:
            with self.assertRaises(Exception):replacement.http_slot(self.f.p,'REST_CONFIG_PRE')
            saved=d.digest(self.f.deploy/'REST_CONFIG_PRE.rejected.json')
            with self.assertRaises(Exception):replacement.http_slot(self.f.p,'REST_CONFIG_PRE')
        self.assertEqual(d.digest(self.f.deploy/'REST_CONFIG_PRE.rejected.json'),saved)
        factory.assert_not_called();self.f.assert_private(self)

    def test_full_validator_real_process_RPC_and_close_without_timeout_change(self):
        self.f.prepare();ctx=mp.get_context('spawn');events=ctx.Queue()
        child=ctx.Process(target=full_source_child,args=(self.f.p,str(self.f.root),200,events),daemon=True)
        original=REAL_CHECK
        def check():original();return self.f.p
        with patch.object(d,'check_package',side_effect=check),loopback_only():
            child.start()
            try:
                limit=time.monotonic()+60
                while not (self.f.input/'worker-endpoint.json').exists() and time.monotonic()<limit:
                    self.assertTrue(child.is_alive());child.join(0.1)
                self.assertTrue((self.f.input/'worker-endpoint.json').exists())
                replacement.begin(self.f.p);self.f.prefix()
                started=time.monotonic();value=replacement.http_slot(self.f.p,'REST_CONFIG_PRE');elapsed=time.monotonic()-started
                self.assertEqual(value['status'],200);self.assertLess(elapsed,30)
                replacement.close_worker(self.f.p);child.join(5);self.assertEqual(child.exitcode,0)
                rows=[]
                while not events.empty():rows.append(events.get())
                metadata=next(x['value'] for x in rows if x['kind']=='SOURCE_METADATA')
                self.assertGreater(metadata['files'],1500);self.assertFalse(metadata['authority_cached'])
                self.assertEqual(sum(x['kind']=='FAKE_TLS' for x in rows),1)
                print(json.dumps({'case':'FULL_SOURCES_REAL_RPC','HTTP_wall_seconds':elapsed,'metadata':metadata,
                                  'DEV_calls':0,'runtime_gate':False}),flush=True)
                self.f.assert_private(self)
            finally:
                if child.is_alive():child.terminate();child.join(3)
                events.close();events.join_thread()

    def test_full_validator_queued_POST_then_CLOSE_under_original_deadline(self):
        self.f.prepare();ctx=mp.get_context('spawn');events=ctx.Queue()
        entered,release=ctx.Event(),ctx.Event()
        child=ctx.Process(target=full_source_child,args=(self.f.p,str(self.f.root),403,events,entered,release),daemon=True)
        def check():REAL_CHECK();return self.f.p
        results={};post_connected=threading.Event();close_connected=threading.Event()
        original_connect=replacement.socket.create_connection
        def connect(*args,**kwargs):
            conn=original_connect(*args,**kwargs)
            if threading.current_thread().name=='SYNTHETIC_POST':post_connected.set()
            if threading.current_thread().name=='SYNTHETIC_CLOSE':close_connected.set()
            return conn
        def http(slot):
            try:replacement.http_slot(self.f.p,slot);results[slot]='UNEXPECTED_ACCEPT'
            except Exception:results[slot]='REJECTED'
        def close():
            try:replacement.close_worker(self.f.p);results['close']='ACK'
            except Exception:results['close']='UNCONFIRMED'
        threads=[]
        with patch.object(d,'check_package',side_effect=check),loopback_only():
            child.start()
            try:
                limit=time.monotonic()+60
                while not (self.f.input/'worker-endpoint.json').exists() and time.monotonic()<limit:
                    self.assertTrue(child.is_alive());child.join(0.1)
                replacement.begin(self.f.p);self.f.prefix()
                with patch.object(replacement.socket,'create_connection',side_effect=connect):
                    pre=threading.Thread(target=http,args=('REST_CONFIG_PRE',),name='SYNTHETIC_PRE');threads.append(pre);pre.start()
                    self.assertTrue(entered.wait(25),{'result':results,'RPC_receive_limit':30})
                    post=threading.Thread(target=http,args=('REST_CONFIG_POST',),name='SYNTHETIC_POST');threads.append(post);post.start()
                    self.assertTrue(post_connected.wait(5))
                    closer=threading.Thread(target=close,name='SYNTHETIC_CLOSE');threads.append(closer);closer.start()
                    self.assertTrue(close_connected.wait(5));release.set()
                    for thread in threads:thread.join(30);self.assertFalse(thread.is_alive())
                self.assertEqual(results,{'REST_CONFIG_PRE':'REJECTED','REST_CONFIG_POST':'REJECTED','close':'ACK'})
                broker=d.Broker.open(self.f.p,postflight=True)
                for slot in ('REST_CONFIG_PRE','REST_CONFIG_POST'):
                    self.assertEqual(broker.http_record(slot)['packet']['body']['result']['diagnostic']['status'],403)
                child.join(5);self.assertEqual(child.exitcode,0)
                self.f.assert_private(self)
            finally:
                release.set()
                if child.is_alive():child.terminate();child.join(3)
                for thread in threads:thread.join(3)
                events.close();events.join_thread()


if __name__=='__main__':unittest.main()
