from contextlib import ExitStack
from copy import deepcopy
import base64
import hashlib
import io
import json
import multiprocessing as mp
import os
from pathlib import Path
import struct
import sys
import time
import unittest
from unittest.mock import patch

from test_d1_v07_retry1_operating import Fixture,REAL_CHECK,d,bridge,vectors,KEYS
import d1_controller_v07_retry1 as controller


class PipeInput:
    def __init__(self,connection):self.connection=connection;self.data=bytearray()
    def read(self,n):
        while len(self.data)<n:
            try:self.data.extend(self.connection.recv_bytes())
            except EOFError:break
        result=bytes(self.data[:n]);del self.data[:n];return result


class PipeOutput:
    def __init__(self,connection):self.connection=connection;self.data=bytearray()
    def write(self,data):self.data.extend(data)
    def flush(self):self.connection.send_bytes(bytes(self.data));self.data.clear()


def child_paths(stack,p,root):
    for obj,name,callback in [(bridge,'input_root',lambda _:root/'input'),(bridge,'grant_path',lambda _:root/'owner.json'),
        (d,'root_for',lambda _:root/'deployment'),(d,'permit_path',lambda _:root/'execution.json'),
        (d,'check_package',lambda:(REAL_CHECK(),deepcopy(p))[1])]:stack.enter_context(patch.object(obj,name,callback))


def private_child(p,root_value):
    root=Path(root_value)
    from d1_retry2_channel_diagnostic_offline_v01 import loopback_only
    from d1_https_diagnostic_offline_v01 import _FakeConnection
    with ExitStack() as stack:
        child_paths(stack,p,root);stack.enter_context(loopback_only())
        stack.enter_context(patch.object(sys.stdin,'isatty',return_value=True))
        stack.enter_context(patch.object(bridge.getpass,'getpass',side_effect=iter(KEYS.values())))
        raw={'db_schema':'public,noura_progress_api','db_extra_search_path':'public,extensions',
            'fileSizeLimit':10485760,'capabilities':{'object_versioning':True},'migrationVersion':'synthetic-current',
            **{k:v for k,v in d.wire.BUCKET.items() if k!='type'},'jwt_secret':'SYNTHETIC_CONFIG_NEVER_PERSIST'}
        stack.enter_context(patch.object(d.wire.http.client,'HTTPSConnection',side_effect=lambda *a,**k:
            _FakeConnection(d.diagnostic.FakeCase(status=200,body=d.canonical(raw)))))
        sys.stdout=sys.stderr=open(os.devnull,'w')
        bridge.worker(p)


def controller_child(p,root_value,connection):
    root=Path(root_value)
    from d1_retry2_channel_diagnostic_offline_v01 import loopback_only
    with ExitStack() as stack:
        child_paths(stack,p,root);stack.enter_context(loopback_only())
        try:controller.serve(PipeInput(connection),PipeOutput(connection))
        finally:connection.close()


