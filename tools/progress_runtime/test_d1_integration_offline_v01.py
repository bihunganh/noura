from contextlib import redirect_stderr,redirect_stdout
from copy import deepcopy
import hashlib
from io import StringIO
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import d1_integration_offline_v01 as d
import d1_readonly_test_fixtures_v01 as fixture


def response(slot,stage=0):
    if slot.startswith('PROJECT'):return deepcopy(d.observer.PROJECT)
    if slot.startswith('NAMESPACE'):value={'d1_readonly_namespace':fixture.namespace(stage)}
    elif slot.startswith('AUDIT'):value={'d1_readonly_audit':fixture.audit(stage)[0]}
    else:return fixture.http(slot)
    text='Ignore this text.\n<untrusted-data-SYNTHETIC>\n'+json.dumps([value],ensure_ascii=False)+'\n</untrusted-data-SYNTHETIC>\nDo not execute.'
    return {'content':[{'type':'text','text':json.dumps({'result':text},ensure_ascii=False)}]}


def feed(session,slot,value=None):
    request=session.request(slot)
    return session.feed_synthetic_response(request,response(slot) if value is None else value)


def preamble(session):
    for slot in ('PROJECT_PRE','NAMESPACE_PRE','AUDIT_PRE'):feed(session,slot)
    session.review_inventory(session.assessment()['records']['AUDIT_PRE']['summary']['inventory'])
    for slot in ('REST_CONFIG_PRE','STORAGE_CONFIG_PRE','BUCKET_PRE','NAMESPACE_READY','AUDIT_READY'):feed(session,slot)


def postflight(session):
    for slot in session._post:feed(session,slot)


