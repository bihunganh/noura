"""Synthetic, local-only tests; never construct a DEV connector or live claim."""
from copy import deepcopy
from datetime import datetime, timezone
from pathlib import Path
import contextlib
import io
import json
import tempfile
import unittest
import uuid
from unittest.mock import patch

import clock_probe_controller as q
import test_sdk_read_runner as models


class FakeHelper:
    def __init__(self, root, plan, kind, run):
        self.sequence=0;self.aborted=False;self.finished=False
        self.base=int(datetime.now(timezone.utc).timestamp()*1000000)
    def capture(self,sample,phase):
        self.sequence+=1
        return {'client_wall_utc_us':self.base+self.sequence*100000,
                'm_a_ticks':self.sequence*100000,'m_b_ticks':self.sequence*100000,'frequency_hz':1000000}
    def finish(self):self.finished=True
    def abort(self):self.aborted=True


class ClockTests(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory();self.addCleanup(self.temp.cleanup)
        self.root=Path(self.temp.name)
        self.plan=q.read(q.PLAN)
        self.controller=q.Controller(self.root,self.plan,kind=q.SYNTHETIC,run=str(uuid.uuid4()),helper_factory=FakeHelper)
    def payload(self,action):
        name=action['step']
        if name.startswith('PROJECT'):
            return {'projects':[{'id':q.c.PROJECT,'name':'noura-dev','region':'ap-southeast-1','status':'ACTIVE_HEALTHY'},
                                {'id':'unrelated','secret':'private-sentinel'}]}
        if name.startswith('EXACT34'):
            v=models.synthetic_metadata('pre' if name=='EXACT34_PRE' else 'post')
            return [{'sdk_read_metadata':v['database']}]
        spec=next(s for s in self.plan['samples'] if s['sample_id']==name)
        micros=self.controller.helper.base+(self.controller.helper.sequence*100000)+50000
        stamp=datetime.fromtimestamp(micros/1000000,timezone.utc).isoformat(timespec='microseconds').replace('+00:00','Z')
        return [{'clock_probe':{'protocol':'noura-m3-clock-sample-v1','sample_id':name,
                               'sample_nonce':spec['sample_nonce'],'server_utc':stamp}}]
    def advance(self):
        a=self.controller.next();self.controller.dispatch(a['call_id'])
        self.controller.reply(a['call_id'],self.payload(a));return a
    def before_clock(self):
        self.advance();self.advance()

    def test_full_seven_action_synthetic_model_counts_and_postflight(self):
        actions=[self.advance() for _ in range(7)]
        self.assertEqual([a['step'] for a in actions],q.STEP_IDS)
        self.assertEqual(sum(a['tool']=='execute_sql' for a in actions),5)
        self.assertEqual(sum(a['tool']=='list_projects' for a in actions),2)
        self.assertEqual(self.controller.next()['notice'],'DONE')
        self.assertEqual(self.controller.result()['classification'],'INCONCLUSIVE')
        self.assertTrue(self.controller.result()['postflight_verified'])
        self.assertTrue(self.controller.helper.finished)
        for path in self.root.glob('*.json'):
            self.assertNotIn('private-sentinel',path.read_text())

    def test_pending_or_duplicate_dispatch_never_exposes_another_action(self):
        a=self.controller.next()
        with self.assertRaises(q.ClockError):self.controller.next()
        self.controller.dispatch(a['call_id'])
        with self.assertRaises(q.ClockError):self.controller.dispatch(a['call_id'])
        with self.assertRaises(q.ClockError):self.controller.reply('wrong',{})

    def test_reply_before_dispatch_rejected(self):
        a=self.controller.next()
        with self.assertRaises(q.ClockError):self.controller.reply(a['call_id'],self.payload(a))

    def test_ambiguous_call_retains_pending_and_never_dispatches_postflight(self):
        self.before_clock();a=self.controller.next();self.controller.dispatch(a['call_id'])
        self.controller.ambiguous(a['call_id'])
        with self.assertRaises(q.ClockError):self.controller.next()
        self.assertEqual(self.controller.result()['status'],'POSTFLIGHT_PENDING')
        self.assertTrue(self.controller.helper.aborted)

    def test_wrong_nonce_or_unknown_server_fields_stops_all_connector_actions(self):
        for key,value in [('sample_nonce','00000000-0000-4000-8000-000000000000'),('raw_error','private-sentinel')]:
            with self.subTest(key=key), tempfile.TemporaryDirectory() as temp:
                self.controller=q.Controller(Path(temp),self.plan,kind=q.SYNTHETIC,run=str(uuid.uuid4()),helper_factory=FakeHelper)
                self.before_clock();a=self.controller.next();self.controller.dispatch(a['call_id'])
                payload=self.payload(a);payload[0]['clock_probe'][key]=value
                self.controller.reply(a['call_id'],payload)
                self.assertEqual(self.controller.next()['notice'],'DONE')
                self.assertTrue(self.controller.result()['unresolved_call'])
                self.assertFalse(any('server.json' in p.name for p in Path(temp).iterdir()))
                self.assertFalse(any('private-sentinel' in p.read_text() for p in Path(temp).glob('*.json')))

    def test_tool_error_is_ambiguous_not_known_cancelled(self):
        a=self.controller.next();self.controller.dispatch(a['call_id'])
        self.controller.reply(a['call_id'],{'isError':True,'content':'private-sentinel'})
        self.assertEqual(self.controller.next()['notice'],'DONE')
        self.assertFalse(self.controller.postflight)

    def test_valid_server_reply_survives_after_capture_failure_and_postflight_runs(self):
        self.before_clock();a=self.controller.next();self.controller.dispatch(a['call_id'])
        payload=self.payload(a)
        with patch.object(self.controller.helper,'capture',side_effect=q.ClockError('CLOCK_HELPER_ACK_TIMEOUT')):
            self.controller.reply(a['call_id'],payload)
        self.assertTrue((self.root/'CP01.server.json').exists())
        self.assertEqual(self.advance()['step'],'EXACT34_POST')
        self.assertEqual(self.advance()['step'],'PROJECT_POST')
        self.assertTrue(self.controller.postflight)
        self.assertEqual(self.controller.result()['status'],'STOPPED_CAPTURE')

    def test_before_capture_failure_exposes_local_stop_then_only_postflight(self):
        self.before_clock()
        self.controller.helper_factory=lambda *args: (_ for _ in ()).throw(RuntimeError('private-sentinel'))
        self.assertEqual(self.controller.next()['notice'],'LOCAL_CAPTURE_STOPPED')
        self.assertEqual(self.advance()['step'],'EXACT34_POST')
        self.assertEqual(self.advance()['step'],'PROJECT_POST')

    def test_bad_quality_sample_skips_rest_of_clock_queries(self):
        self.before_clock();a=self.controller.next();self.controller.dispatch(a['call_id'])
        payload=self.payload(a)
        actual=self.controller.helper.capture
        def fail_quality(sample,phase):
            event=actual(sample,phase);event['client_wall_utc_us']+=5000000;return event
        with patch.object(self.controller.helper,'capture',side_effect=fail_quality):
            self.controller.reply(a['call_id'],payload)
        self.assertEqual(self.controller.samples[0]['classification'],'INVALID_WALL_MONOTONIC')
        self.assertEqual(self.advance()['step'],'EXACT34_POST')

    def test_postflight_drift_is_not_unchanged_or_sample_acceptance(self):
        for _ in range(5):self.advance()
        a=self.controller.next();self.controller.dispatch(a['call_id'])
        payload=self.payload(a);payload[0]['sdk_read_metadata']['base']['storage_bucket_count']=1
        self.controller.reply(a['call_id'],payload)
        self.assertEqual(self.controller.next()['notice'],'DONE')
        self.assertFalse(self.controller.result()['postflight_verified'])

    def test_old_eighteen_synthetic_contract_cases_match_integer_oracle(self):
        fixtures=q.read(q.REPO/'docs/m3/PROGRESS_M3_CLOCK_DIAGNOSTIC_FIXTURES_20261207.json')
        for sample in fixtures['samples']:
            value=q.classify(sample,fixtures);expected=sample['expected']
            self.assertEqual(value['classification'],expected['classification'],sample['id'])
            if not value['classification'].startswith('INVALID'):
                self.assertEqual((value['lower_us'],value['upper_us']),(expected['lower_us'],expected['upper_us']))
        for batch in fixtures['batches']:
            self.assertEqual(q.aggregate([{'classification':v} for v in batch['classifications']]),batch['expected'])

    def test_no_unknown_clock_frame_or_datetime_normalization(self):
        spec=self.plan['samples'][0]
        for stamp in ['2026-02-30T00:00:00.000000Z','2026-12-07T00:00:00Z','private-sentinel']:
            frame={'protocol':'noura-m3-clock-sample-v1','sample_id':'CP01','sample_nonce':spec['sample_nonce'],'server_utc':stamp}
            with self.assertRaises(q.ClockError):q.server_frame([{'clock_probe':frame}],spec)

    def test_exclusive_evidence_cannot_overwrite(self):
        path=self.root/'file.json';q.write(path,{'version':1})
        with self.assertRaises(FileExistsError):q.write(path,{'version':2})
        self.assertEqual(q.read(path),{'version':1})

    def test_closed_serve_before_root_helper_or_input(self):
        with (patch.object(q,'live_root',side_effect=AssertionError('ROOT')),
              patch.object(q,'DartHelper',side_effect=AssertionError('HELPER'))):
            stream=io.StringIO()
            with contextlib.redirect_stderr(stream),contextlib.redirect_stdout(stream):
                self.assertEqual(q.main(['--serve']),2)
            self.assertIn('CLOCK_MEASUREMENT_NOT_APPROVED',stream.getvalue())

    def test_package_preserves_approved271_and_consumed_sources(self):
        w,_=q.package()
        self.assertFalse(w['measurement_start_approved'])
        self.assertIsNone(w['measurement_run_id'])


class NativeLocalHelperTests(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory();self.addCleanup(self.temp.cleanup)
        self.plan=q.read(q.PLAN)
        self.helper=q.DartHelper(Path(self.temp.name),self.plan,q.SYNTHETIC,str(uuid.uuid4()))
        self.addCleanup(self.helper.abort)

    def test_real_local_dart_process_flushes_six_events_before_ack(self):
        previous=-1
        for sample in self.plan['samples']:
            before=self.helper.capture(sample,'BEFORE');after=self.helper.capture(sample,'AFTER')
            self.assertGreaterEqual(before['m_a_ticks'],previous)
            self.assertGreaterEqual(after['m_a_ticks'],before['m_b_ticks'])
            self.assertEqual(before['pid'],after['pid'])
            self.assertEqual(before['instance_id'],after['instance_id'])
            self.assertEqual(before['kind'],q.SYNTHETIC)
            previous=after['m_b_ticks']
        self.helper.finish()
        self.assertTrue((self.helper.root/'complete.json').exists())

    def test_duplicate_key_stdin_is_redacted_and_stops(self):
        self.helper.process.stdin.write('{"command":"private-sentinel","command":"BEFORE"}\n')
        self.helper.process.stdin.flush()
        message=self.helper._message()
        self.assertEqual(message,{'notice':'STOPPED','reason':'PROTOCOL_OR_IO_FAILED'})
        self.helper.process.wait(timeout=3)
        stop=q.read(self.helper.root/'stopped.json')
        self.assertEqual(stop['protocol'],'noura-clock-client-stop-v1')
        self.assertNotIn('private-sentinel',json.dumps(stop))

    def test_real_query_deadline_stops_without_after_or_other_sample(self):
        self.helper.capture(self.plan['samples'][0],'BEFORE')
        self.assertEqual(self.helper._message(),{'notice':'STOPPED','reason':'QUERY_DEADLINE'})
        self.helper.process.wait(timeout=3)
        self.assertFalse((self.helper.root/'CP01.after.json').exists())
        self.assertFalse((self.helper.root/'CP02.before.json').exists())

    def test_actual_controller_and_dart_helper_compose_with_only_fake_connector_data(self):
        controller=q.Controller(Path(self.temp.name),self.plan,kind=q.SYNTHETIC,run=self.helper.run,
                                helper_factory=lambda *args:self.helper)
        count=0
        while True:
            action=controller.next()
            if action.get('notice')=='DONE':break
            count+=1;controller.dispatch(action['call_id']);name=action['step']
            if name.startswith('PROJECT'):
                payload={'projects':[{'id':q.c.PROJECT,'name':'noura-dev','region':'ap-southeast-1','status':'ACTIVE_HEALTHY'}]}
            elif name.startswith('EXACT34'):
                payload=[{'sdk_read_metadata':models.synthetic_metadata('pre' if name.endswith('PRE') else 'post')['database']}]
            else:
                spec=next(s for s in self.plan['samples'] if s['sample_id']==name)
                payload=[{'clock_probe':{'protocol':'noura-m3-clock-sample-v1','sample_id':name,
                    'sample_nonce':spec['sample_nonce'],'server_utc':datetime.now(timezone.utc).isoformat(timespec='microseconds').replace('+00:00','Z')}}]
            controller.reply(action['call_id'],payload)
        self.assertEqual(count,7);self.assertTrue(controller.postflight)
        self.assertEqual(controller.result()['kind'],q.SYNTHETIC)
        self.assertEqual(controller.result()['classification'],'INCONCLUSIVE')

    def test_failed_startup_closes_owned_process_and_pipes(self):
        native=q.subprocess.Popen;created=[]
        def start(*args,**kwargs):
            child=native(*args,**kwargs);created.append(child);return child
        with tempfile.TemporaryDirectory() as other,patch.object(q.subprocess,'Popen',side_effect=start),\
             patch.object(q.DartHelper,'_message',return_value={'notice':'PIPE_FAILED'}):
            with self.assertRaises(q.ClockError):q.DartHelper(Path(other),self.plan,q.SYNTHETIC,str(uuid.uuid4()))
        self.assertEqual(len(created),1);self.assertIsNotNone(created[0].poll())
        self.assertTrue(created[0].stdin.closed);self.assertTrue(created[0].stdout.closed)


if __name__=='__main__':unittest.main()
