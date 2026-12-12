"""Two-phase input model with controlled clocks, not real time/DEV/credentials."""
from copy import deepcopy
from dataclasses import asdict
from datetime import datetime,timezone,timedelta
import hmac
import threading
import unittest

import d1_input_stage_offline_v01 as m

KEYS={'management':'sbp_FAKE_768b5b','storage':'sb_secret_FAKE_768b5b'}
CANARY='SYNTHETIC_PRIVATE_KEY_DO_NOT_LOG'
INPUT_SEAL=b'I'*32;CONTROLLER_SEAL=b'C'*32


class Clock:
    def __init__(self):self.n=0.;self.at=datetime(2026,12,8,0,0,tzinfo=timezone.utc)
    def mono(self):return self.n
    def wall(self):return self.at
    def advance(self,seconds):self.n+=seconds;self.at+=timedelta(seconds=seconds)


def binding(input_id='10000000-0000-4000-8000-000000000101',run_id='10000000-0000-4000-8000-000000000102'):
    return m.Binding(input_id,run_id,'a'*64,'b'*64)


class Tests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):m.header.check_sources()
    def setUp(self):
        self.clock=Clock();self.binding=binding()
        self.flow=m.PreparedInputFlow(self.binding,INPUT_SEAL,CONTROLLER_SEAL,worker_pid=500,monotonic=self.clock.mono,wall=self.clock.wall)
    def tearDown(self):self.flow.cancel(self.binding.input_id)

    def ready(self):
        self.assertTrue(self.flow.submit(KEYS)['accepted'])
        return self.flow.status('1'*32,600)

    def admission(self,status,**updates):
        now=self.clock.wall();expires=min(now+timedelta(seconds=m.EXECUTION_MAX_SECONDS),m.s.stamp(status['body']['input_expires_at']))
        body={'kind':'D1_EXECUTION_BINDING_OFFLINE_MODEL_V01','binding':asdict(self.binding),'worker_pid':500,'controller_pid':600,
            'challenge':status['body']['challenge'],'ready_status_sha256':m.s.sha(m.s.canonical(status['body'])),
            'claim_sha256':'c'*64,'owner_permit_sha256':'d'*64,'issued_at':now.isoformat(),'expires_at':expires.isoformat(),
            'source':'SYNTHETIC_OFFLINE','live_allowed':False,'runtime_gate':False}
        body.update(updates);return {'body':body,'seal':hmac.new(CONTROLLER_SEAL,m.s.canonical(body),'sha256').hexdigest()}

    def test_default_waiting_has_no_read_or_write_authority(self):
        p=self.flow.status('0'*32,600);self.assertEqual(p['body']['state'],'WAITING_INPUT')
        for key in ('ready','provider_verified','backend_read_allowed','live_allowed','mutation_permitted','runtime_gate'):self.assertFalse(p['body'][key])

    def test_READY_only_means_local_format_no_secret_metadata(self):
        p=self.ready();self.assertTrue(p['body']['ready']);self.assertNotIn(CANARY,m.s.canonical(p).decode())
        self.assertNotIn(CANARY,repr(self.flow));self.assertFalse(p['body']['provider_verified'])

    def test_31minute_human_delay_does_not_consume_future_PRE_or_execution_window(self):
        self.clock.advance(31*60);self.ready();status=self.flow.status('2'*32,600)
        verified=m.verify_status(status,self.binding,'2'*32,worker_pid=500,controller_pid=600,input_seal=INPUT_SEAL,now=self.clock.wall())
        self.assertTrue(verified['ready']);self.assertFalse(verified['backend_read_allowed'])
        result=self.flow.bind_execution(self.admission(status))
        self.assertTrue(result['bound']);self.assertFalse(result['backend_read_allowed'])
        self.assertEqual(m.PREFLIGHT_MAX_SECONDS,300);self.assertEqual(m.EXECUTION_MAX_SECONDS,1800)
        self.assertLessEqual(self.flow._bound_deadline,self.flow._deadline)

    def test_input_expiry_clears_references_without_live_calls(self):
        self.ready();self.clock.advance(m.INPUT_HOLD_SECONDS)
        self.assertEqual(self.flow.poll(),'EXPIRED');self.assertFalse(self.flow._keys)
        self.assertFalse(self.flow.status('3'*32,600)['body']['ready'])

    def test_idle_watchdog_expires_without_client_poll(self):
        self.ready();watch=m.IdleWatchdog(self.flow).start()
        try:
            self.clock.advance(m.INPUT_HOLD_SECONDS);watch.wake()
            self.assertTrue(watch.stopped.wait(2));self.assertFalse(self.flow._keys);self.assertTrue(self.flow.done.is_set())
        finally:watch.close()

    def test_duplicate_input_does_not_replace_ready_credentials(self):
        self.ready();original=dict(self.flow._keys)
        with self.assertRaises(m.header.SafeError):self.flow.submit({'management':'sbp_other','storage':'sb_secret_other'})
        self.assertEqual(self.flow._keys,original)

    def test_rejected_input_is_one_shot_not_automatically_reprompted(self):
        p=self.flow.submit({'management':'sbp_…','storage':'sb_secret_ok'})
        self.assertEqual(p['code'],'NON_ASCII');self.assertEqual(self.flow.poll(),'REJECTED');self.assertFalse(self.flow._keys)
        with self.assertRaises(m.header.SafeError):self.flow.submit(KEYS)

    def test_wrong_binding_or_PID_nonce_or_claim_format_rejected(self):
        status=self.ready()
        for update in [{'worker_pid':501},{'controller_pid':601},{'controller_pid':True},
                       {'challenge':'f'*32},{'ready_status_sha256':'f'*64},{'claim_sha256':CANARY},
                       {'binding':asdict(binding(run_id='10000000-0000-4000-8000-000000000103'))}]:
            with self.assertRaises(m.header.SafeError):self.flow.bind_execution(self.admission(status,**update))
        self.assertEqual(self.flow.poll(),'READY')

    def test_input_status_seal_cannot_be_used_as_controller_admission(self):
        status=self.ready();packet=self.admission(status);packet['seal']=hmac.new(INPUT_SEAL,m.s.canonical(packet['body']),'sha256').hexdigest()
        with self.assertRaises(m.header.SafeError):self.flow.bind_execution(packet)

    def test_controller_checks_ready_seal_binding_nonce_PID_and_permission_flags(self):
        status=self.ready()
        for field,value in [('challenge','f'*32),('worker_pid',501),('controller_pid',601),('live_allowed',True),('backend_read_allowed',True),('ready',False)]:
            packet=deepcopy(status);packet['body'][field]=value
            packet['seal']=hmac.new(INPUT_SEAL,m.s.canonical(packet['body']),'sha256').hexdigest()
            with self.assertRaises(m.header.SafeError):m.verify_status(packet,self.binding,'1'*32,worker_pid=500,controller_pid=600,input_seal=INPUT_SEAL,now=self.clock.wall())

    def test_controller_rejects_expired_ready_or_wrong_seal_key(self):
        status=self.ready()
        with self.assertRaises(m.header.SafeError):m.verify_status(status,self.binding,'1'*32,worker_pid=500,controller_pid=600,input_seal=CONTROLLER_SEAL,now=self.clock.wall())
        self.clock.advance(3600)
        with self.assertRaises(m.header.SafeError):m.verify_status(status,self.binding,'1'*32,worker_pid=500,controller_pid=600,input_seal=INPUT_SEAL,now=self.clock.wall())

    def test_new_challenge_invalidates_old_ready_message(self):
        old=self.ready();packet=self.admission(old);self.flow.status('2'*32,600)
        with self.assertRaises(m.header.SafeError):self.flow.bind_execution(packet)

    def test_ready_heartbeat_has_local_freshness_without_renewing_input_deadline(self):
        old=self.ready();packet=self.admission(old);deadline=self.flow._deadline
        self.clock.advance(m.LOCAL_READY_MAX_SECONDS+1)
        with self.assertRaises(m.header.SafeError):self.flow.bind_execution(packet)
        fresh=self.flow.status('3'*32,600);self.assertEqual(deadline,self.flow._deadline)
        self.assertTrue(self.flow.bind_execution(self.admission(fresh))['bound'])

    def test_no_BIND_before_READY_or_after_cancel(self):
        with self.assertRaises(m.header.SafeError):self.flow.bind_execution({})
        status=self.ready();packet=self.admission(status);self.flow.cancel(self.binding.input_id)
        with self.assertRaises(m.header.SafeError):self.flow.bind_execution(packet)
        self.assertFalse(self.flow._keys)

    def test_execution_permit_before_ready_expired_future_or_too_long_rejected(self):
        status=self.ready();now=self.clock.wall()
        for fields in [dict(issued_at=(now-timedelta(seconds=1)).isoformat()),
            dict(issued_at=(now+timedelta(seconds=1)).isoformat()),dict(expires_at=now.isoformat()),
            dict(expires_at=(now+timedelta(seconds=1801)).isoformat()),dict(issued_at=CANARY)]:
            with self.assertRaises(m.header.SafeError) as caught:self.flow.bind_execution(self.admission(status,**fields))
            self.assertNotIn(CANARY,str(caught.exception))

    def test_input_expiry_is_not_extended_by_execution_BIND(self):
        self.ready();self.clock.advance(3590);status=self.flow.status('2'*32,600)
        packet=self.admission(status,expires_at=(self.clock.wall()+timedelta(seconds=20)).isoformat())
        with self.assertRaises(m.header.SafeError):self.flow.bind_execution(packet)
        self.flow.bind_execution(self.admission(status));self.clock.advance(10)
        self.assertEqual(self.flow.poll(),'EXPIRED');self.assertFalse(self.flow._keys)

    def test_permit_cannot_precede_latest_READY_even_with_unexpired_window(self):
        self.ready();self.clock.advance(60);status=self.flow.status('2'*32,600)
        old=(self.clock.wall()-timedelta(seconds=30)).isoformat()
        with self.assertRaises(m.header.SafeError):self.flow.bind_execution(self.admission(status,issued_at=old))
        self.assertTrue(self.flow.bind_execution(self.admission(status))['bound'])

    def test_READY_wall_clock_failure_clears_model_credentials(self):
        self.ready();self.flow._wall=lambda:None
        with self.assertRaises(m.header.SafeError):self.flow.status('2'*32,600)
        self.assertEqual(self.flow.poll(),'CLOCK_FAILED');self.assertFalse(self.flow._keys)

    def test_bound_owner_window_expiry_clears_keys(self):
        status=self.ready();self.flow.bind_execution(self.admission(status));self.clock.advance(1800)
        self.assertEqual(self.flow.poll(),'EXPIRED');self.assertFalse(self.flow._keys)

    def test_finish_is_claim_bound_and_terminal(self):
        status=self.ready();self.flow.bind_execution(self.admission(status))
        with self.assertRaises(m.header.SafeError):self.flow.finish('f'*64)
        self.flow.finish('c'*64);self.assertEqual(self.flow.poll(),'CONSUMED');self.assertFalse(self.flow._keys)
        with self.assertRaises(m.header.SafeError):self.flow.bind_execution(self.admission(status))

    def test_clock_regression_does_not_renew_lease_or_rewrite_terminal(self):
        self.ready();self.clock.advance(10);self.flow.poll();self.clock.n=0
        self.assertEqual(self.flow.poll(),'CLOCK_FAILED');self.assertFalse(self.flow._keys)
        self.clock.advance(1000);self.assertEqual(self.flow.poll(),'CLOCK_FAILED')

    def test_wall_clock_regression_cannot_backdate_execution(self):
        status=self.ready();self.clock.at-=timedelta(hours=1)
        with self.assertRaises(m.header.SafeError):self.flow.bind_execution(self.admission(status))

    def test_wrong_context_cancellation_does_not_clear_another_input(self):
        self.ready()
        with self.assertRaises(m.header.SafeError):self.flow.cancel('10000000-0000-4000-8000-000000000999')
        self.assertEqual(self.flow.poll(),'READY')

    def test_live_permission_or_provenance_flip_not_accepted(self):
        status=self.ready()
        for update in [{'source':'LIVE'},{'live_allowed':True},{'runtime_gate':True}]:
            with self.assertRaises(m.header.SafeError):self.flow.bind_execution(self.admission(status,**update))

    def test_old_consumed_execution_ID_is_not_reused(self):
        for run_id in m.CONSUMED_IDS:
            with self.assertRaises(m.header.SafeError):binding(run_id=run_id)

    def test_monotonic_or_wall_clock_errors_do_not_keep_credentials(self):
        self.ready();self.flow._mono=lambda:float('nan');self.assertEqual(self.flow.poll(),'CLOCK_FAILED');self.assertFalse(self.flow._keys)
        with self.assertRaises(m.header.SafeError):self.flow.submit(KEYS)

    def test_model_cannot_export_keys_or_create_live_claim(self):
        status=self.ready();result=self.flow.bind_execution(self.admission(status))
        self.assertNotIn(CANARY,m.s.canonical(result).decode())
        self.assertFalse(result['live_allowed']);self.assertFalse(hasattr(self.flow,'export_keys'))


if __name__=='__main__':unittest.main()