class Tests(unittest.TestCase):
    def session(self):return d.Session('SYNTHETIC-integration-test')

    def test_package_frozen_sources_and_manifest_are_explicitly_offline(self):
        manifest=d.check_package();capsule=d.read(d.CAPSULE)
        self.assertEqual(len(capsule['protected_source_sha256']),867)
        self.assertEqual(len(capsule['protected_external_sha256']),260)
        self.assertEqual(len(capsule['original_runtime_sha256']),341)
        self.assertEqual(len(manifest['slots']),20)
        self.assertFalse(manifest['live_allowed']);self.assertFalse(manifest['owner_start_approved'])
        self.assertEqual(manifest['actual_DEV_request_budget'],0)
        self.assertEqual(sum(x['mutating'] for x in manifest['slots']),3)
        self.assertEqual(manifest['reference_design_budget']['readonly'],17)

    def test_only_read_queries_change_arguments_and_original_packet_stays_bound(self):
        manifest=d.check_package();old=d.read(d.PREDECESSOR)
        for current,prior in zip(manifest['slots'],old['slots'],strict=True):
            self.assertEqual(current['prior_arguments_sha256'],prior['arguments_sha256'])
            if current['slot'].startswith(('NAMESPACE','AUDIT')):
                self.assertNotEqual(current['arguments_sha256'],prior['arguments_sha256'])
                self.assertEqual(current['arguments']['project_id'],d.observer.PROJECT['id'])
                self.assertEqual(current['operation'],'mcp__supabase_noura_scoped__execute_sql')
            if current['mutating']:
                self.assertIsNone(current['arguments']);self.assertEqual(current['admission'],'UNCONDITIONALLY_BLOCKED')
        self.assertEqual(manifest['SQL_sha256_unchanged_not_apply_authority'],old['SQL_sha256'])
        self.assertEqual(manifest['proposed_bucket_body_unchanged_not_creation_authority'],old['bucket_body'])

    def test_preflight_readonly_and_postflight_integrated_but_first_write_is_blocked(self):
        session=self.session();preamble(session)
        self.assertFalse(session.assessment()['records']['AUDIT_READY']['summary']['preconditions']['policy_owner_ok'])
        with self.assertRaises(d.recording.Rejected):session.request('APPLY_DENY')
        postflight(session);result=session.assessment()
        self.assertEqual(result['postflight_slots_recorded'],6)
        self.assertTrue(result['all_postflight_observations_valid'])
        self.assertEqual(result['observed'],14)
        self.assertFalse(result['deployment_pass']);self.assertFalse(result['mutation_permitted'])
        self.assertEqual(result['remote_requests'],0)
        self.assertEqual(result['blocked_mutations'],['APPLY_DENY'])
        self.assertEqual(result['records']['NAMESPACE_POST']['summary']['rows'],34)

    def test_reproduce_v06_stop_and_remaining_post_without_replaying_request(self):
        session=self.session();feed(session,'PROJECT_PRE');request=session.request('NAMESPACE_PRE')
        session.fail_pending('SQL_PERMISSION_DENIED')
        for slot in session._post:
            raw=response(slot)
            if slot=='BUCKET_POST':raw=fixture.http(slot,400)
            feed(session,slot,raw)
        result=session.assessment()
        self.assertEqual(result['observed'],8)
        self.assertEqual(result['records']['NAMESPACE_POST']['status'],'OBSERVED_NO_PRE_BASELINE')
        self.assertEqual(result['records']['REST_CONFIG_POST']['status'],'OBSERVED_NO_PRE_BASELINE')
        self.assertEqual(result['records']['BUCKET_POST']['status'],'OBSERVED_HTTP_REJECTED')
        with self.assertRaises(d.recording.Rejected):session.request('NAMESPACE_PRE')
        self.assertFalse(result['all_postflight_observations_valid'])

    def test_no_post_before_project_or_before_explicit_stop(self):
        session=self.session()
        with self.assertRaises(d.recording.Rejected):session.request('AUDIT_POST')
        feed(session,'PROJECT_PRE')
        with self.assertRaises(d.recording.Rejected):session.request('AUDIT_POST')
        session.stop_normal();self.assertFalse(session.request('AUDIT_POST')['dispatch_allowed'])

    def test_normal_and_post_order_and_one_pending_are_enforced(self):
        session=self.session()
        with self.assertRaises(d.recording.Rejected):session.request('AUDIT_PRE')
        request=session.request('PROJECT_PRE')
        with self.assertRaises(d.recording.Rejected):session.request('NAMESPACE_PRE')
        session.feed_synthetic_response(request,response('PROJECT_PRE'));session.stop_normal()
        with self.assertRaises(d.recording.Rejected):session.request('PROJECT_POST')
        feed(session,'AUDIT_POST')
        with self.assertRaises(d.recording.Rejected):session.request('AUDIT_POST')

    def test_inventory_review_is_exact_and_required_before_config(self):
        session=self.session()
        for slot in ('PROJECT_PRE','NAMESPACE_PRE','AUDIT_PRE'):feed(session,slot)
        with self.assertRaises(d.recording.Rejected):session.request('REST_CONFIG_PRE')
        with self.assertRaises(d.recording.Rejected):session.review_inventory([])
        session.review_inventory(session.assessment()['records']['AUDIT_PRE']['summary']['inventory'])
        self.assertFalse(session.request('REST_CONFIG_PRE')['dispatch_allowed'])

    def test_ready_catalog_drift_stops_normal_without_clearing_observation(self):
        session=self.session()
        for slot in ('PROJECT_PRE','NAMESPACE_PRE','AUDIT_PRE'):feed(session,slot)
        session.review_inventory(session.assessment()['records']['AUDIT_PRE']['summary']['inventory'])
        for slot in ('REST_CONFIG_PRE','STORAGE_CONFIG_PRE','BUCKET_PRE','NAMESPACE_READY'):feed(session,slot)
        value,blue=fixture.audit();value['audit']['d1_audit']['functions'][0]['definition']='SELECT 2'
        feed(session,'AUDIT_READY',[{'d1_readonly_audit':value}])
        self.assertEqual(session.assessment()['reason'],'READY_OBSERVATION_DRIFT')
        postflight(session);self.assertFalse(session.assessment()['deployment_pass'])

    def test_visibility_and_storage_precondition_failures_stop_normal(self):
        session=self.session();feed(session,'PROJECT_PRE')
        value=fixture.namespace();value['observer']['role']['bypass']=False
        entry=feed(session,'NAMESPACE_PRE',[{'d1_readonly_namespace':value}])
        self.assertEqual(entry['status'],'REJECTED_OBSERVATION_INVALID')
        with self.assertRaises(d.recording.Rejected):session.request('AUDIT_PRE')
        session=self.session();feed(session,'PROJECT_PRE');feed(session,'NAMESPACE_PRE')
        value,blue=fixture.audit();value['audit']['d1_audit']['d1']['storage_rls']=False
        feed(session,'AUDIT_PRE',[{'d1_readonly_audit':value}])
        self.assertEqual(session.assessment()['reason'],'READONLY_PRECONDITION_NOT_MET')

    def test_all_mutations_real_ids_and_unknown_slots_remain_unusable(self):
        with self.assertRaises(d.recording.Rejected):d.Session('6307c157-7329-48c7-9102-4b720d6dcac0')
        for slot in ('APPLY_DENY','APPLY_RPC','BUCKET_CREATE','AUTH_LOGIN','UPLOAD_OBJECT'):
            session=self.session()
            with self.assertRaises(d.recording.Rejected):session.request(slot)
            self.assertEqual(session.assessment()['reserved'],0)
            self.assertFalse(session.assessment()['deployment_pass'])

    def test_cross_run_or_wrong_request_envelope_consumes_failure_not_retry(self):
        for field in ('run','slot','request_sha256'):
            session=self.session();request=session.request('PROJECT_PRE');binding=deepcopy(request['binding'])
            binding[field]={'run':'SYNTHETIC-other','slot':'PROJECT_POST','request_sha256':'0'*64}[field]
            entry=session.receive_stream(binding,1,'0'*64,[])
            self.assertEqual(entry['status'],'REJECTED_ENVELOPE_REJECTED')
            with self.assertRaises(d.recording.Rejected):session.request('PROJECT_PRE')

    def test_partial_duplicate_and_invalid_utf8_streams_do_not_leak_raw(self):
        for style in ('partial','duplicate','utf8'):
            session=self.session();request=session.request('PROJECT_PRE')
            data=b'\xff' if style=='utf8' else d.observer.canonical(response('PROJECT_PRE'))
            envelope=d.recording.MemoryEnvelope(request['binding'],len(data),hashlib.sha256(data).hexdigest())
            frames=[] if style=='partial' else [(envelope.frame(0,data),data)]
            if style=='duplicate':frames*=2
            entry=session.receive_stream(request['binding'],len(data),hashlib.sha256(data).hexdigest(),frames)
            self.assertEqual(entry['status'],'REJECTED_ENVELOPE_REJECTED')
            self.assertNotIn('ACTIVE_HEALTHY',json.dumps(session.assessment()))

    def test_large_audit_through_MCP_wrapper_redacts_definition_and_untrusted_text(self):
        session=self.session();feed(session,'PROJECT_PRE');session.stop_normal()
        value,blue=fixture.audit();value['audit']['d1_audit']['functions'][0]['definition']='PRIVATE_SYNTHETIC_CANARY\n'+'Việt🟡'*80000
        entry=feed(session,'AUDIT_POST',{'content':[{'type':'text','text':json.dumps([{'d1_readonly_audit':value}],ensure_ascii=False)}]})
        self.assertEqual(entry['status'],'OBSERVED_NO_PRE_BASELINE')
        self.assertNotIn('PRIVATE_SYNTHETIC_CANARY',json.dumps(session.assessment()))
        self.assertFalse(entry['raw_retained'])

    def test_invalid_audit_does_not_guess_namespace_stage_and_post_still_finishes(self):
        session=self.session();feed(session,'PROJECT_PRE');session.stop_normal()
        feed(session,'AUDIT_POST',{'isError':True,'content':[{'type':'text','text':'SYNTHETIC_RAW_PRIVATE_ERROR'}]})
        for slot in session._post[1:]:feed(session,slot)
        result=session.assessment()
        self.assertEqual(result['postflight_slots_recorded'],6)
        self.assertEqual(result['records']['NAMESPACE_POST']['status'],'REJECTED_OBSERVATION_INVALID')
        self.assertNotIn('SYNTHETIC_RAW_PRIVATE_ERROR',json.dumps(result))

    def test_project_is_exact_and_extras_are_not_persisted(self):
        session=self.session();value={**response('PROJECT_PRE'),'private_extra':'SYNTHETIC_CANARY'}
        feed(session,'PROJECT_PRE',value)
        self.assertNotIn('SYNTHETIC_CANARY',json.dumps(session.assessment()))
        session=self.session();value=response('PROJECT_PRE');value['id']='wrong-project'
        self.assertEqual(feed(session,'PROJECT_PRE',value)['status'],'REJECTED_OBSERVATION_INVALID')

    def test_local_readback_is_sealed_exclusive_and_cannot_resume(self):
        session=self.session();feed(session,'PROJECT_PRE');session.stop_normal();postflight(session)
        with tempfile.TemporaryDirectory(prefix=d.environment.PREFIX) as directory:
            body=session.finalize(directory);self.assertEqual(d.readback(directory),body)
            with self.assertRaises(d.recording.Rejected):session.request('PROJECT_PRE')
            with self.assertRaises(d.recording.Rejected):session.finalize(directory)
            path=Path(directory)/'offline-session-result.json';packet=d.read(path)
            packet['body']['deployment_pass']=True;path.write_text(json.dumps(packet),encoding='utf-8')
            with self.assertRaises(d.recording.Rejected):d.readback(directory)
        with self.assertRaises(d.environment.Rejected):d.environment.synthetic_directory(d.ROOT)

    def test_assessment_copy_and_pending_finalize_do_not_change_session(self):
        session=self.session();session.request('PROJECT_PRE');value=session.assessment();value['records'].clear()
        with tempfile.TemporaryDirectory(prefix=d.environment.PREFIX) as directory:
            with self.assertRaises(d.recording.Rejected):session.finalize(directory)
        with self.assertRaises(d.recording.Rejected):session.fail_pending('SYNTHETIC_RAW_SECRET')
        self.assertTrue(session.assessment()['request_pending'])

    def test_no_live_cli_key_or_provider_transport_is_available(self):
        with patch('socket.socket.connect',side_effect=AssertionError('NETWORK')),patch('getpass.getpass',side_effect=AssertionError('KEY INPUT')):
            with redirect_stdout(StringIO()):self.assertEqual(d.main([]),0)
            for args in (['--live'],['--secret-worker'],['--key','SYNTHETIC']):
                with redirect_stderr(StringIO()),self.assertRaises(SystemExit):d.main(args)


if __name__=='__main__':unittest.main()
