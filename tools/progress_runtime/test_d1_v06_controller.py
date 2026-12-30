import io
import json
import struct
import multiprocessing as mp
import os
import time
from pathlib import Path
from contextlib import ExitStack
import unittest
from unittest.mock import patch

import test_d1_v06_operating_adapter as fixtures
import d1_controller_v06 as controller

d=fixtures.d;bridge=fixtures.bridge


class PipeInput:
    def __init__(self,conn):self.conn=conn;self.buffer=bytearray()
    def read(self,size):
        while len(self.buffer)<size:
            try:self.buffer.extend(self.conn.recv_bytes())
            except EOFError:break
        value=bytes(self.buffer[:size]);del self.buffer[:size];return value


class PipeOutput:
    def __init__(self,conn):self.conn=conn;self.buffer=bytearray()
    def write(self,data):self.buffer.extend(data)
    def flush(self):self.conn.send_bytes(bytes(self.buffer));self.buffer.clear()


def full_server(p,root_value,conn):
    root=Path(root_value)
    from d1_retry2_channel_diagnostic_offline_v01 import synthetic_root,loopback_only
    synthetic_root(root)
    def check():fixtures.REAL_CHECK();return p
    with ExitStack() as stack:
        for owner,name,value in [(bridge,'input_root',lambda _:root/'input'),
            (bridge,'grant_path',lambda _:root/'owner.json'),(d,'root_for',lambda _:root/'deployment'),
            (d,'permit_path',lambda _:root/'execution.json'),(d,'check_package',check)]:
            stack.enter_context(patch.object(owner,name,value))
        stack.enter_context(loopback_only())
        try:controller.serve(PipeInput(conn),PipeOutput(conn))
        except Exception:controller.send_frame(PipeOutput(conn),{'ok':False,'error':'SERVER_SETUP_REJECTED'})
        finally:conn.close()


