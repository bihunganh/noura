from datetime import datetime,timezone,timedelta
from copy import deepcopy
import getpass
import json
import threading
import unittest
import warnings
from unittest.mock import Mock,patch

from d1_key_worker_offline_v01 import KeyWorker,FLAGS
import d1_worker_link_offline_v01 as link


class Clock:
    def __init__(self):self.at=100.;self.wall=datetime(2026,12,9,tzinfo=timezone.utc)
    def mono(self):return self.at
    def now(self):return self.wall
    def advance(self,seconds):self.at+=seconds;self.wall+=timedelta(seconds=seconds)


def worker(clock=None,parent=lambda:True):
    clock=Clock() if clock is None else clock
    return KeyWorker('SYNTHETIC-unit','1'*64,'2'*64,parent_pid=10,worker_pid=20,
        monotonic=clock.mono,wall=clock.now,parent_alive=parent),clock


def admission(flow,clock):
    status=flow.status('a'*32)
    return {'kind':'SYNTHETIC_WORKER_ADMISSION_ONLY','run':flow.run,'capsule_sha256':flow.capsule_sha,
        'scope_sha256':flow.scope_sha,'parent_pid':10,'worker_pid':20,'challenge':'a'*32,
        'ready_sha256':link.digest(status),'metadata_sha256':'3'*64,
        'metadata_observed_at':clock.now().isoformat(),'issued_at':clock.now().isoformat(),
        'expires_at':(clock.now()+timedelta(seconds=1800)).isoformat(),'live_allowed':False}


class Tests(unittest.TestCase):
    def test_no_TTY_rejects_before_reader_is_called(self):
        flow,clock=worker();reader=Mock(side_effect=AssertionError('PROMPT'))
        result=flow.collect_hidden(reader,tty=False);reader.assert_not_called()
        self.assertEqual(result['state'],'REJECTED');self.assertEqual(flow._keys,{})

    def test_fake_hidden_reader_two_prompts_keys_remain_only_in_private_state(self):
        flow,clock=worker();reader=Mock(side_effect=['sbp_SYNTHETIC_CANARY','sb_secret_SYNTHETIC_CANARY'])
        result=flow.collect_hidden(reader,tty=True)
        self.assertEqual(reader.call_count,2);self.assertEqual(result['state'],'READY')
        self.assertNotIn('SYNTHETIC_CANARY',json.dumps(result)+repr(flow))
        self.assertTrue(all(result[x] is False for x in FLAGS));flow.close();self.assertFalse(flow._keys)

    def test_echo_warning_bad_headers_and_reader_error_clear_without_raw_error(self):
        def warning(_):warnings.warn('SYNTHETIC_PRIVATE_ERROR',getpass.GetPassWarning);return 'sbp_SYNTHETIC'
        for reader in [warning,Mock(side_effect=ValueError('SYNTHETIC_PRIVATE_ERROR')),
                       Mock(side_effect=['sbp_BAD\n','sb_secret_SYNTHETIC'])]:
            flow,clock=worker();result=flow.collect_hidden(reader,tty=True)
            self.assertEqual(result['state'],'REJECTED');self.assertFalse(flow._keys)
            self.assertNotIn('SYNTHETIC_PRIVATE_ERROR',json.dumps(result))

    def test_late_reader_after_cancel_cannot_resurrect_keys_or_ready(self):
        flow,clock=worker();entered=threading.Event();release=threading.Event()
        def reader(_):entered.set();release.wait(3);return 'sbp_SYNTHETIC_CANARY'
        thread=threading.Thread(target=flow.collect_hidden,args=(reader,),kwargs={'tty':True});thread.start()
        self.assertTrue(entered.wait(2));flow.close();release.set();thread.join(3)
        self.assertFalse(thread.is_alive());self.assertEqual(flow.poll(),'CLOSED');self.assertFalse(flow._keys)

    def test_parent_death_input_expiry_and_bad_monotonic_clear_keys(self):
        alive=[True];flow,clock=worker(parent=lambda:alive[0]);flow.collect_synthetic();alive[0]=False
        self.assertEqual(flow.poll(),'PARENT_GONE');self.assertFalse(flow._keys)
        flow,clock=worker();flow.collect_synthetic();clock.advance(3600)
        self.assertEqual(flow.poll(),'EXPIRED');self.assertFalse(flow._keys)
        flow,clock=worker();flow.collect_synthetic();clock.at=float('nan')
        self.assertEqual(flow.poll(),'CLOCK_FAILED');self.assertFalse(flow._keys)

    def test_bound_status_is_not_network_or_migration_permission(self):
        flow,clock=worker();flow.collect_synthetic();bound=flow.bind(admission(flow,clock))
        self.assertTrue(bound['bound']);self.assertTrue(all(bound[x] is False for x in FLAGS))
        result=flow.http_observation('REST_CONFIG_PRE','4'*64,'3'*64)
        self.assertTrue(all(result[x] is False for x in FLAGS));self.assertNotIn('WORKER_CANARY',json.dumps(result))
        for slot in ('APPLY_DENY','APPLY_RPC','BUCKET_CREATE','AUTH_LOGIN'):
            with self.assertRaises(Exception):flow.http_observation(slot,'4'*64,'3'*64)

    def test_crossbinding_old_ready_stale_metadata_and_lifetime_extension_rejected(self):
        changes=[{'run':'SYNTHETIC-other'},{'parent_pid':11},{'worker_pid':20.0},{'scope_sha256':'f'*64},
            {'ready_sha256':'0'*64},{'live_allowed':True},{'metadata_sha256':'not-hash'},
            {'metadata_observed_at':'2026-12-08T00:00:00Z'},
            {'expires_at':'2026-12-10T00:00:00Z'}]
        for change in changes:
            flow,clock=worker();flow.collect_synthetic();value=admission(flow,clock);value.update(change)
            with self.assertRaises(Exception):flow.bind(value)
        flow,clock=worker();flow.collect_synthetic();value=admission(flow,clock);clock.advance(31)
        with self.assertRaises(Exception):flow.bind(value)

    def test_metadata_drift_replay_and_late_results_do_not_renew_slot(self):
        flow,clock=worker();flow.collect_synthetic();flow.bind(admission(flow,clock))
        with self.assertRaises(Exception):flow.http_observation('REST_CONFIG_PRE','4'*64,'0'*64)
        flow.http_observation('REST_CONFIG_PRE','4'*64,'3'*64)
        with self.assertRaises(Exception):flow.http_observation('REST_CONFIG_PRE','4'*64,'3'*64)
        clock.advance(301)
        with self.assertRaises(Exception):flow.http_observation('STORAGE_CONFIG_PRE','5'*64,'3'*64)
        # Bounded postflight can still observe; this never grants mutation or extends expiry.
        self.assertFalse(flow.http_observation('REST_CONFIG_POST','6'*64,'3'*64)['live_allowed'])
        clock.advance(1500);self.assertEqual(flow.poll(),'EXPIRED');self.assertFalse(flow._keys)

    def test_no_socket_connect_or_actual_getpass_during_synthetic_collection(self):
        flow,clock=worker()
        with patch('socket.socket.connect',side_effect=AssertionError('NETWORK')),patch('getpass.getpass',side_effect=AssertionError('REAL_INPUT')):
            flow.collect_synthetic();flow.bind(admission(flow,clock))
            self.assertFalse(flow.http_observation('BUCKET_PRE','4'*64,'3'*64)['provider_verified'])


if __name__=='__main__':unittest.main()