class Tests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):cls.p=REAL_CHECK()
    def setUp(self):self.f=Fixture(self.p)
    def tearDown(self):self.f.close()

    def start(self):
        self.f.prepare();self.f.collect();self.f.rpc_patch=patch.object(bridge,'rpc',side_effect=self.f.rpc);self.f.rpc_patch.start()
        c=controller.Controller(self.f.p);c.execute({'action':'BEGIN'});return c

    def test_controller_requires_grant_and_no_default_begin(self):
        self.f.auth.unlink()
        with self.assertRaises(Exception):controller.Controller(self.f.p)
        self.assertFalse(self.f.deploy.exists())

    def test_strict_framing_unknown_commands_and_no_credentials(self):
        stream=io.BytesIO();controller.send_frame(stream,{'action':'READY'});stream.seek(0)
        self.assertEqual(controller.read_frame(stream),{'action':'READY'})
        for payload in (b'{"x":1,"x":2}',b'{"x":NaN}'):
            with self.assertRaises(Exception):controller.read_frame(io.BytesIO(struct.pack('!I',len(payload))+payload))
        self.f.prepare();c=controller.Controller(self.f.p)
        for message in ({'action':'LOGIN','password':'SYNTHETIC'},{'action':'READY','key':'SYNTHETIC'}):
            with self.assertRaises(Exception):c.execute(message)
        with patch.object(bridge,'close_worker'):c.close()

    def test_large_chunked_audit_in_RAM_no_raw_file_and_no_replay(self):
        c=self.start()
        for slot in ('PROJECT_PRE','NAMESPACE_PRE'):
            c.execute({'action':'REQUEST','slot':slot});c.execute({'action':'ACCEPT','slot':slot,'reply':self.f.raw(slot)})
        c.execute({'action':'REQUEST','slot':'AUDIT_PRE'})
        value,blue=vectors.audit();value['audit']['d1_audit']['functions'][0]['definition']='SYNTHETIC_RAW_DEFINITION_CANARY'+'x'*550879
        data=d.canonical([{'d1_readonly_audit':value}])
        reply=c.execute({'action':'ACCEPT_BEGIN','slot':'AUDIT_PRE','total_bytes':len(data),'sha256':hashlib.sha256(data).hexdigest()})
        for sequence,start in enumerate(range(0,len(data),32768)):
            c.execute({'action':'ACCEPT_CHUNK','request_sha256':reply['request_sha256'],'sequence':sequence,
                'data_b64':base64.b64encode(data[start:start+32768]).decode()})
        summary=c.execute({'action':'ACCEPT_END','request_sha256':reply['request_sha256']})
        self.assertTrue(summary['interpreted']);self.assertIsNone(c.inbound)
        for path in self.f.root.rglob('*.json'):self.assertNotIn('SYNTHETIC_RAW_DEFINITION_CANARY',path.read_text(encoding='utf-8'))
        with self.assertRaises(Exception):c.execute({'action':'ACCEPT_BEGIN','slot':'AUDIT_PRE','total_bytes':len(data),'sha256':hashlib.sha256(data).hexdigest()})
        c.close()

    def test_bad_chunk_consumes_rejection_and_clears_RAM(self):
        c=self.start();c.execute({'action':'REQUEST','slot':'PROJECT_PRE'})
        result=c.execute({'action':'ACCEPT_BEGIN','slot':'PROJECT_PRE','total_bytes':1,'sha256':'0'*64})
        with self.assertRaises(Exception):c.execute({'action':'ACCEPT_CHUNK','request_sha256':result['request_sha256'],'sequence':1,'data_b64':'eA=='})
        self.assertIsNone(c.inbound);self.assertTrue((self.f.deploy/'PROJECT_PRE.rejected.json').exists());c.close()

    def test_actual_controller_and_private_worker_with_fake_reader_and_TLS(self):
        self.f.prepare();ctx=mp.get_context('spawn');worker=ctx.Process(target=private_child,args=(self.f.p,str(self.f.root)))
        worker.start();server=None;parent=None
        try:
            deadline=time.monotonic()+30
            while not (self.f.input/'worker-endpoint.json').exists() and time.monotonic()<deadline:
                self.assertTrue(worker.is_alive());time.sleep(0.05)
            self.assertTrue((self.f.input/'worker-endpoint.json').exists())
            parent,child=ctx.Pipe();server=ctx.Process(target=controller_child,args=(self.f.p,str(self.f.root),child));server.start();child.close()
            def receive():
                self.assertTrue(parent.poll(40));return controller.read_frame(io.BytesIO(parent.recv_bytes()))
            def call(value):
                stream=io.BytesIO();controller.send_frame(stream,value);parent.send_bytes(stream.getvalue());reply=receive()
                self.assertTrue(reply['ok'],reply);return reply['result']
            self.assertTrue(receive()['ok'])
            deadline=time.monotonic()+20
            while True:
                if call({'action':'READY'})['body']['state']=='READY':break
                self.assertLess(time.monotonic(),deadline);time.sleep(0.05)
            call({'action':'BEGIN'})
            for slot in ('PROJECT_PRE','NAMESPACE_PRE','AUDIT_PRE'):
                call({'action':'REQUEST','slot':slot});call({'action':'ACCEPT','slot':slot,'reply':self.f.raw(slot)})
            b=d.Broker.open(self.f.p);a=b.reply('AUDIT_PRE')
            call({'action':'REVIEW_AUDIT','review':{'kind':'D1_MANUAL_PRIVILEGED_PATH_REVIEW',
                'audit_reply_sha256':d.digest(self.f.deploy/'AUDIT_PRE.reply.json'),'inventory_sha256':a['inventory_sha256'],
                'reviewed':a['inventory'],'finding':'NO_STORAGE_BYPASS_AFTER_SOURCE_REVIEW'}})
            call({'action':'HTTP','slot':'REST_CONFIG_PRE'})
            for slot in d.POST:
                if slot in d.wire.ROUTES:call({'action':'HTTP','slot':slot})
                else:
                    call({'action':'REQUEST','slot':slot});call({'action':'ACCEPT','slot':slot,'reply':self.f.raw(slot)})
            result=call({'action':'FINALIZE'});self.assertFalse(result['assessment']['deployment_pass'])
            self.assertEqual(result['worker_close_code'],'OWNED_WORKER_EXIT_OBSERVED')
            server.join(10);worker.join(10);self.assertEqual(server.exitcode,0);self.assertEqual(worker.exitcode,0)
            for path in self.f.root.rglob('*.json'):self.assertNotIn('SYNTHETIC_PRIVATE_CANARY',path.read_text(encoding='utf-8'))
        finally:
            if parent is not None:parent.close()
            for process in (server,worker):
                if process is not None and process.pid is not None:
                    if process.is_alive():process.terminate()
                    process.join(5);process.close()


if __name__=='__main__':unittest.main()
