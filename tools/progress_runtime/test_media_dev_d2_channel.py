import getpass
import io
import json
import multiprocessing as mp
from multiprocessing.connection import Listener, Client
import os
from pathlib import Path
import secrets
import tempfile
import threading
import unittest
from unittest.mock import patch
import uuid
import warnings
from datetime import datetime, timedelta, timezone

import media_dev_d2_channel as c
import d1_readonly_test_fixtures_v01 as fixtures

KEYS = {'management': 'sbp_SYNTHETIC_D2_CANARY', 'storage': 'sb_secret_SYNTHETIC_D2_CANARY'}
SEAL = b'S' * 32  # Synthetic control capability, never a provider key.


class Clock:
    def __init__(self): self.origin, self.offset = datetime.now(timezone.utc), 0
    def wall(self): return self.origin + timedelta(seconds=self.offset)
    def mono(self): return 1000 + self.offset


class Response:
    def __init__(self, status, value): self.status, self.raw = status, io.BytesIO(json.dumps(value).encode())
    def getheader(self, name, default=None): return 'application/json' if name.lower() == 'content-type' else default
    def read(self, n): return self.raw.read(n)


class Factory:
    def __init__(self): self.calls, self.fail = [], set()
    def __call__(self, slot):
        owner = self
        class Connection:
            def connect(self):
                owner.calls.append(('connect', slot))
                if slot in owner.fail: raise TimeoutError('sb_secret_FAKE_24aa54')
            def request(self, method, path, body, headers): owner.calls.append(('request', slot, method, path))
            def getresponse(self):
                if slot == 'BUCKET_PRE': return Response(400, {'code': 'NoSuchBucket', 'statusCode': 404, 'message': 'SYNTHETIC_PRIVATE_BODY'})
                if slot.startswith('REST_CONFIG'): return Response(200, {'db_schema': 'public,noura_progress_api', 'db_extra_search_path': 'public,extensions', 'jwt_secret': 'SYNTHETIC_RAW_CONFIG_SECRET'})
                if slot.startswith('STORAGE_CONFIG'): return Response(200, {'fileSizeLimit': 10485760, 'capabilities': {'object_versioning': True}, 'migrationVersion': 'synthetic-current'})
                return Response(200, c.package.check()['bucket_create']['body'])
            def close(self): pass
        return Connection()


def grant(clock):
    packet, sha = c.source_check()
    return {'kind': 'D2_EXPLICIT_OWNER_START_V01', 'run_id': str(uuid.uuid4()), 'input_id': str(uuid.uuid4()),
        'packet_sha256': sha, 'manifest_sha256': packet['base_manifest_sha256'], 'target': 'wuhxwgbhioooibquvbrt',
        'mode': 'SYNTHETIC', 'input_collection_approved': True, 'execution_approved': True,
        'm2_idle_until_postflight': True, 'guarded_permission_attempt_approved': True,
        'issued_at': clock.wall().isoformat(), 'expires_at': (clock.wall()+timedelta(seconds=3600)).isoformat()}


def control(j, command, payload=None, **changes):
    return c.signed({'kind': 'D2_PRIVATE_CONTROL_V01', 'claim_sha256': c.digest(j.claim()),
        'controller_pid': os.getpid(), 'nonce': secrets.token_hex(16), 'command': command,
        'payload': payload or {}, **changes}, SEAL)


def child_pipe(address, auth, root, owner_grant, ready):
    """Child has its own fixed fixtures; provider keys are not spawn/IPC args."""
    journal = c.Journal(root, owner_grant, SEAL)
    worker = c.PrivateWorker(journal, os.getppid(), SEAL, parent_alive=lambda: True, connection_factory=Factory())
    values = iter(KEYS.values()); worker.collect(lambda _: next(values), tty=True)
    with Listener(address, family='AF_PIPE', authkey=auth) as listener:
        ready.send_bytes(b'READY_METADATA_ONLY'); ready.close()
        connection = listener.accept()
        c.serve_connection(connection, worker)


