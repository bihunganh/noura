"""Synthetic sealed HTTP callback/recorder regressions, no hosted operations."""
from copy import deepcopy
from datetime import timedelta
import json
import tempfile
import socket
import threading
from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer
import unittest
from unittest.mock import patch

import d1_deployment_v05 as d
from test_d1_deployment_v05 import Model, http_result

SECRET='SYNTHETIC_RAW_SECRET_HEADER_BODY_EXCEPTION_DO_NOT_KEEP'


class Tests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):cls.package=d.check_package();d.baseline.reader()
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory();self.m=Model(self.package,self.tmp.name);self.b=self.m.b
        self.m.through('AUDIT_PRE')
    def tearDown(self):self.tmp.cleanup()

    def reserve(self,slot='REST_CONFIG_PRE'):
        with patch.object(d,'permit',return_value={}):return self.b.request(slot)

    def packet(self,slot='REST_CONFIG_PRE',**kwargs):
        return self.b.make_http_outcome(slot,d.diagnostic.simulate(slot,d.diagnostic.FakeCase(**kwargs)))

    def assert_private(self):
        for path in self.b.root.glob('*.json'):self.assertNotIn(SECRET,path.read_text())

    def test_403_sealed_diagnostic_survives_stop_and_negative_postflight(self):
        self.reserve();packet=self.packet(status=403,body=SECRET.encode())
        with self.assertRaises(Exception):self.b.accept_http_outcome('REST_CONFIG_PRE',packet)
        record=self.b.http_record('REST_CONFIG_PRE')
        self.assertEqual(record['packet']['body']['result']['diagnostic']['code'],'HTTP_FORBIDDEN')
        self.assertEqual(record['evaluation'],'TRANSPORT_REJECTED');self.assertTrue(self.b.stopped())
        with self.assertRaises(Exception):self.b.request('STORAGE_CONFIG_PRE')
        with self.assertRaises(Exception):self.b.request('APPLY_DENY')
        result=self.m.post_no_keys();self.assertFalse(result['deployment_pass'])
        self.assertEqual(result['http_evaluations']['REST_CONFIG_PRE'],'TRANSPORT_REJECTED');self.assert_private()

    def test_200_missing_field_is_payload_failure_not_network_or_key_diagnosis(self):
        self.reserve();packet=self.packet(body=json.dumps({'jwt_secret':SECRET}).encode())
        with self.assertRaises(Exception):self.b.accept_http_outcome('REST_CONFIG_PRE',packet)
        o=self.b.http_record('REST_CONFIG_PRE')['packet']['body']['result']['diagnostic']
        self.assertEqual((o['status'],o['phase'],o['code'],o['field']),(200,'PAYLOAD','FIELD_MISSING','db_schema'))
        self.assert_private()

    def test_transport_stages_survive_sealed_boundary_without_error_text(self):
        for phase,code in [('CONNECT','DNS_FAILURE'),('CONNECT','TLS_CERTIFICATE_FAILURE'),('BODY','TIMEOUT'),('RESPONSE','HTTP_PROTOCOL_FAILURE')]:
            result=d.diagnostic.simulate('REST_CONFIG_PRE',d.diagnostic.FakeCase(fault_phase=phase,fault=code))
            self.assertEqual((result['diagnostic']['phase'],result['diagnostic']['code']),(phase,code))
            self.assertIsNone(result['summary'])

    def test_raw_summary_cannot_bypass_diagnostic_receipt_even_with_private_flag(self):
        self.reserve();summary=http_result('REST_CONFIG_PRE')['summary']
        with self.assertRaises(Exception):self.b.accept('REST_CONFIG_PRE',summary)
        with self.assertRaises(Exception):self.b.accept('REST_CONFIG_PRE',summary,_trusted_http=True)
        self.assertFalse((self.b.root/'REST_CONFIG_PRE.reply.json').exists())

    def test_bad_seal_creates_channel_failure_without_fake_HTTP_status_or_raw_hash(self):
        self.reserve();packet=self.packet();packet['seal']='0'*64
        packet['body']['untrusted_raw_error']=SECRET
        with self.assertRaises(Exception):self.b.accept_http_outcome('REST_CONFIG_PRE',packet)
        r=self.b.http_record('REST_CONFIG_PRE');self.assertIsNone(r['packet'])
        self.assertEqual(r['evaluation'],'CHANNEL_MISSING_OR_INVALID')
        self.assertIsNone(d.read(self.b.root/'REST_CONFIG_PRE.rejected.json')['body']['raw_reply_sha256'])
        self.assert_private()

    def test_resealed_context_changes_are_rejected_before_diagnostic_persistence(self):
        self.reserve();original=self.packet()
        for field,value in [('run_id','other'),('slot','REST_CONFIG_POST'),('claim_sha256','0'*64),
            ('package_sha256','0'*64),('request_sha256','0'*64),('request_nonce','0'*32)]:
            packet=deepcopy(original);packet['body'][field]=value;packet=self.b.seal(packet['body'])
            with self.assertRaises(Exception):self.b._packet('REST_CONFIG_PRE',packet)
        self.assertFalse((self.b.root/'REST_CONFIG_PRE.http-outcome.json').exists())

    def test_independent_requests_have_different_nonce_even_in_identical_synthetic_claims(self):
        self.reserve();packet=self.packet()
        with tempfile.TemporaryDirectory() as second:
            other=Model(self.package,second);other.through('AUDIT_PRE')
            with patch.object(d,'permit',return_value={}):other.b.request('REST_CONFIG_PRE')
            self.assertNotEqual(self.b.http_context('REST_CONFIG_PRE')['request_nonce'],other.b.http_context('REST_CONFIG_PRE')['request_nonce'])
            with self.assertRaises(Exception):other.b.accept_http_outcome('REST_CONFIG_PRE',packet)
            self.assertIsNone(other.b.http_record('REST_CONFIG_PRE')['packet'])

    def test_stale_or_future_outcome_not_accepted_as_fresh_config(self):
        self.reserve();packet=self.packet()
        for offset in (-360,60):
            body=deepcopy(packet['body']);body['observed_at']=(d.now()+timedelta(seconds=offset)).isoformat()
            with self.assertRaises(Exception):self.b._packet('REST_CONFIG_PRE',self.b.seal(body),freshness=True)

    def test_live_receiver_rejects_synthetic_provenance(self):
        self.reserve();packet=self.packet()
        production=d.Broker(self.b.root,self.m.p,self.b.key)
        with self.assertRaises(Exception):production.accept_http_outcome('REST_CONFIG_PRE',packet)
        self.assertIsNone(production.http_record('REST_CONFIG_PRE')['packet'])

    def test_test_source_is_not_selectable_on_production_root_or_real_key(self):
        with self.assertRaises(Exception):d.Broker(d.root_for(self.package),self.package,b'SYNTHETIC_D1V03_LOCAL_SEAL_ONLY___',_test_source='SIMULATED')
        with self.assertRaises(Exception):d.Broker(self.b.root,self.m.p,b'not-a-test-key',_test_source='SIMULATED')

    def test_permission_flips_extra_fields_and_secret_summary_do_not_persist(self):
        self.reserve();packet=self.packet()
        variants=[]
        for field in ('live_allowed','mutation_permitted','runtime_gate','raw_retained','retry_allowed'):
            body=deepcopy(packet['body']);body['result']['diagnostic'][field]=True;variants.append(body)
        body=deepcopy(packet['body']);body['result']['summary']['raw_body']=SECRET;variants.append(body)
        body=deepcopy(packet['body']);body['result']['diagnostic']['raw_header']=SECRET;variants.append(body)
        for body in variants:
            with self.assertRaises(Exception):self.b._packet('REST_CONFIG_PRE',self.b.seal(body))
        self.assert_private()

    def test_successful_transport_without_PRE_baseline_stays_unresolved_and_keeps_diagnostic(self):
        self.reserve();packet=self.packet(status=403)
        with self.assertRaises(Exception):self.b.accept_http_outcome('REST_CONFIG_PRE',packet)
        self.reserve('REST_CONFIG_POST');result=http_result('REST_CONFIG_POST')
        with self.assertRaises(Exception):self.b.accept_http_outcome('REST_CONFIG_POST',self.b.make_http_outcome('REST_CONFIG_POST',result))
        r=self.b.http_record('REST_CONFIG_POST');self.assertTrue(r['packet']['body']['result']['diagnostic']['accepted'])
        self.assertEqual(r['evaluation'],'NO_PRE_BASELINE');self.assertFalse((self.b.root/'REST_CONFIG_POST.reply.json').exists())
        self.assertFalse(self.m.post_no_keys()['deployment_pass'])

    def test_changed_config_with_HTTP200_is_PARITY_MISMATCH_not_PASS(self):
        self.m.step('REST_CONFIG_PRE');self.reserve('REST_CONFIG_POST')
        result=d.diagnostic.simulate('REST_CONFIG_POST',d.diagnostic.FakeCase(body=json.dumps({'db_schema':'public,noura_progress_api','db_extra_search_path':'public,extensions','jwt_secret':SECRET}).encode()))
        with self.assertRaises(Exception):self.b.accept_http_outcome('REST_CONFIG_POST',self.b.make_http_outcome('REST_CONFIG_POST',result))
        self.assertEqual(self.b.http_record('REST_CONFIG_POST')['evaluation'],'PARITY_MISMATCH');self.assert_private()

    def test_missing_IPC_outcome_has_bound_channel_record_only(self):
        self.reserve();self.b.reject('REST_CONFIG_PRE')
        r=self.b.http_record('REST_CONFIG_PRE');self.assertIsNone(r['packet'])
        self.assertEqual(r['evaluation'],'CHANNEL_MISSING_OR_INVALID');self.assertFalse(self.m.post_no_keys()['deployment_pass'])

    def test_replay_after_accepted_reply_leaves_existing_records_unchanged(self):
        self.m.step('REST_CONFIG_PRE');packet=d.read(self.b.root/'REST_CONFIG_PRE.http-outcome.json')
        before={x.name:d.digest(x) for x in self.b.root.iterdir()}
        with self.assertRaises(Exception):self.b.accept_http_outcome('REST_CONFIG_PRE',packet)
        self.assertEqual(before,{x.name:d.digest(x) for x in self.b.root.iterdir()})

    def test_crash_between_outcome_and_evaluation_cannot_finalize_success(self):
        self.reserve();packet=self.packet();d.write(self.b.root/'REST_CONFIG_PRE.http-outcome.json',packet)
        r=self.m.post_no_keys();self.assertFalse(r['deployment_pass'])
        self.assertIsNone(r['http_evaluations']['REST_CONFIG_PRE'])

    def test_early_finalize_is_side_effect_free_while_HTTP_pending(self):
        self.reserve();before={x.name:d.digest(x) for x in self.b.root.iterdir()}
        with self.assertRaises(Exception):self.b.finalize()
        self.assertEqual(before,{x.name:d.digest(x) for x in self.b.root.iterdir()})

    def test_sidecar_tamper_blocks_finalization_and_does_not_reseal_it(self):
        self.m.step('REST_CONFIG_PRE');path=self.b.root/'REST_CONFIG_PRE.http-evaluation.json'
        obj=d.read(path);obj['body']['code']='PARITY_MISMATCH';path.write_bytes(d.canonical(obj))
        with self.assertRaises(Exception):self.b.http_record('REST_CONFIG_PRE')

    def test_missing_diagnostic_after_acceptance_blocks_SQL_admission(self):
        for slot in d.SLOTS[3:d.SLOTS.index('AUDIT_READY')+1]:self.m.step(slot)
        (self.b.root/'REST_CONFIG_PRE.http-outcome.json').unlink()
        with patch.object(d,'permit',return_value={}):
            with self.assertRaises(Exception):self.b.request('APPLY_DENY')
        self.assertFalse((self.b.root/'APPLY_DENY.dispatched.json').exists())

    def test_oversized_or_malformed_envelope_has_no_raw_diagnostic_fallback(self):
        self.reserve();packet=self.packet();packet['body']['untrusted']=SECRET*5000
        with self.assertRaises(Exception):self.b.accept_http_outcome('REST_CONFIG_PRE',packet)
        self.assertIsNone(self.b.http_record('REST_CONFIG_PRE')['packet']);self.assert_private()

    def test_v02_bucket_create_payload_success_does_not_grant_mutation(self):
        result=d.diagnostic.simulate('BUCKET_CREATE',d.diagnostic.FakeCase(body=b'{"name":"progress-private"}'))
        self.assertTrue(result['diagnostic']['accepted'])
        self.assertFalse(result['diagnostic']['mutation_permitted'])
        with self.assertRaises(Exception):self.b.request('BUCKET_CREATE')

    def test_v02_close_failure_discards_summary(self):
        result=d.diagnostic.simulate('REST_CONFIG_PRE',d.diagnostic.FakeCase(close_fails=True))
        self.assertEqual(result['diagnostic']['code'],'CLOSE_FAILURE');self.assertIsNone(result['summary'])

    def test_v02_rejects_status_code_or_phase_contradictions(self):
        result=d.diagnostic.simulate('REST_CONFIG_PRE',d.diagnostic.FakeCase(status=403))
        for change in ({'status':200},{'phase':'PAYLOAD'},{'code':'HTTP_UNAUTHORIZED'},
                       {'code':'HTTP_REDIRECT'},{'code':'HTTP_SERVER_ERROR'}):
            value=deepcopy(result['diagnostic']);value.update(change)
            with self.assertRaises(d.diagnostic.SafeError):d.diagnostic.encode(value)

    def test_worker_request_rejects_wrong_peer_PID_or_context_before_HTTP(self):
        self.reserve();body={**self.b.http_context('REST_CONFIG_PRE'),'pid':1234}
        msg=self.b.seal(body)
        with self.assertRaises(Exception):self.b.verify_http_request(msg,4321)
        body['request_nonce']='0'*32
        with self.assertRaises(Exception):self.b.verify_http_request(self.b.seal(body),1234)
        self.assertFalse((self.b.root/'REST_CONFIG_PRE.https-sent.json').exists())

    def test_real_loopback_IPC_HTTP_recorder_roundtrip_success_and_403(self):
        for status in (200,403):
            with self.subTest(status=status),tempfile.TemporaryDirectory() as folder:
                m=Model(self.package,folder);m.through('AUDIT_PRE')
                b=d.Broker(m.b.root,m.p,m.b.key,_test_source='NUMERIC_LOOPBACK')
                seen=[];errors=[]
                class Handler(BaseHTTPRequestHandler):
                    def log_message(self,*_):pass
                    def do_GET(self):
                        seen.append((self.path,self.headers['Authorization']))
                        self.send_response(status);self.send_header('Content-Type','application/json');self.end_headers()
                        self.wfile.write(json.dumps({'db_schema':'public','db_extra_search_path':'extensions','jwt_secret':SECRET}).encode())
                server=ThreadingHTTPServer(('127.0.0.1',0),Handler)
                http_thread=threading.Thread(target=server.serve_forever,daemon=True);http_thread.start()
                listener=socket.socket();listener.bind(('127.0.0.1',0));listener.listen(1);listener.settimeout(5)
                port=listener.getsockname()[1];d.write(b.root/'worker-endpoint.json',{'port':port})
                def local_worker():
                    try:
                        conn,peer=listener.accept()
                        with conn:
                            conn.settimeout(5);msg=d.s.receive_frame(conn)
                            slot=b.verify_http_request(msg,d.s.peer_pid(peer[1],port))
                            transport=d.wire.Wire({'management':'sbp_SYNTHETIC','storage':'sb_secret_SYNTHETIC'},test_origin='http://127.0.0.1:'+str(server.server_port))
                            try:d.s.send_frame(conn,b.make_http_outcome(slot,transport.dispatch(slot)))
                            finally:transport.clear()
                    except Exception:errors.append('LOCAL_TEST_WORKER_FAILED')
                ipc_thread=threading.Thread(target=local_worker,daemon=True);ipc_thread.start()
                try:
                    # Transport/recorder seam only. Private-input RPC is exercised by
                    # test_d1_private_input_v02 using the real new worker entrypoint.
                    def roundtrip():
                        slot='REST_CONFIG_PRE';b.request(slot)
                        body={**b.http_context(slot),'pid':__import__('os').getpid()}
                        with socket.create_connection(('127.0.0.1',port),timeout=5) as conn:
                            conn.settimeout(5);d.s.send_frame(conn,b.seal(body));packet=d.s.receive_frame(conn)
                        return b.accept_http_outcome(slot,packet)
                    with patch.object(d,'permit',return_value={}):
                        if status==200:self.assertEqual(roundtrip()['status'],200)
                        else:
                            with self.assertRaises(Exception):roundtrip()
                    ipc_thread.join(5);self.assertFalse(ipc_thread.is_alive());self.assertEqual(errors,[])
                    record=b.http_record('REST_CONFIG_PRE')
                    self.assertEqual(record['evaluation'],'ACCEPTED' if status==200 else 'TRANSPORT_REJECTED')
                    self.assertEqual(record['packet']['body']['result']['diagnostic']['source'],'NUMERIC_LOOPBACK')
                    self.assertEqual(len(seen),1);self.assertEqual(seen[0][1],'Bearer sbp_SYNTHETIC')
                    for file in b.root.glob('*.json'):self.assertNotIn(SECRET,file.read_text())
                finally:
                    listener.close();server.shutdown();server.server_close();http_thread.join(5);ipc_thread.join(5)


if __name__=='__main__':unittest.main()
