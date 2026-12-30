"""B2 offline contract models; actual packet/roots/credentials never activated."""
from copy import deepcopy
import contextlib
import io
import json
from pathlib import Path
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

import issued_time_b2_retry1_runner as q
import test_issued_time_runner as frames
import test_sdk_read_runner as metadata_models


def live_model():
    value=frames.result()
    value['evidence_kind']='LIVE_ISSUED_TIME_RUN_V1';value['status']='LIVE_REVIEW_REQUIRED'
    value['timing']['evidence_kind']='LIVE_ISSUED_TIME_CONTEXT_V1'
    return value


class B2BoundaryTests(unittest.TestCase):
    def test_retry_budget_and_consumed_run_cannot_be_reused(self):
        w,m=q.package()
        for modify in [lambda d:d.update(run_id=m['prior_B2']['run_id']),
                       lambda d:d['source_sha256'].pop('docs/m3/PROGRESS_M3_ISSUED_TIME_B2_START_20261207.json')]:
            bad=deepcopy(w);modify(bad)
            with tempfile.TemporaryDirectory() as tmp:
                p=Path(tmp)/'bad.json';q.write_new(p,bad)
                with self.assertRaises(q.b1.IssuedError):q.package(p)

    def test_packet_and_parent_pins_valid_but_not_authorized(self):
        w,m=q.package()
        self.assertFalse(w['live_permitted']);self.assertFalse(w['auth_start_approved'])
        self.assertFalse(w['Flutter_write_gate']);self.assertNotIn(w['run_id'],m['forbidden_run_ids'])

    def test_all_effectful_modes_closed_before_root_claim_console_or_child(self):
        for args in [['--live'],['--launch-check'],['--preauth-check'],['--child-check'],['--finalize'],['--reserve-admin','PROJECT_PRE'],['--dispatch-admin','PROJECT_PRE'],['--accept-admin','PROJECT_PRE'],['--unknown-admin','PROJECT_PRE']]:
            out=io.StringIO()
            with patch.object(q,'root',side_effect=AssertionError('ROOT')),patch.object(q.getpass,'getpass',side_effect=AssertionError('PROMPT')),patch.object(q,'bootstrap',side_effect=AssertionError('CHILD')),contextlib.redirect_stderr(out):
                self.assertEqual(q.main(args),2)
            self.assertIn('B2_OWNER_START_NOT_APPROVED',out.getvalue())

    def test_old_start_or_boolean_like_flags_cannot_grant_new_scope(self):
        w,_=q.package()
        for value in [False,1,'true',None]:
            model={**w,'live_permitted':value,'auth_start_approved':True,'Auth_allowed':True,'metadata_start_approved':True}
            with self.assertRaises(q.b1.IssuedError):q.permit(model)
        model={**w,'live_permitted':True,'auth_start_approved':True,'Auth_allowed':True,'metadata_start_approved':True,'start_authorization_file':'docs/m3/PROGRESS_M3_SDK_READ_DIAGNOSTIC_START_20261207.json'}
        with self.assertRaisesRegex(q.b1.IssuedError,'B2_START_PIN'):q.permit(model)

    def test_source_drift_or_missing_production_entry_pin_rejected(self):
        w,_=q.package()
        for mutate in [lambda d:d['source_sha256'].update({'test/runtime/support/progress_issued_time_b2_retry1_runner.dart':'0'*64}),lambda d:d['source_sha256'].pop(q.ENTRY)]:
            bad=deepcopy(w);mutate(bad)
            with tempfile.TemporaryDirectory() as tmp:
                p=Path(tmp)/'bad.json';q.write_new(p,bad)
                with self.assertRaises(q.b1.IssuedError):q.package(p)

    def test_synthetic_payload_never_passes_live_schema(self):
        q.verify_payload(frames.result(),synthetic=True)
        with self.assertRaises(q.b1.IssuedError):q.verify_payload(frames.result())
        q.verify_payload(live_model())

    def test_live_outer_kind_does_not_promote_synthetic_timing(self):
        value=live_model();value['timing']['evidence_kind']='SYNTHETIC_ISSUED_TIME_CONTEXT_V1'
        with self.assertRaises(q.b1.IssuedError):q.verify_payload(value)

    def test_strict_b1_schema_math_privacy_and_trace_still_apply(self):
        for mutate in [lambda v:v.update(password='private-sentinel'),lambda v:v['timing'].update(raw_timestamp='private-sentinel'),lambda v:v['timing'].update(issued_minus_sdk_us=True),lambda v:v['trace'].reverse()]:
            value=live_model();mutate(value)
            with self.assertRaises(q.b1.IssuedError):q.verify_payload(value)

    def test_bootstrap_requires_actual_skipped_entry_without_auth_env(self):
        def child(*args,**kw):
            self.assertNotIn('NOURA_ISSUED_B2R1_LIVE',kw['env'])
            self.assertNotIn('NOURA_B2R1_A_PASSWORD',kw['env'])
            self.assertNotIn('NOURA_ISSUED_OFFLINE_OUTPUT',kw['env'])
            self.assertEqual(kw['stdin'],q.subprocess.DEVNULL)
            return SimpleNamespace(returncode=0,stdout=b'All tests skipped')
        with patch.object(q.subprocess,'run',side_effect=child):q.bootstrap()
        with patch.object(q.subprocess,'run',return_value=SimpleNamespace(returncode=0,stdout=b'All tests passed')):
            with self.assertRaisesRegex(q.b1.IssuedError,'B2_BOOTSTRAP_SKIP_REQUIRED'):q.bootstrap()

    def test_secret_input_does_not_allow_echo_fallback(self):
        def warning(_label):
            import warnings
            warnings.warn('synthetic-warning',q.getpass.GetPassWarning)
        with patch.object(q.getpass,'getpass',side_effect=warning):
            with self.assertRaises(q.getpass.GetPassWarning):q.secret_prompt('synthetic-only')