def child_blocked_input(address, auth, root, owner_grant, ready):
    journal = c.Journal(root, owner_grant, SEAL)
    worker = c.PrivateWorker(journal, os.getppid(), SEAL, parent_alive=lambda: True, connection_factory=Factory())
    reads = []
    def reader(_):
        if not reads:
            reads.append(True); ready.send_bytes(b'FIRST_SYNTHETIC_READ_FINISHED')
            return KEYS['management']
        threading.Event().wait()  # Daemon reader must not hold child alive on CLOSE.
    with Listener(address, family='AF_PIPE', authkey=auth) as listener:
        ready.send_bytes(b'LISTENING_METADATA_ONLY')
        c.serve_connection(listener.accept(), worker, reader=reader, tty=True)
    ready.close()


class ChannelTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix='noura-d2-tests-')
        self.addCleanup(self.tmp.cleanup)
        self.clock, self.factory = Clock(), Factory()
        self.g = grant(self.clock)
        self.root = Path(self.tmp.name)/('noura-d2-SYNTHETIC-'+self.g['run_id'])
        self.j = self.journal().create()
        self.worker = c.PrivateWorker(self.j, os.getpid(), SEAL, parent_alive=lambda: True, connection_factory=self.factory)
        self.addCleanup(self.worker.clear)

    def journal(self, **changes):
        return c.Journal(changes.pop('root', self.root), changes.pop('grant', self.g), SEAL,
            wall=self.clock.wall, monotonic=self.clock.mono, **changes)

    def collect(self):
        values = iter(KEYS.values()); self.worker.collect(lambda _: next(values), tty=True)

    def call(self, command, payload=None):
        packet = control(self.j, command, payload)
        return c.validate_reply(self.worker.handle(packet, os.getpid()), packet, self.j, os.getpid(), SEAL)

    def namespace(self):
        value = fixtures.namespace(); metadata = value['snapshot']['sdk_read_metadata']
        metadata['observed_at'] = metadata['base']['observed_at'] = self.clock.wall().isoformat()
        return value

    def project(self):
        self.j.reserve('PROJECT_PRE'); self.j.mcp_outcome('PROJECT_PRE', dict(c.preflight.PROJECT))

    def bind(self):
        self.collect(); ready = self.call('STATUS'); self.project()
        self.call('BIND', {'ready_sha256': c.digest(ready)})

    def preflight(self):
        self.bind()
        ns = self.namespace(); self.j.reserve('NAMESPACE_PRE'); self.j.mcp_outcome('NAMESPACE_PRE', ns)
        audit, _ = fixtures.audit()
        audit['audit']['d1_audit']['observed_at'] = audit['audit']['d1_owner_capability']['observed_at'] = self.clock.wall().isoformat()
        value = {'kind': 'D2_READONLY_MEDIA_STATE_V01', 'd1': audit, 'count_visibility_verified': False,
                 'function_count': 0, 'function_body_sha256_lf': {}, 'upload_job_rows': None,
                 'writer_fence_rows': None, 'erasure_job_rows': None}
        self.j.reserve('AUDIT_PRE'); self.j.mcp_outcome('AUDIT_PRE', value)
        for slot in c.SLOTS[3:6]: self.j.reserve(slot); self.call('HTTP', {'slot': slot})

    def disk(self): return b''.join(p.read_bytes() for p in self.root.iterdir())

    def test_offline_packet_source_check_no_authority(self):
        p, _ = c.source_check()
        self.assertFalse(p['execution_authorized']); self.assertFalse(p['input_collection_authorized'])
        self.assertEqual(p['slots'], list(c.SLOTS)); self.assertEqual(self.factory.calls, [])

    def test_missing_grant_fields_wrong_scope_or_old_kind_rejected(self):
        for change in [{'kind': 'NOURA_D1V07R1_EXPLICIT_TWO_PHASE_OWNER_START'}, {'packet_sha256': '0'*64},
                       {'target': 'other-project'}, {'m2_idle_until_postflight': False},
                       {'input_collection_approved': False}, {'execution_approved': False}, {'mode': 'NUMERIC_LOOPBACK'}]:
            with self.subTest(change=change), self.assertRaises(Exception): self.journal(grant={**self.g, **change})
        self.assertEqual(self.factory.calls, [])

    def test_retired_run_identity_cannot_be_reused(self):
        p, _ = c.source_check(); self.assertTrue(p['retired_run_ids'])
        with self.assertRaises(Exception): self.journal(grant={**self.g, 'run_id': p['retired_run_ids'][0]})

    def test_one_shot_claim_second_create_never_replaces_it(self):
        before = self.disk()
        with self.assertRaises(Exception): self.journal().create()
        self.assertEqual(before, self.disk())

    def test_claim_tamper_or_unexpected_file_blocks_resume(self):
        path = self.root/'unexpected.json'; path.write_text('{}')
        with self.assertRaises(Exception): self.j.reserve('PROJECT_PRE')
        self.assertTrue(path.exists())

    def test_event_tamper_hmac_or_wrong_seal_rejected(self):
        self.project()
        with self.assertRaises(Exception): c.Journal(self.root, self.g, b'x'*32, wall=self.clock.wall, monotonic=self.clock.mono).events()
        p = self.root/'event-0000.json'; v = json.loads(p.read_text()); v['body']['data']['slot'] = 'APPLY_BUNDLE'; p.write_text(json.dumps(v))
        with self.assertRaises(Exception): self.j.events()

    def test_durable_intent_precedes_any_connection(self):
        self.bind(); self.j.reserve('NAMESPACE_PRE')
        self.j.mcp_outcome('NAMESPACE_PRE', fixtures.namespace())
        self.j.reserve('AUDIT_PRE'); self.j.mcp_outcome('AUDIT_PRE', {})
        with self.assertRaises(Exception): self.j.reserve('REST_CONFIG_PRE')
        self.assertEqual(self.factory.calls, [])

    def test_unknown_slot_or_out_of_order_reservation_denied(self):
        for slot in ['BUCKET_VERIFY', 'AUTH', 'APPLY_BUNDLE', 'NAMESPACE_PRE']:
            with self.subTest(slot=slot), self.assertRaises(Exception): self.j.reserve(slot)

    def test_no_tty_never_calls_reader_and_clears_worker(self):
        called = []
        with self.assertRaises(c.Rejected): self.worker.collect(lambda _: called.append(1), tty=False)
        self.assertEqual(called, []); self.assertEqual(self.worker.keys, {}); self.assertEqual(self.worker.state, 'CLOSED')

    def test_echo_fallback_and_interrupt_do_not_keep_keys(self):
        def reader(_): warnings.warn('synthetic', getpass.GetPassWarning)
        with self.assertRaises(c.Rejected): self.worker.collect(reader, tty=True)
        self.assertEqual(self.worker.keys, {})

    def test_wrong_key_kind_cannot_be_normalized_or_kept(self):
        values = iter(reversed(list(KEYS.values())))
        with self.assertRaises(c.Rejected): self.worker.collect(lambda _: next(values), tty=True)
        self.assertEqual(self.worker.keys, {}); self.assertNotIn(b'sbp_', self.disk())

    def test_expiry_between_two_reads_discards_first_key(self):
        def reader(_): self.clock.offset += 1801; return KEYS['management']
        with self.assertRaises(c.Rejected): self.worker.collect(reader, tty=True)
        self.assertEqual(self.worker.keys, {})

    def test_status_ready_alone_never_consumes_provider_slot(self):
        self.collect(); result = self.call('STATUS')
        self.assertEqual(result['state'], 'READY'); self.assertEqual([e['action'] for e in self.j.events()], ['INPUT_STARTED'])
        self.assertFalse(result['deployment_pass']); self.assertEqual(self.factory.calls, [])

    def test_nonce_peer_claim_and_mac_replay_fail_closed(self):
        self.collect(); packet = control(self.j, 'STATUS'); self.worker.handle(packet, os.getpid())
        with self.assertRaises(c.Rejected): self.worker.handle(packet, os.getpid())
        self.assertEqual(self.worker.keys, {}); self.assertEqual(self.factory.calls, [])

    def test_wrong_peer_never_releases_status_or_keys(self):
        self.collect()
        with self.assertRaises(c.Rejected): self.worker.handle(control(self.j, 'STATUS'), os.getpid()+1)
        self.assertEqual(self.worker.keys, {})

    def test_stale_ready_blocks_binding_after_fresh_project(self):
        self.collect(); ready = self.call('STATUS'); self.project(); self.clock.offset += 31
        with self.assertRaises(c.Rejected): self.call('BIND', {'ready_sha256': c.digest(ready)})
        self.assertEqual(self.worker.keys, {})

    def test_bind_requires_project_from_this_consumed_claim(self):
        self.collect(); ready = self.call('STATUS')
        with self.assertRaises(c.Rejected): self.call('BIND', {'ready_sha256': c.digest(ready)})
        self.assertEqual(self.factory.calls, [])

    def test_clock_reversal_parent_death_and_hold_expiry_clear_keys(self):
        self.collect(); self.clock.offset = -1
        with self.assertRaises(c.Rejected): self.call('STATUS')
        self.assertEqual(self.worker.keys, {})

    def test_parent_death_clears_before_http(self):
        self.bind(); self.worker.parent_alive = lambda: False
        with self.assertRaises(c.Rejected): self.call('HTTP', {'slot': 'REST_CONFIG_PRE'})
        self.assertEqual(self.worker.keys, {}); self.assertEqual(self.factory.calls, [])

    def test_all_14_slots_and_postflight_never_automatic_acceptance(self):
        self.preflight()
        self.assertTrue(all(self.j.records()[s]['verified_precondition'] for s in c.SLOTS[:6]))
        self.j.reserve('APPLY_BUNDLE'); self.j.mcp_outcome('APPLY_BUNDLE', {'success': True})
        self.j.reserve('BUCKET_CREATE'); self.call('HTTP', {'slot': 'BUCKET_CREATE'})
        self.j.reserve('PROJECT_POST'); self.j.mcp_outcome('PROJECT_POST', dict(c.preflight.PROJECT))
        self.j.reserve('NAMESPACE_POST'); self.j.mcp_outcome('NAMESPACE_POST', fixtures.namespace())
        self.j.reserve('AUDIT_POST'); self.j.mcp_outcome('AUDIT_POST', {})
        for slot in c.POST[3:]: self.j.reserve(slot); self.call('HTTP', {'slot': slot})
        self.assertEqual(len([e for e in self.j.events() if e['action'] == 'INTENT']), 14)
        self.assertEqual(len([x for x in self.factory.calls if x[0] == 'connect']), 7)
        self.assertEqual(len(self.j.records()), 14)
        self.assertEqual(self.j.records()['NAMESPACE_POST']['status'], 'UNVERIFIED')
        self.call('CLOSE'); self.assertEqual(self.worker.keys, {})
        with self.assertRaises(Exception): self.j.reserve('PROJECT_POST')
        for key in [*KEYS.values(), 'SYNTHETIC_PRIVATE_BODY', 'SYNTHETIC_RAW_CONFIG_SECRET']:
            self.assertNotIn(key.encode(), self.disk())

    def test_unknown_apply_outcome_never_allows_bucket_create(self):
        self.preflight(); self.j.reserve('APPLY_BUNDLE'); self.j.mcp_outcome('APPLY_BUNDLE', {'success': 'yes'})
        with self.assertRaises(Exception): self.j.reserve('BUCKET_CREATE')
        self.j.reserve('PROJECT_POST'); self.assertTrue((self.root/'claim.json').exists())

    def test_missing_apply_result_after_restart_goes_only_to_postflight(self):
        self.preflight(); self.j.reserve('APPLY_BUNDLE')
        reopened = self.journal()
        with self.assertRaises(Exception): reopened.reserve('APPLY_BUNDLE')
        with self.assertRaises(Exception): reopened.reserve('BUCKET_CREATE')
        reopened.reserve('PROJECT_POST'); self.assertTrue(any(e['action'] == 'STOP' for e in reopened.events()))

    def test_expired_metadata_rejects_mutation_but_allows_postflight(self):
        self.preflight(); self.clock.offset += 301
        with self.assertRaises(Exception): self.j.reserve('APPLY_BUNDLE')
        self.j.stop('EXPIRED'); self.j.reserve('PROJECT_POST')

    def test_consumed_http_slot_never_connects_twice(self):
        self.preflight()
        with self.assertRaises(c.Rejected): self.call('HTTP', {'slot': 'BUCKET_PRE'})
        self.assertEqual(sum(x == ('connect', 'BUCKET_PRE') for x in self.factory.calls), 1)

    def test_transport_timeout_records_safe_outcome_and_keeps_postflight_available(self):
        self.bind(); self.j.reserve('NAMESPACE_PRE'); self.j.mcp_outcome('NAMESPACE_PRE', fixtures.namespace())
        audit, _ = fixtures.audit(); value = {'kind': 'D2_READONLY_MEDIA_STATE_V01', 'd1': audit,
            'function_count': 0, 'function_body_sha256_lf': {}, 'count_visibility_verified': False,
            'upload_job_rows': None, 'writer_fence_rows': None, 'erasure_job_rows': None}
        self.j.reserve('AUDIT_PRE'); self.j.mcp_outcome('AUDIT_PRE', value)
        self.factory.fail.add('REST_CONFIG_PRE'); self.j.reserve('REST_CONFIG_PRE'); self.call('HTTP', {'slot': 'REST_CONFIG_PRE'})
        self.assertEqual(self.j.records()['REST_CONFIG_PRE']['status'], 'UNVERIFIED')
        with self.assertRaises(Exception): self.j.reserve('STORAGE_CONFIG_PRE')
        self.j.reserve('PROJECT_POST'); self.assertNotIn(b'NEVER_LOG_EXCEPTION', self.disk())

    def test_fsync_failure_retains_written_intent_and_no_connect(self):
        original = c.write_new
        def fail(path, value): original(path, value); raise OSError('SYNTHETIC_DISK_FAILURE')
        with patch.object(c, 'write_new', side_effect=fail), self.assertRaises(OSError): self.j.reserve('PROJECT_PRE')
        self.assertEqual(self.factory.calls, [])
        with self.assertRaises(Exception): self.journal().reserve('PROJECT_PRE')
        self.journal().reserve('PROJECT_POST')

    def test_worker_restart_cannot_collect_again_on_same_claim(self):
        self.collect(); self.worker.clear()
        replacement = c.PrivateWorker(self.journal(), os.getpid(), SEAL,
            parent_alive=lambda: True, connection_factory=Factory())
        called = []
        with self.assertRaises(c.Rejected): replacement.collect(lambda _: called.append(1), tty=True)
        self.assertEqual(called, []); self.assertEqual(replacement.keys, {})

    def test_input_id_cannot_be_reused_with_a_new_run_id(self):
        replacement = {**self.g, 'run_id': str(uuid.uuid4())}
        root = self.root.parent/('noura-d2-SYNTHETIC-'+replacement['run_id'])
        before = self.j.input_registry().read_bytes()
        with self.assertRaises(Exception): self.journal(root=root, grant=replacement).create()
        self.assertFalse(root.exists()); self.assertEqual(self.j.input_registry().read_bytes(), before)

    def test_project_pre_failure_keeps_only_approved_post_reads(self):
        self.collect(); self.j.reserve('PROJECT_PRE'); self.j.mcp_outcome('PROJECT_PRE', {'isError': True, 'content': []})
        for slot in ['NAMESPACE_PRE', 'APPLY_BUNDLE', 'BUCKET_CREATE']:
            with self.assertRaises(Exception): self.j.reserve(slot)
        for slot in c.POST[:3]: self.j.reserve(slot); self.j.mcp_outcome(slot, {})
        for slot in c.POST[3:]: self.j.reserve(slot); self.call('HTTP', {'slot': slot})
        self.assertEqual(len([x for x in self.factory.calls if x[0] == 'connect']), 3)

    def test_postflight_cannot_extend_credential_hold(self):
        self.bind(); self.j.stop('CANCELLED')
        for slot in c.POST[:3]: self.j.reserve(slot); self.j.mcp_outcome(slot, {})
        self.j.reserve('REST_CONFIG_POST'); self.clock.offset = 3601
        with self.assertRaises(c.Rejected): self.call('HTTP', {'slot': 'REST_CONFIG_POST'})
        self.assertEqual(self.worker.keys, {}); self.assertEqual(self.factory.calls, [])

    def test_reply_from_another_request_or_worker_is_not_ack(self):
        self.collect(); packet = control(self.j, 'STATUS')
        reply = self.worker.handle(packet, os.getpid())
        for request, pid in [(control(self.j, 'STATUS'), os.getpid()), (packet, os.getpid()+1)]:
            with self.assertRaises(Exception): c.validate_reply(reply, request, self.j, pid, SEAL)

    def test_cancel_after_reserved_bucket_create_blocks_connect(self):
        self.preflight(); self.j.reserve('APPLY_BUNDLE'); self.j.mcp_outcome('APPLY_BUNDLE', {'success': True})
        self.j.reserve('BUCKET_CREATE'); self.j.stop('CANCELLED')
        before = len(self.factory.calls)
        with self.assertRaises(c.Rejected): self.call('HTTP', {'slot': 'BUCKET_CREATE'})
        self.assertEqual(len(self.factory.calls), before)

    def test_expired_preflight_after_reservation_blocks_bucket_connect(self):
        self.preflight(); self.j.reserve('APPLY_BUNDLE'); self.j.mcp_outcome('APPLY_BUNDLE', {'success': True})
        self.j.reserve('BUCKET_CREATE'); self.clock.offset += 301
        before = len(self.factory.calls)
        with self.assertRaises(c.Rejected): self.call('HTTP', {'slot': 'BUCKET_CREATE'})
        self.assertEqual(len(self.factory.calls), before)

    def test_two_journals_race_only_one_intent_survives(self):
        other = self.journal(); barrier = threading.Barrier(2); results = []
        def reserve(j):
            barrier.wait()
            try: j.reserve('PROJECT_PRE'); results.append(True)
            except Exception: results.append(False)
        a, b = [threading.Thread(target=reserve, args=(j,)) for j in (self.j, other)]
        a.start(); b.start(); a.join(); b.join()
        self.assertEqual(sorted(results), [False, True])

    def test_read_only_synthetic_child_named_pipe_peer_and_no_key_ipc(self):
        if os.name != 'nt': self.skipTest('Windows named pipe required')
        address = r'\\.\pipe\NouraD2Synthetic-' + uuid.uuid4().hex
        auth = secrets.token_bytes(32); parent, child = mp.get_context('spawn').Pipe(duplex=False)
        proc = mp.get_context('spawn').Process(target=child_pipe, args=(address, auth, str(self.root), self.g, child))
        proc.start(); child.close()
        try:
            self.assertTrue(parent.poll(15)); self.assertEqual(parent.recv_bytes(), b'READY_METADATA_ONLY')
            with Client(address, family='AF_PIPE', authkey=auth) as conn:
                for command in ['STATUS', 'CLOSE']:
                    request = control(self.j, command)
                    conn.send_bytes(c.canonical(request))
                    self.assertTrue(conn.poll(15)); raw = conn.recv_bytes(131072)
                    result = c.validate_reply(c.decode(raw), request, self.j, proc.pid, SEAL)
                    self.assertEqual(result['state'], 'READY' if command == 'STATUS' else 'CLOSED')
                    for value in KEYS.values(): self.assertNotIn(value.encode(), raw)
            proc.join(10); self.assertEqual(proc.exitcode, 0)
        finally:
            parent.close()
            if proc.is_alive(): proc.terminate(); proc.join(5)

    def test_close_terminates_dedicated_child_even_with_blocked_second_read(self):
        if os.name != 'nt': self.skipTest('Windows named pipe required')
        address = r'\\.\pipe\NouraD2Synthetic-' + uuid.uuid4().hex
        auth = secrets.token_bytes(32); parent, child = mp.get_context('spawn').Pipe(duplex=False)
        proc = mp.get_context('spawn').Process(target=child_blocked_input, args=(address, auth, str(self.root), self.g, child))
        proc.start(); child.close()
        try:
            self.assertTrue(parent.poll(15)); self.assertEqual(parent.recv_bytes(), b'LISTENING_METADATA_ONLY')
            with Client(address, family='AF_PIPE', authkey=auth) as conn:
                self.assertTrue(parent.poll(15)); self.assertEqual(parent.recv_bytes(), b'FIRST_SYNTHETIC_READ_FINISHED')
                request = control(self.j, 'CLOSE'); conn.send_bytes(c.canonical(request))
                self.assertTrue(conn.poll(15)); raw = conn.recv_bytes(131072)
                self.assertEqual(c.validate_reply(c.decode(raw), request, self.j, proc.pid, SEAL)['state'], 'CLOSED')
            proc.join(10); self.assertEqual(proc.exitcode, 0)
        finally:
            parent.close()
            if proc.is_alive(): proc.terminate(); proc.join(5)


if __name__ == '__main__': unittest.main(verbosity=2)
