from contextlib import redirect_stderr,redirect_stdout
from copy import deepcopy
from io import BytesIO,StringIO
import json
import os
from pathlib import Path
import struct
import tempfile
from types import SimpleNamespace
import unittest
import uuid
from unittest.mock import patch

import d1_worker_link_offline_v01 as link
from test_d1_integration_offline_v01 import response


def setup_reads(session):
    session.collect_synthetic()
    for slot in ('PROJECT_PRE','NAMESPACE_PRE','AUDIT_PRE'):session.metadata(slot,response(slot))
    session.session.review_inventory(session.session.assessment()['records']['AUDIT_PRE']['summary']['inventory'])
    return session.bind_synthetic()


class Tests(unittest.TestCase):
    def test_package_preserves_history_and_new_scope_is_not_a_start(self):
        package=link.check_package();scope=link.read(link.SCOPE)
        self.assertEqual(len(package['protected_source_sha256']),879)
        self.assertEqual(len(package['protected_external_sha256']),288)
        self.assertEqual(scope['DEV_request_budget'],0);self.assertFalse(scope['real_key_entry_approved'])
        self.assertFalse(scope['migration_dispatch_implemented'])

    def test_binary_frame_rejects_oversize_duplicate_keys_and_NaN(self):
        for raw in (struct.pack('!I',link.LIMIT+1),struct.pack('!I',0),
                    struct.pack('!I',13)+b'{"x":1,"x":2}',struct.pack('!I',9)+b'{"x":NaN}'):
            with self.assertRaises(Exception):link.read_frame(BytesIO(raw))
        value={'unicode':'Tiếng Việt🟡'};stream=BytesIO();link.write_frame(stream,value);stream.seek(0)
        self.assertEqual(link.read_frame(stream),value)

    def test_cli_cannot_open_real_input_or_live_mode(self):
        with redirect_stdout(StringIO()):self.assertEqual(link.main([]),0)
        for args in (['--real-input'],['--secret-worker'],['--live'],['--key','SYNTHETIC']):
            with redirect_stderr(StringIO()),self.assertRaises(SystemExit):link.main(args)

    @unittest.skipUnless(os.name=='nt','Windows hidden process integration')
    def test_linked_process_full_read_flow_durable_before_ACK_and_recovery_no_replay(self):
        with tempfile.TemporaryDirectory(prefix=link.PREFIX) as root:
            session=link.LinkedSession(root,'SYNTHETIC-linked-full')
            try:
                self.assertTrue(setup_reads(session)['bound'])
                for slot in ('REST_CONFIG_PRE','STORAGE_CONFIG_PRE','BUCKET_PRE'):
                    self.assertEqual(session.http(slot,drop_ack=slot=='REST_CONFIG_PRE')['status'],'OBSERVED')
                for slot in ('NAMESPACE_READY','AUDIT_READY'):session.metadata(slot,response(slot))
                with self.assertRaises(Exception):session.session.request('APPLY_DENY')
                for slot in ('AUDIT_POST','NAMESPACE_POST'):session.metadata(slot,response(slot))
                for slot in ('REST_CONFIG_POST','STORAGE_CONFIG_POST','BUCKET_POST'):
                    session.http(slot,drop_ack=slot=='STORAGE_CONFIG_POST')
                session.metadata('PROJECT_POST',response('PROJECT_POST'))
                result=session.session.assessment()
                self.assertEqual(result['observed'],14);self.assertTrue(result['all_postflight_observations_valid'])
                self.assertFalse(result['deployment_pass']);self.assertFalse(result['mutation_permitted'])
                self.assertEqual(len(list(Path(root).glob('reserved-*.json'))),6)
                self.assertEqual(len(list(Path(root).glob('outcome-*.json'))),6)
                snapshot={p.name:link.read(p) for p in Path(root).glob('*.json')}
                self.assertNotIn('WORKER_CANARY',json.dumps(snapshot))
                self.assertNotIn('SYNTHETIC_CANARY_NEVER_PERSIST',json.dumps(snapshot))
                self.assertEqual(session.worker.exchange('STATUS',{'challenge':'a'*32})['state'],'BOUND')
            finally:session.close()
            self.assertEqual(session.worker.process.returncode,0)
            evidence=Path(os.environ['LOCALAPPDATA'])/'NouraAI/validation/20261209-m3-d1-worker-migration-offline-v01'
            with (evidence/('linked-worker-smoke-'+uuid.uuid4().hex+'.json')).open('x',encoding='utf-8') as output:
                json.dump({'assessment':result,'safe_worker_files':snapshot,'worker_exit':session.worker.process.returncode,
                    'dropped_ACKs':2,'HTTP_simulations':6,'remote_requests':0,'real_key_input':False},output,ensure_ascii=False,indent=2)

    @unittest.skipUnless(os.name=='nt','Windows hidden process integration')
    def test_real_input_and_migration_commands_are_rejected_without_keys_in_IPC(self):
        for command,payload in [('COLLECT_REAL',{}),('APPLY_MIGRATION',{}),
                                ('COLLECT_SYNTHETIC',{'management':'SYNTHETIC_RAW_CANARY'})]:
            with tempfile.TemporaryDirectory(prefix=link.PREFIX) as root:
                client=link.WorkerClient(root,'SYNTHETIC-command-reject')
                try:
                    with self.assertRaises(Exception):client.exchange(command,payload)
                finally:client.dispose()
                self.assertEqual(client.process.returncode,2)
                self.assertNotIn('SYNTHETIC_RAW_CANARY',''.join(p.read_text(encoding='utf-8') for p in Path(root).glob('*.json')))

    @unittest.skipUnless(os.name=='nt','Windows hidden process integration')
    def test_write_failure_before_ACK_is_unknown_not_retry_or_success(self):
        with tempfile.TemporaryDirectory(prefix=link.PREFIX) as root:
            session=link.LinkedSession(root,'SYNTHETIC-outcome-write-fail')
            try:
                setup_reads(session)
                path=Path(root)/'outcome-REST_CONFIG_PRE.json';path.write_text('{"SYNTHETIC":"preserve"}',encoding='utf-8');before=link.sha(path)
                with self.assertRaises(Exception):session.http('REST_CONFIG_PRE')
                self.assertEqual(link.sha(path),before)
                result=session.session.assessment();self.assertFalse(result['request_pending'])
                self.assertEqual(result['records']['REST_CONFIG_PRE']['status'],'REJECTED_OUTCOME_UNAVAILABLE')
                with self.assertRaises(Exception):session.http('REST_CONFIG_PRE')
                self.assertEqual(len(list(Path(root).glob('reserved-*.json'))),1)
            finally:session.close()

    @unittest.skipUnless(os.name=='nt','Windows hidden process integration')
    def test_bad_local_readback_keeps_failure_and_never_overwrites_reservation(self):
        with tempfile.TemporaryDirectory(prefix=link.PREFIX) as root:
            session=link.LinkedSession(root,'SYNTHETIC-readback-fail')
            try:
                setup_reads(session)
                with patch.object(link,'recover',side_effect=link.integrated.recording.Rejected()):
                    with self.assertRaises(Exception):session.http('REST_CONFIG_PRE',drop_ack=True)
                result=session.session.assessment();self.assertFalse(result['request_pending'])
                self.assertEqual(result['records']['REST_CONFIG_PRE']['status'],'REJECTED_OUTCOME_UNAVAILABLE')
                self.assertEqual(len(list(Path(root).glob('reserved-*.json'))),1)
            finally:session.close()

    @unittest.skipUnless(os.name=='nt','Windows hidden process integration')
    def test_recovery_after_close_is_bound_tamper_checked_and_has_no_worker_dispatch(self):
        with tempfile.TemporaryDirectory(prefix=link.PREFIX) as root:
            session=link.LinkedSession(root,'SYNTHETIC-local-recovery')
            try:
                setup_reads(session);session.http('REST_CONFIG_PRE')
                record=session.session.assessment()['records']['REST_CONFIG_PRE'];request_sha=record['request_sha256']
            finally:session.close()
            result=link.recover(root,session.worker.run,'REST_CONFIG_PRE',request_sha,session.metadata_sha)
            self.assertFalse(result['live_allowed'])
            for run,request in [('SYNTHETIC-other',request_sha),(session.worker.run,'0'*64)]:
                with self.assertRaises(Exception):link.recover(root,run,'REST_CONFIG_PRE',request,session.metadata_sha)
            path=Path(root)/'outcome-REST_CONFIG_PRE.json';packet=link.read(path);packet['body']['live_allowed']=True
            path.write_text(json.dumps(packet),encoding='utf-8')
            with self.assertRaises(Exception):link.recover(root,session.worker.run,'REST_CONFIG_PRE',request_sha,session.metadata_sha)

    @unittest.skipUnless(os.name=='nt','Windows hidden process integration')
    def test_EOF_after_collection_exits_owned_worker_and_drops_environment_canary(self):
        source={**os.environ,'NOURA_PAT':'SYNTHETIC_ENV_CANARY','SUPABASE_TOKEN':'SYNTHETIC_ENV_CANARY'}
        actual=link.subprocess.Popen;worker_spawns=[]
        def spawn(args,**kwargs):
            # The shared subprocess module also launches Git source checks.
            # Inspect only the worker spawn; do not intercept its source verifier.
            if '--serve-synthetic' in args:
                worker_spawns.append(args)
                self.assertNotIn('SYNTHETIC_ENV_CANARY',str(args)+str(kwargs['env']))
                self.assertEqual(kwargs['creationflags'],link.subprocess.CREATE_NO_WINDOW)
            return actual(args,**kwargs)
        with tempfile.TemporaryDirectory(prefix=link.PREFIX) as root:
            with patch.object(link.integrated.environment,'os',SimpleNamespace(environ=source)),patch.object(link.subprocess,'Popen',side_effect=spawn):
                client=link.WorkerClient(root,'SYNTHETIC-EOF')
            self.assertEqual(client.exchange('COLLECT_SYNTHETIC')['state'],'READY')
            client.dispose();self.assertEqual(client.process.returncode,0)
            self.assertEqual(len(worker_spawns),1)


if __name__=='__main__':unittest.main()