class B2LedgerModels(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory(prefix='noura-b2-model-');self.addCleanup(self.temp.cleanup)
        self.directory=Path(self.temp.name)/'synthetic-live-root'
        self.w,_=q.package()
        self.enterContext(patch.object(q,'permit'))  # MODEL authority only, no network.
        self.enterContext(patch.object(q,'root',return_value=self.directory))

    def payload(self,step):
        if step.startswith('PROJECT'):return {'projects':[dict(q.b1.PROJECT),{'id':'unrelated','secret':'private-sentinel'}]}
        return [{'sdk_read_metadata':metadata_models.synthetic_metadata('pre' if step.endswith('PRE') else 'post')['database'],'a_alias_matches_uid':True}]

    def step(self,name):
        action=q.admin_reserve(self.w,name);q.admin_dispatch(self.w,name)
        p=Path(self.temp.name)/('input-'+name+'.json');q.write_new(p,self.payload(name))
        q.admin_accept(self.w,name,p);return action

    def pre(self):self.step('PROJECT_PRE');self.step('EXACT34_PRE')

    def result_files(self,*,unknown=False):
        claim={'kind':'LIVE_B2R1_AUTH_ONE_SHOT','run_id':self.w['run_id'],'packet_sha256':q.sha(q.PACKET),'manifest_sha256':q.sha(q.MANIFEST),'preflight_sha256':q.sha(self.directory/'preflight.json')}
        q.write_new(self.directory/'claim.json',claim)
        q.write_new(self.directory/'started.json',{'run_id':self.w['run_id'],'pid':123,'status':'B2_ENTRY_STARTED_DO_NOT_REPEAT'})
        payload=live_model()
        if unknown:
            payload.update(stage='CONTEXT',reason='STOPPED_REDACTED',unresolved_call=True,cleanup='NOT_ATTEMPTED_UNVERIFIED')
            payload['trace'].pop();payload['trace'][-1].update(response_complete=False,http_status=None)
            payload['timing'].update(http_status=None,sdk_outcome='rejected',runner_policy='notReached',hook_binding='absent',quality='unavailable',sdk_clock_call_count=0,field_availability=[])
            payload['timing'].update({k:None for k in q.b1.TIMES})
        r={'run_id':self.w['run_id'],'packet_sha256':q.sha(q.PACKET),'child_pid':123,'payload':payload}
        q.write_new(self.directory/'result.json',r)
        q.write_new(self.directory/'launcher-status.json',{'run_id':self.w['run_id'],'child_exit':1 if unknown else 0,'status':'PRESERVE_RESULT_RETURN_TO_CODEX_NO_RETRY'})

    def test_four_admin_slots_order_exact_sql_and_final_context_only(self):
        self.step('PROJECT_PRE');action=self.step('EXACT34_PRE')
        self.assertEqual(action['query'],q.SQL.read_text(encoding='utf-8'));self.assertNotIn('\r',action['query'])
        self.result_files();self.step('EXACT34_POST');self.step('PROJECT_POST');q.finalize(self.w)
        result=q.read(self.directory/'assessment.json')
        self.assertEqual(result['M3'],'PARTIAL');self.assertEqual(result['historical_cause'],'NOT_ESTABLISHED')
        self.assertEqual(len(list(self.directory.glob('admin-??-reserved.json'))),4)
        self.assertNotIn('private-sentinel',(self.directory/'admin-01-reply.json').read_text())

    def test_no_second_reservation_dispatch_or_reply(self):
        self.step('PROJECT_PRE')
        with self.assertRaises(FileExistsError):q.admin_reserve(self.w,'PROJECT_PRE')
        with self.assertRaises(FileExistsError):q.admin_dispatch(self.w,'PROJECT_PRE')

    def test_no_preference_fixture_storage_or_clock_query_slot(self):
        for step in ['CP01','B_LOGIN','preview','execute','STORAGE','EXACT34_POST']:
            with self.assertRaises(Exception):q.admin_reserve(self.w,step)
        self.assertFalse(self.directory.exists())

    def test_unknown_dispatched_admin_call_blocks_all_followups(self):
        q.admin_reserve(self.w,'PROJECT_PRE');q.admin_dispatch(self.w,'PROJECT_PRE');q.admin_unknown(self.w,'PROJECT_PRE')
        with self.assertRaises(q.b1.IssuedError):q.admin_reserve(self.w,'EXACT34_PRE')
        with self.assertRaises(q.b1.IssuedError):q.launch_check(self.w,self.directory/'preflight.json')

    def test_reply_without_dispatch_and_invalid_reply_close_model(self):
        q.admin_reserve(self.w,'PROJECT_PRE')
        p=Path(self.temp.name)/'input.json';q.write_new(p,self.payload('PROJECT_PRE'))
        with self.assertRaises(q.b1.IssuedError):q.admin_accept(self.w,'PROJECT_PRE',p)
        self.assertTrue((self.directory/'admin-unknown.json').exists())

    def test_stale_preflight_or_changed_storage_stops_before_secret_input(self):
        self.step('PROJECT_PRE');q.admin_reserve(self.w,'EXACT34_PRE');q.admin_dispatch(self.w,'EXACT34_PRE')
        v=self.payload('EXACT34_PRE');v[0]['sdk_read_metadata']['base']['storage_bucket_count']=1
        p=Path(self.temp.name)/'bad.json';q.write_new(p,v)
        with self.assertRaises(Exception):q.admin_accept(self.w,'EXACT34_PRE',p)
        self.assertTrue((self.directory/'admin-unknown.json').exists());self.assertFalse((self.directory/'preflight.json').exists())

    def test_unknown_app_call_cannot_schedule_postflight(self):
        self.pre();self.result_files(unknown=True)
        with self.assertRaisesRegex(q.b1.IssuedError,'B2_APP_UNKNOWN_NO_POSTFLIGHT'):q.admin_reserve(self.w,'EXACT34_POST')

    def test_wrong_child_pid_or_packet_hash_rejected(self):
        self.pre();self.result_files();value=q.read(self.directory/'result.json')
        for key,val in [('child_pid',124),('packet_sha256','0'*64),('run_id','wrong')]:
            bad={**value,key:val}
            with self.assertRaises(q.b1.IssuedError):q.verify_result(bad,self.w,self.directory)

    def test_launch_check_is_preclaim_and_child_checks_are_postclaim(self):
        self.pre();q.launch_check(self.w,self.directory/'preflight.json')
        self.result_files()
        with self.assertRaises(q.b1.IssuedError):q.launch_check(self.w,self.directory/'preflight.json')
        with self.assertRaises(q.b1.IssuedError):q.claim_check(self.w,self.directory/'preflight.json',self.directory/'claim.json',123)

    def test_wrong_B_email_stops_before_auth_claim_or_sdk_child(self):
        self.pre()
        with patch.object(q.sys.stdin,'isatty',return_value=True),patch.object(q,'bootstrap'),patch.object(q,'secret_prompt',side_effect=['sb_publishable_synthetic_test','dev-b@example.test']) as prompt,patch.object(q.subprocess,'run',side_effect=AssertionError('NO_CHILD')):
            with self.assertRaisesRegex(q.b1.IssuedError,'B2_A_ALIAS_REQUIRED'):q.live(self.w,self.directory/'preflight.json',True)
        self.assertEqual(prompt.call_count,2);self.assertFalse((self.directory/'claim.json').exists())

    def test_launcher_retains_one_shot_exit_and_discards_child_streams_no_retry(self):
        self.pre()
        def child(cmd,**kw):
            self.assertEqual(kw['stdout'],q.subprocess.DEVNULL);self.assertEqual(kw['stderr'],q.subprocess.DEVNULL)
            self.assertEqual(kw['stdin'],q.subprocess.DEVNULL);self.assertEqual(kw['timeout'],150)
            self.assertEqual(kw['env']['NOURA_B2R1_A_PASSWORD'],' synthetic-password ')
            self.assertFalse(any(k.startswith('NOURA_B2R1_B_') for k in kw['env']))
            self.assertNotIn(' synthetic-password ',cmd)
            return SimpleNamespace(returncode=1)
        out=io.StringIO()
        with patch.object(q.sys.stdin,'isatty',return_value=True),patch.object(q,'bootstrap'),patch.object(q,'package',return_value=(self.w,{})),patch.object(q,'secret_prompt',side_effect=['sb_publishable_synthetic_test','HUNGANH@EXAMPLE.COM',' synthetic-password ']) as prompt,patch.object(q.subprocess,'run',side_effect=child) as run,contextlib.redirect_stdout(out):
            self.assertEqual(q.live(self.w,self.directory/'preflight.json',True),1)
            with self.assertRaises(q.b1.IssuedError):q.live(self.w,self.directory/'preflight.json',True)
        self.assertEqual(prompt.call_count,3);self.assertEqual(run.call_count,1)
        self.assertTrue((self.directory/'claim.json').exists());self.assertEqual(q.read(self.directory/'launcher-status.json')['child_exit'],1)
        self.assertNotIn('synthetic-password',out.getvalue())

    def test_launcher_timeout_record_blocks_automatic_postflight(self):
        self.pre();self.result_files()
        p=self.directory/'launcher-status.json';v=q.read(p);v['child_exit']=124;p.write_text(json.dumps(v),encoding='utf-8')
        with self.assertRaisesRegex(q.b1.IssuedError,'B2_LAUNCHER_UNFINISHED_OR_TIMEOUT_REVIEW'):q.admin_reserve(self.w,'EXACT34_POST')
        self.assertFalse(q.admin_path(self.directory,2,'reserved').exists())

    def test_reusing_preflight_server_frame_cannot_finalize_postflight(self):
        self.pre();self.result_files();q.admin_reserve(self.w,'EXACT34_POST');q.admin_dispatch(self.w,'EXACT34_POST')
        old=q.read(self.directory/'preflight.json')['database'];p=Path(self.temp.name)/'reused.json';q.write_new(p,[{'sdk_read_metadata':old,'a_alias_matches_uid':True}]);q.admin_accept(self.w,'EXACT34_POST',p)
        q.admin_reserve(self.w,'PROJECT_POST');q.admin_dispatch(self.w,'PROJECT_POST');p=Path(self.temp.name)/'project.json';q.write_new(p,self.payload('PROJECT_POST'))
        with self.assertRaisesRegex(q.b1.IssuedError,'B2_POST_MUST_BE_NEW_SERVER_OBSERVATION'):q.admin_accept(self.w,'PROJECT_POST',p)
        self.assertFalse((self.directory/'postflight.json').exists())

    def test_auth_precondition_stop_is_context_not_run_not_sdk_rejection(self):
        self.pre();self.result_files();p=self.directory/'result.json';r=q.read(p);payload=r['payload']
        payload.update(stage='LOGIN',reason='STOPPED_REDACTED',cleanup='NOT_ATTEMPTED_UNVERIFIED')
        payload['trace']=payload['trace'][:1];t=payload['timing']
        t.update(candidate='notObserved',sdk_outcome='rejected',runner_policy='notReached',http_status=None,hook_binding='absent',quality='unavailable',sdk_clock_call_count=0,field_availability=[])
        t.update({k:None for k in q.b1.TIMES});p.write_text(json.dumps(r),encoding='utf-8')
        self.step('EXACT34_POST');self.step('PROJECT_POST');q.finalize(self.w)
        value=q.read(self.directory/'assessment.json')
        self.assertFalse(value['context_request_dispatched']);self.assertEqual(value['SDK_outcome'],'NOT_RUN')
        self.assertEqual(value['classification'],'PRECONDITION_STOP_CONTEXT_NOT_DISPATCHED')

    def test_A_alias_mismatch_stops_before_preflight_and_secret_input(self):
        self.step('PROJECT_PRE');q.admin_reserve(self.w,'EXACT34_PRE');q.admin_dispatch(self.w,'EXACT34_PRE')
        frame=self.payload('EXACT34_PRE');frame[0]['a_alias_matches_uid']=False;p=Path(self.temp.name)/'alias-mismatch.json';q.write_new(p,frame)
        with self.assertRaisesRegex(q.b1.IssuedError,'B2_A_ALIAS_UID_MISMATCH'):q.admin_accept(self.w,'EXACT34_PRE',p)
        self.assertFalse((self.directory/'preflight.json').exists());self.assertFalse((self.directory/'claim.json').exists())

    def test_query_lineage_keeps_original_metadata_and_only_returns_alias_boolean(self):
        original=(q.REPO/'tools/progress_runtime/sdk_read.READONLY.sql').read_text(encoding='utf-8').rstrip()[:-1]
        actual=q.SQL.read_text(encoding='utf-8');self.assertIn(original,actual)
        self.assertIn("lower(u.email)='hunganh@example.com'",actual)
        self.assertIn('AS a_alias_matches_uid',actual);self.assertNotIn('dev-b@example.test',actual)


if __name__=='__main__':unittest.main()