class Tests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):cls.p=fixtures.REAL_CHECK();d.baseline.reader()

    def setUp(self):
        self.extra=[patch.object(fixtures.base,'bridge',bridge),patch.object(fixtures.base,'d',d),
                    patch.object(fixtures.metadata_fixture,'d',d)]
        for x in self.extra:x.start()
        self.f=fixtures.Fixture(self.p)

    def tearDown(self):
        try:self.f.close()
        finally:
            for x in reversed(self.extra):x.stop()

    def test_framing_roundtrip_and_oversize_denied_without_echo(self):
        stream=io.BytesIO();controller.send_frame(stream,{'action':'READY'});stream.seek(0)
        self.assertEqual(controller.read_frame(stream),{'action':'READY'})
        with self.assertRaises(Exception):controller.read_frame(io.BytesIO(struct.pack('!I',controller.MAX_FRAME+1)))
        with self.assertRaises(Exception):controller.read_frame(io.BytesIO(b'\x00\x00'))

    def test_grant_required_before_controller_intent(self):
        with self.assertRaises(Exception):controller.Controller(self.f.p)
        self.assertFalse(self.f.input.exists())

    def test_controller_start_is_one_shot_and_default_does_not_begin(self):
        self.f.prepare();value=controller.Controller(self.f.p)
        self.assertFalse(self.f.exec.exists())
        with self.assertRaises(Exception):controller.Controller(self.f.p)
        with patch.object(bridge,'close_worker'):value.close()

    def test_unknown_commands_or_credentials_are_not_actions(self):
        self.f.prepare();value=controller.Controller(self.f.p)
        for message in [{'action':'LOGIN','password':'SYNTHETIC_PRIVATE'},
                        {'action':'READY','token':'SYNTHETIC_PRIVATE'},
                        {'action':'HTTP','slot':'UPLOAD_OBJECT'}]:
            with self.assertRaises(Exception):value.execute(message)
        with patch.object(bridge,'close_worker'):value.close()

    def test_protocol_ready_begin_and_MCP_request_use_one_controller(self):
        self.f.prepare();self.f.collect();self.f.wire_rpc();value=controller.Controller(self.f.p)
        self.assertEqual(value.execute({'action':'READY'})['body']['state'],'READY')
        self.assertEqual(value.execute({'action':'BEGIN'})['DEV_calls'],0)
        request=value.execute({'action':'REQUEST','slot':'PROJECT_PRE'})
        self.assertEqual(request['arguments'],{'id':d.s.PROJECT['id']})
        summary=value.execute({'action':'ACCEPT','slot':'PROJECT_PRE','reply':d.s.PROJECT})
        self.assertEqual(summary['project'],d.s.PROJECT)
        with patch.object(bridge,'close_worker') as close:value.close();close.assert_not_called()
        self.f.assert_private(self)

    def test_actual_persistent_controller_full_sources_and_private_worker(self):
        self.f.prepare();ctx=mp.get_context('spawn')
        worker=ctx.Process(target=fixtures.private_child,args=(self.f.p,str(self.f.root),False,200),daemon=True)
        parent_conn,child_conn=ctx.Pipe(duplex=True)
        server=ctx.Process(target=full_server,args=(self.f.p,str(self.f.root),child_conn),daemon=True)
        def receive():
            self.assertTrue(parent_conn.poll(120))
            value=controller.read_frame(io.BytesIO(parent_conn.recv_bytes()))
            self.assertTrue(value['ok'],value)
            return value['result']
        def command(value):
            out=io.BytesIO();controller.send_frame(out,value);parent_conn.send_bytes(out.getvalue());return receive()
        try:
            worker.start();limit=time.monotonic()+15
            while not (self.f.input/'worker-endpoint.json').exists() and time.monotonic()<limit:
                self.assertTrue(worker.is_alive());worker.join(0.05)
            self.assertTrue((self.f.input/'worker-endpoint.json').exists())
            server.start();child_conn.close()
            self.assertEqual(receive()['status'],'CONTROLLER_OPEN_NO_BACKEND')
            self.assertEqual(command({'action':'BEGIN'})['DEV_calls'],0)
            self.assertEqual(command({'action':'REQUEST','slot':'PROJECT_PRE'})['arguments'],{'id':d.s.PROJECT['id']})
            command({'action':'ACCEPT','slot':'PROJECT_PRE','reply':d.s.PROJECT})
            from test_d1_deployment_v05 import Model,capability
            (self.f.root/'oracle').mkdir();model=Model(self.f.p,str(self.f.root/'oracle'));model.p=self.f.p
            command({'action':'REQUEST','slot':'NAMESPACE_PRE'})
            command({'action':'ACCEPT','slot':'NAMESPACE_PRE','reply':[model.row()]})
            command({'action':'REQUEST','slot':'AUDIT_PRE'})
            summary=command({'action':'ACCEPT','slot':'AUDIT_PRE','reply':[{
                'd1_preflight_observation':{'d1_audit':model.audit(),'d1_owner_capability':capability()}}]})
            review={'kind':'D1_MANUAL_PRIVILEGED_PATH_REVIEW',
                'audit_reply_sha256':d.digest(self.f.deploy/'AUDIT_PRE.reply.json'),
                'inventory_sha256':summary['inventory_sha256'],'reviewed':summary['inventory'],
                'finding':'NO_STORAGE_BYPASS_AFTER_SOURCE_REVIEW'}
            command({'action':'REVIEW_AUDIT','review':review})
            started=time.monotonic();result=command({'action':'HTTP','slot':'REST_CONFIG_PRE'});elapsed=time.monotonic()-started
            self.assertEqual(result['status'],200);self.assertLess(elapsed,30)
            parent_conn.close();server.join(8);self.assertEqual(server.exitcode,0)
            bridge.close_worker(self.f.p);worker.join(5);self.assertEqual(worker.exitcode,0)
            print(json.dumps({'case':'V06_PERSISTENT_CONTROLLER_REAL_SOURCES_FAKE_MCP_TLS',
                              'HTTP_wall_seconds':elapsed,'DEV_calls':0,'private_keys_received_by_controller':False}),flush=True)
            self.f.assert_private(self)
        finally:
            parent_conn.close();child_conn.close()
            for child in (server,worker):
                if child.pid and child.is_alive():child.terminate();child.join(3)


if __name__=='__main__':unittest.main()
