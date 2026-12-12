"""All responses/credentials synthetic. No MCP/DEV/Auth/Storage request."""
from copy import deepcopy
from datetime import timedelta
import io
import json
import os
from pathlib import Path
import socket
import subprocess
import sys
import tempfile
import threading
import unittest
from unittest.mock import patch

import sr2_activation_v2 as v


def fixture(stage):
    import test_sdk_read_runner as old
    return old.synthetic_metadata(stage)


class ActivationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls): cls.checked_package=v.check_package()

    def setUp(self):
        self.temp=tempfile.TemporaryDirectory();self.root=Path(self.temp.name)
        self.p=deepcopy(self.checked_package)
        v.write_new(self.root/'claim.json',{'run_id':self.p['planned_run_id'],'nonce':'synthetic-claim'})
        self.b=v.Broker(self.root,self.p,b'SYNTHETIC_KEY_FOR_LOCAL_TEST_ONLY!')

    def tearDown(self): self.temp.cleanup()

    def accept_project(self,slot='PROJECT_PRE'):
        self.b.request(slot);return self.b.accept(slot,v.PROJECT)

    def accept_meta(self,slot='EXACT34_PRE',modify=lambda x:x):
        self.b.request(slot)
        raw={'sdk_read_metadata':fixture('pre' if slot.endswith('PRE') else 'post')['database'],
             'aliases_match':True,'media_absent':True}
        return self.b.accept(slot,[modify(raw)])

    def ready(self): self.accept_project();return self.accept_meta()

    def test_no_authorization_all_effectful_entries_stop_before_input(self):
        with patch.object(v.sys,'stdin',io.StringIO('DO_NOT_READ')), self.assertRaises(Exception):
            v.permit(self.p)

    def authorization(self):
        clock=v.now()
        return {'kind':'NOURA_SR2V2_FRESH_OWNER_START','run_id':self.p['planned_run_id'],
                'package_sha256':v.digest(v.PACKAGE),'owner_start_approved':True,
                'owner_statement':'SYNTHETIC TEST ONLY, NOT REAL AUTHORIZATION','m2_idle':True,
                'issued_at':(clock-timedelta(minutes=1)).isoformat(),
                'expires_at':(clock+timedelta(minutes=20)).isoformat()}

    def test_expired_start_denies_launch_but_keeps_readonly_postflight_available(self):
        grant=self.authorization()
        with patch.object(v,'read',return_value=grant):self.assertEqual(v.permit(self.p),grant)
        grant.update(issued_at=(v.now()-timedelta(minutes=20)).isoformat(),
                     expires_at=(v.now()-timedelta(minutes=1)).isoformat())
        with patch.object(v,'read',return_value=grant):
            with self.assertRaises(v.Stop):v.permit(self.p)
            self.assertEqual(v.permit(self.p,postflight=True),grant)
        self.assertFalse(v.run_root(self.p).exists())

    def test_start_cannot_mix_other_run_source_or_non_idle_session_scope(self):
        for key,value in [('run_id','00000000-0000-0000-0000-000000000000'),
                          ('package_sha256','0'*64),('m2_idle',False),('owner_start_approved',False)]:
            grant=self.authorization();grant[key]=value
            with self.subTest(key=key),patch.object(v,'read',return_value=grant),self.assertRaises(v.Stop):v.permit(self.p)

    def test_actual_default_check_does_not_create_run_root(self):
        self.assertFalse(v.run_root(self.p).exists())

    def test_old_transitive_dependency_drift_rejected_without_editing_it(self):
        original=v.digest
        target=v.ROOT/'test/runtime/support/progress_r0_runner.dart'
        with patch.object(v,'digest',side_effect=lambda p:'0'*64 if Path(p)==target else original(p)),self.assertRaises(v.Stop):
            v.check_package()

    def test_required_admission_source_cannot_be_removed_from_both_maps(self):
        p=deepcopy(self.p);source='test/runtime/support/progress_sr2_admission_v02.dart'
        p['required_sources'].remove(source);p['source_sha256'].pop(source)
        original=v.read
        with patch.object(v,'read',side_effect=lambda path:p if Path(path)==v.PACKAGE else original(path)),self.assertRaises(v.Stop):
            v.check_package()
        self.assertEqual(v.main(['--check']),0)
        self.assertFalse(v.run_root(self.p).exists())

    def test_new_pin_map_cannot_silently_override_protected_old_source(self):
        p=deepcopy(self.p);name='lib/features/progress/application/progress_controller.dart'
        p['source_sha256'][name]='0'*64
        old_read=v.read;old_digest=v.digest
        with patch.object(v,'read',side_effect=lambda path:p if Path(path)==v.PACKAGE else old_read(path)),patch.object(v,'digest',side_effect=lambda path:'0'*64 if Path(path)==v.ROOT/name else old_digest(path)),self.assertRaises(v.Stop):
            v.check_package()

    def test_admin_envelope_exact22_budget_no_extra_request(self):
        request=self.b.request('PROJECT_PRE')
        self.assertEqual(request['tool'],'get_project')
        self.assertEqual(request['arguments'],{'project_id':v.PROJECT['id']})
        self.assertTrue((self.root/'PROJECT_PRE.dispatched.json').exists())
        with self.assertRaises(Exception):self.b.request('PROJECT_PRE')

    def test_wrong_order_rejected(self):
        for slot in ('EXACT34_PRE','EXACT34_POST','PROJECT_POST'):
            with self.subTest(slot=slot),self.assertRaises(Exception): self.b.request(slot)

    def test_preflight_real_frozen_oracle_accepts_synthetic_exact34(self):
        proof=self.ready();self.assertEqual(self.b.preflight(),proof)
        self.assertTrue(proof['aliases_match']);self.assertTrue(proof['media_absent'])

    def test_metadata_no_health_or_email_password_persisted(self):
        # Reserved SQL contains the two already-approved alias literals;
        # only hashes/booleans may appear in actual response receipts.
        self.ready();content=''.join(p.read_text() for p in self.root.glob('*.reply.json'))
        for text in ('"phases"','"metrics"','"password"','hunganh@example.com'):
            self.assertNotIn(text,content)

    def test_alias_swap_and_media_ddl_block_before_credentials(self):
        for field in ('aliases_match','media_absent'):
            with self.subTest(field=field),tempfile.TemporaryDirectory() as td:
                b=v.Broker(Path(td),self.p,self.b.key)
                v.write_new(b.root/'claim.json',{'run_id':self.p['planned_run_id']})
                b.request('PROJECT_PRE');b.accept('PROJECT_PRE',v.PROJECT);b.request('EXACT34_PRE')
                row={'sdk_read_metadata':fixture('pre')['database'],'aliases_match':True,'media_absent':True};row[field]=False
                with self.assertRaises(v.Stop):b.accept('EXACT34_PRE',[row])
                self.assertTrue((b.root/'unknown.json').exists())

    def test_equal_count_changed_namespace_fails(self):
        self.accept_project()
        def modify(x): x['sdk_read_metadata']['namespace']['phases'][0]['name']='CHANGED';return x
        with self.assertRaises(v.Stop): self.accept_meta(modify=modify)

    def test_changed_schema_and_migrations_fail(self):
        self.accept_project()
        def modify(x): x['sdk_read_metadata']['base']['migrations']=[];return x
        with self.assertRaises(v.Stop):self.accept_meta(modify=modify)

    def test_unknown_project_stops_no_metadata_retry(self):
        self.b.request('PROJECT_PRE')
        with self.assertRaises(v.Stop):self.b.accept('PROJECT_PRE',{**v.PROJECT,'id':'other'})
        with self.assertRaises(Exception):self.b.request('EXACT34_PRE')

    def test_bad_tool_response_not_logged(self):
        self.b.request('PROJECT_PRE')
        with self.assertRaises(v.Stop):self.b.accept('PROJECT_PRE',{'isError':True,'secret':'DO_NOT_LOG'})
        self.assertNotIn('DO_NOT_LOG',''.join(p.read_text() for p in self.root.iterdir()))

    def test_receipt_tamper_and_cross_slot_replay_rejected(self):
        self.accept_project();p=self.root/'PROJECT_PRE.reply.json';obj=v.read(p);obj['body']['project']['id']='other'
        p.write_bytes(v.canonical(obj))
        with self.assertRaises(Exception):self.b.sealed('PROJECT_PRE')

    def test_request_tamper_after_dispatch_rejected(self):
        self.accept_project();p=self.root/'PROJECT_PRE.reserved.json';obj=v.read(p);obj['arguments']['project_id']='other';p.write_bytes(v.canonical(obj))
        with self.assertRaises(Exception):self.b.sealed('PROJECT_PRE')

    def test_claim_tamper_invalidates_receipt(self):
        self.accept_project();(self.root/'claim.json').write_bytes(v.canonical({'run_id':'other'}))
        with self.assertRaises(Exception):self.b.sealed('PROJECT_PRE')

    def test_expired_preflight_cannot_prompt(self):
        self.ready()
        with patch.object(v,'now',return_value=v.now()+timedelta(minutes=6)),self.assertRaises(Exception):self.b.preflight()

    def test_postflight_after_unknown_child_is_allowed_read_only(self):
        self.ready();v.write_new(self.root/'launcher-status.json',{'child_exit':-1})
        self.accept_meta('EXACT34_POST');self.accept_project('PROJECT_POST')
        self.assertEqual(self.b.sealed('PROJECT_POST')['project'],v.PROJECT)

    def test_credential_aliases_password_spaces_preserved(self):
        values=iter(['sb_publishable_synthetic','hunganh@example.com',' pass A ', 'dev-b@example.test',' pass B '])
        result=v.credentials(lambda _:next(values),True)
        self.assertEqual(result['A']['password'],' pass A ');self.assertEqual(result['B']['password'],' pass B ')

    def test_noninteractive_input_never_calls_reader(self):
        def forbidden(_):self.fail('reader called')
        with self.assertRaises(v.Stop):v.credentials(forbidden,False)

    def test_input_failure_still_records_launcher_for_readonly_postflight(self):
        self.ready()
        with patch.object(v,'permit'),patch.object(v.Broker,'open',return_value=self.b),patch.object(v,'credentials',side_effect=v.Stop()):
            result=v.launch(self.p)
        self.assertEqual(result['child_exit'],-1)
        self.assertTrue(v.read(self.root/'launcher-status.json')['admin_postflight_required'])
        self.assertEqual(self.b.request('EXACT34_POST')['tool'],'execute_sql')

    def test_job_or_child_setup_failure_never_loses_launcher_receipt(self):
        self.ready()
        with patch.object(v,'permit'),patch.object(v,'check_package',return_value=self.p),patch.object(v.Broker,'open',return_value=self.b),patch.object(v,'credentials',return_value={'A':{'password':'SYNTHETIC_ONLY'}}),patch.object(v,'_launch_child',side_effect=v.Stop()):
            result=v.launch(self.p)
        self.assertEqual(result['child_exit'],-1)
        self.assertTrue((self.root/'launcher-status.json').exists())
        self.assertNotIn('SYNTHETIC_ONLY',''.join(p.read_text() for p in self.root.iterdir()))

    def test_swapped_credentials_rejected_locally_no_auth(self):
        values=iter(['sb_publishable_synthetic','dev-b@example.test','A'])
        with self.assertRaises(v.Stop):v.credentials(lambda _:next(values),True)

    def test_private_server_keys_not_accepted(self):
        with self.assertRaises(v.Stop):v.credentials(lambda _:'sb_secret_not_a_client_key',True)

    def test_frames_bounds_duplicates_and_truncation(self):
        for raw in (b'\x00\x01\x00\x00',b'\x00\x00\x00\x05{}'):
            a,b=socket.socketpair()
            try:
                a.sendall(raw);a.shutdown(socket.SHUT_WR)
                with self.assertRaises(v.Stop):v.receive_frame(b)
            finally:a.close();b.close()
        with self.assertRaises(v.Stop):v.decode(b'{"x":1,"x":2}')

    def test_frame_roundtrip(self):
        a,b=socket.socketpair()
        try:
            v.send_frame(a,{'synthetic':'private'});self.assertEqual(v.receive_frame(b),{'synthetic':'private'})
        finally:a.close();b.close()

    def test_process_ancestry_not_self_reported(self):
        self.assertTrue(v.descendant(3,1,{3:2,2:1}));self.assertFalse(v.descendant(1,1,{1:0}))
        self.assertFalse(v.descendant(3,1,{3:2,2:3}))

    def completed_child(self):
        self.ready();v.write_new(self.root/'launcher-status.json',{'child_exit':0})
        self.accept_meta('EXACT34_POST');self.accept_project('PROJECT_POST')
        _,plan=v.frozen.check();steps=plan[2:20]
        states={'PROJECT_PRE':'VERIFIED_BROKER_ADMIN','EXACT34_PRE':'VERIFIED_BROKER_ADMIN'}
        events=[]
        for slot in states:events.append({'slot':slot,'state':states[slot]})
        for step in steps:
            states[step['id']]='VERIFIED'
            for name in ('RESERVED_BEFORE_SOCKET','DISPATCHED_ONCE','HTTP_OBSERVED_UNVERIFIED','VERIFIED'):
                events.append({'slot':step['id'],'state':name,**({'http_status':step['expected']} if name=='HTTP_OBSERVED_UNVERIFIED' else {})})
        directory=self.root/'sdk-journal';directory.mkdir()
        for i,event in enumerate(events):v.write_new(directory/(str(i).zfill(3)+'.json'),{**event,'seq':i,'evidence':'PREPARED_BROKER_BOUND_SDK'})
        result={'run_id':self.p['planned_run_id'],'status':'AWAITING_ADMIN_POSTFLIGHT','evidence_kind':'LIVE_SDK_READ_HTTP',
          'cases':{f'SR{i:02}':'PASS' for i in range(1,9)},'request_trace':[
          {'request_id':s['id'],'actor':s['actor'],'http_status':s['expected'],'binding':'VERIFIED'} for s in steps],
          'cleanup':{'A':'LOCAL_REQUEST_ACCEPTED_NOT_REVOKE_PROOF','B':'LOCAL_REQUEST_ACCEPTED_NOT_REVOKE_PROOF'},
          'journal':{'states':states},'flutter_write_gate':False,'pending_writes':0,'storage_operations':0,'old_expired_attempt_retired':False}
        v.write_new(self.root/'child-result.json',result)

    def test_synthetic_finalizer_fixture_requires_all22_and_is_write_once(self):
        self.completed_child();result=v.finalize(self.b)
        self.assertEqual(result['status'],'PASS_SDK8_EXACT34')
        with self.assertRaises(Exception):v.finalize(self.b)

    def test_finalizer_rejects_child_failure_despite_good_postflight(self):
        self.completed_child();(self.root/'launcher-status.json').write_bytes(v.canonical({'child_exit':1}))
        with self.assertRaises(v.Stop):v.finalize(self.b)

    def test_finalizer_rejects_missing_or_altered_journal_event(self):
        self.completed_child();(self.root/'sdk-journal/006.json').unlink()
        with self.assertRaises(v.Stop):v.finalize(self.b)

    def test_all_effectful_cli_commands_deny_before_prompt_or_root_without_start(self):
        for args in (['--begin'],['--launch'],['--credential-feed'],['--admin-request','PROJECT_PRE']):
            with self.subTest(args=args),patch.object(v,'check_package',return_value=self.p),patch.object(v.getpass,'getpass',side_effect=AssertionError('must not prompt')):
                self.assertEqual(v.main(args),2)
        self.assertFalse(v.run_root(self.p).exists())

    @unittest.skipUnless(os.name=='nt','Windows-only local native adapter')
    def test_actual_windows_dpapi_roundtrip(self):
        plain=b'SYNTHETIC_LOCAL_SEAL_KEY_ONLY';encrypted=v.dpapi(plain,True)
        self.assertNotIn(plain,encrypted);self.assertEqual(v.dpapi(encrypted,False),plain)

    @unittest.skipUnless(os.name=='nt','Windows-only local native adapter')
    def test_actual_windows_peer_pid_and_parent_snapshot(self):
        with socket.socket() as server:
            server.bind(('127.0.0.1',0));server.listen(1)
            with socket.create_connection(server.getsockname()) as client:
                conn,peer=server.accept()
                with conn:self.assertEqual(v.peer_pid(peer[1],server.getsockname()[1]),os.getpid())
        self.assertIn(os.getpid(),v.process_parents())

    @unittest.skipUnless(os.name=='nt','Windows-only local native adapter')
    def test_actual_windows_owned_job_terminates_synthetic_child(self):
        child=subprocess.Popen([sys.executable,'-c','import time;time.sleep(90)'],creationflags=subprocess.CREATE_NO_WINDOW)
        job=v.OwnedJob()
        try:
            job.assign(child.pid);self.assertTrue(job.contains(child.pid))
            job.close();self.assertIsNotNone(child.wait(timeout=5))
        finally:
            if child.poll() is None:child.kill();child.wait(timeout=5)


if __name__=='__main__':unittest.main()
