"""Protocol/artifact/guard adversarial checks. Synthetic local files only."""
from copy import deepcopy
from dataclasses import asdict
from datetime import timedelta
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import d1_two_phase_launcher_v01 as c
import d1_two_phase_worker_v01 as w

INPUT = b'I' * 32
CONTROLLER = b'C' * 32
CANARY = 'SYNTHETIC_SECRET_NEVER_SERIALIZE'


class Fixture:
    def __init__(self):
        self.temporary = tempfile.TemporaryDirectory(prefix=c.PREFIX)
        self.binding = c.model.Binding(str(c.s.uuid.uuid4()), str(c.s.uuid.uuid4()), c.s.digest(c.CAPSULE), c.sha(c.s.read(c.CAPSULE)['source_sha256']))
        now = c.Clock().wall()
        scope = {'kind': 'SYNTHETIC_INPUT_ONLY_SCOPE', 'binding': asdict(self.binding), 'mode': c.MODE,
                 'created_at': now.isoformat(), 'expires_at': (now + timedelta(seconds=3600)).isoformat(), **c.FLAGS}
        self.proofs = c.Proofs(self.temporary.name, self.binding, c.sha(scope))
        self.proofs.write('input', scope)
        self.worker = w.Worker(self.binding, self.temporary.name, self.proofs.scope_sha, INPUT, CONTROLLER, 424242)
        self.sequence = 0

    def packet(self, command, payload=None, **changes):
        self.sequence += 1
        body = {'kind': 'OFFLINE_CONTROL_V01', 'binding': asdict(self.binding), 'controller_pid': 424242,
                'sequence': self.sequence, 'nonce': f'{self.sequence:032x}', 'command': command, 'payload': payload or {}}
        body.update(changes)
        return c.signed(body, INPUT)

    def call(self, command, payload=None):
        return c.verify(self.worker.handle(self.packet(command, payload), 424242), INPUT)['result']

    def ready(self):
        self.call('HELLO')
        self.call('COLLECT_SYNTHETIC')
        return self.call('STATUS', {'challenge': '1' * 32})

    def admission(self, status, *, duration=1800):
        now = self.worker.clock.wall()
        end = min(now + timedelta(seconds=duration), c.s.stamp(status['body']['input_expires_at']))
        self.permit = {'kind': 'SYNTHETIC_EXECUTION_PERMIT_NOT_OWNER_START', **self.proofs.context(),
                       'input_sha256': self.proofs.scope_sha, 'issued_at': now.isoformat(), 'expires_at': end.isoformat(),
                       'ready_status_sha256': c.sha(status['body'])}
        permit_sha = self.proofs.write('permit', self.permit)
        claim_sha = self.proofs.write('claim', {'kind': 'SYNTHETIC_EXECUTION_CLAIM_NOT_LIVE', **self.proofs.context(),
                     'input_sha256': self.proofs.scope_sha, 'permit_sha256': permit_sha, 'nonce': '2' * 32})
        body = {'kind': 'D1_EXECUTION_BINDING_OFFLINE_MODEL_V01', 'binding': asdict(self.binding),
                'worker_pid': os.getpid(), 'controller_pid': 424242, 'challenge': status['body']['challenge'],
                'ready_status_sha256': c.sha(status['body']), 'claim_sha256': claim_sha, 'owner_permit_sha256': permit_sha,
                'issued_at': now.isoformat(), 'expires_at': end.isoformat(), 'source': 'SYNTHETIC_OFFLINE',
                'live_allowed': False, 'runtime_gate': False}
        self.bound = permit_sha, claim_sha
        return c.signed(body, CONTROLLER)

    def preflight(self, **changes):
        body = {'kind': 'SYNTHETIC_IPC_PRECONDITIONS_NOT_D1_AUDIT', **self.proofs.context(),
                'permit_sha256': self.bound[0], 'claim_sha256': self.bound[1], 'observed_at': self.worker.clock.wall().isoformat()}
        body.update(changes)
        self.proofs.write('preflight', c.signed(body, CONTROLLER))
        return c.s.digest(self.proofs.path('preflight'))

    def bound_ready(self):
        self.call('BIND', self.admission(self.ready()))
        return self.preflight()

    def close(self):
        self.worker.clear()
        c.checked_root(self.temporary.name)
        self.temporary.cleanup()


class Tests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        c.check_sources()

    def setUp(self):
        self.f = Fixture()
        self.patch = patch.object(c, 'check_sources', return_value={})
        self.patch.start()

    def tearDown(self):
        self.patch.stop()
        self.f.close()

    def test_no_execution_artifacts_until_READY(self):
        self.assertEqual([p.name for p in self.f.proofs.root.iterdir()], ['SYNTHETIC-input.json'])
        self.f.ready()
        self.assertFalse(self.f.proofs.path('permit').exists())
        self.assertFalse(self.f.proofs.path('claim').exists())

    def test_same_process_handoff_is_private_and_synthetic(self):
        pre = self.f.bound_ready()
        with patch('socket.socket', side_effect=AssertionError('NO_NETWORK')):
            for slot in c.SLOTS:
                value = self.f.call('DISPATCH', {'slot': slot, 'preflight_sha256': pre})
                self.assertTrue(value['result']['diagnostic']['accepted'], slot)
        self.assertEqual(value['result']['diagnostic']['source'], 'SIMULATED')
        self.assertFalse(self.f.worker.flow._keys)
        for key in w.SYNTHETIC_KEYS.values():
            self.assertNotIn(key, c.canonical(value).decode())
            for path in self.f.proofs.root.iterdir():
                self.assertNotIn(key, path.read_text(encoding='utf-8'))

    def test_input_only_never_dispatches_even_with_fake_PRE_hash(self):
        self.f.ready()
        with self.assertRaises(c.header.SafeError):
            self.f.call('DISPATCH', {'slot': 'BUCKET_PRE', 'preflight_sha256': 'a' * 64})
        self.assertIsNone(self.f.worker.transport)

    def test_no_key_payload_is_accepted_over_control_channel(self):
        self.f.call('HELLO')
        with self.assertRaises(c.header.SafeError):
            self.f.call('COLLECT_SYNTHETIC', {'management': CANARY})
        self.assertFalse(self.f.worker.flow._keys)

    def test_kernel_peer_not_self_reported_pid(self):
        packet = self.f.packet('HELLO')
        with self.assertRaises(c.header.SafeError):
            self.f.worker.handle(packet, 424243)
        self.assertEqual(self.f.worker.sequence, 0)

    def test_wrong_binding_seal_sequence_and_extra_fields_rejected(self):
        original = self.f.packet('HELLO')
        variants = []
        for key, value in [('binding', {}), ('controller_pid', True), ('sequence', True), ('nonce', CANARY), ('raw_key', CANARY)]:
            body = deepcopy(original['body']);body[key] = value
            variants.append(c.signed(body, INPUT))
        wrong = deepcopy(original);wrong['seal'] = '0' * 64;variants.append(wrong)
        for packet in variants:
            with self.assertRaises(c.header.SafeError) as err:
                self.f.worker.handle(packet, 424242)
            self.assertNotIn(CANARY, str(err.exception))

    def test_command_replay_cannot_repeat_collection(self):
        packet = self.f.packet('HELLO')
        self.f.worker.handle(packet, 424242)
        with self.assertRaises(c.header.SafeError):
            self.f.worker.handle(packet, 424242)

    def test_reused_nonce_with_new_sequence_is_rejected(self):
        old = self.f.packet('HELLO');self.f.worker.handle(old, 424242)
        packet = self.f.packet('COLLECT_SYNTHETIC', nonce=old['body']['nonce'])
        with self.assertRaises(c.header.SafeError):self.f.worker.handle(packet, 424242)
        self.assertFalse(self.f.worker.flow._keys)

    def test_bounded_control_sequence_cannot_wrap_or_grow_unbounded(self):
        self.f.worker.sequence = self.f.sequence = 256
        with self.assertRaises(c.header.SafeError):self.f.call('HELLO')

    def test_FINISH_is_claim_bound_and_consumes_once(self):
        self.f.bound_ready()
        with self.assertRaises(c.header.SafeError):self.f.call('FINISH', {'claim_sha256': 'f' * 64})
        value = self.f.call('FINISH', {'claim_sha256': self.f.bound[1]})
        self.assertEqual(value['kind'], 'OFFLINE_WORKER_CONSUMED')
        self.assertEqual(self.f.worker.flow.poll(), 'CONSUMED')
        self.assertFalse(self.f.worker.flow._keys)
        with self.assertRaises(c.header.SafeError):self.f.call('STATUS', {'challenge': 'f' * 32})

    def test_wrong_package_cannot_start_worker(self):
        wrong = c.model.Binding(str(c.s.uuid.uuid4()), str(c.s.uuid.uuid4()), 'a' * 64, 'b' * 64)
        with self.assertRaises(c.header.SafeError):
            w.Worker(wrong, self.f.temporary.name, self.f.proofs.scope_sha, INPUT, CONTROLLER, 424242)

    def test_input_seal_cannot_authorize_BIND(self):
        admission = self.f.admission(self.f.ready())
        with self.assertRaises(c.header.SafeError):
            self.f.call('BIND', c.signed(admission['body'], INPUT))
        self.assertIsNone(self.f.worker.bound)

    def test_opaque_hashes_do_not_replace_execution_files(self):
        admission = self.f.admission(self.f.ready())
        self.f.proofs.path('claim').unlink()
        with self.assertRaises(Exception):
            self.f.call('BIND', admission)

    def test_permit_claim_context_or_flag_tamper_blocks_BIND(self):
        admission = self.f.admission(self.f.ready())
        permit = self.f.proofs.read('permit');permit['live_allowed'] = True
        self.f.proofs.path('permit').write_bytes(c.canonical(permit))
        with self.assertRaises(c.header.SafeError):
            self.f.call('BIND', admission)

    def test_claim_change_after_BIND_blocks_handoff(self):
        pre = self.f.bound_ready()
        claim = self.f.proofs.read('claim');claim['nonce'] = 'f' * 32
        self.f.proofs.path('claim').write_bytes(c.canonical(claim))
        with self.assertRaises(c.header.SafeError):
            self.f.call('DISPATCH', {'slot': 'BUCKET_PRE', 'preflight_sha256': pre})
        self.assertIsNone(self.f.worker.transport)

    def test_input_scope_change_after_READY_is_detected(self):
        self.f.ready()
        self.f.proofs.path('input').write_text('{}', encoding='utf-8')
        with self.assertRaises(c.header.SafeError):
            self.f.call('STATUS', {'challenge': '2' * 32})

    def test_stale_READY_requires_new_challenge_not_renewal(self):
        status = self.f.ready();admission = self.f.admission(status)
        self.f.worker.clock.advance(31)
        with self.assertRaises(c.header.SafeError):
            self.f.call('BIND', admission)

    def test_spawn_delay_does_not_extend_input_absolute_deadline(self):
        scope = self.f.proofs.input()
        status = self.f.ready()
        self.assertEqual(status['body']['input_expires_at'], scope['expires_at'])

    def test_stale_future_wrong_claim_preflight_blocks_dispatch(self):
        self.f.call('BIND', self.f.admission(self.f.ready()))
        now = self.f.worker.clock.wall()
        for offset in (-301, 60):
            body = {'kind': 'SYNTHETIC_IPC_PRECONDITIONS_NOT_D1_AUDIT', **self.f.proofs.context(),
                    'permit_sha256': self.f.bound[0], 'claim_sha256': self.f.bound[1], 'observed_at': (now + timedelta(seconds=offset)).isoformat()}
            with self.assertRaises(c.header.SafeError):
                self.f.proofs.preflight(c.signed(body, CONTROLLER), *self.f.bound, CONTROLLER, now=now)
        pre = self.f.preflight(claim_sha256='f' * 64)
        with self.assertRaises(c.header.SafeError):
            self.f.call('DISPATCH', {'slot': 'BUCKET_PRE', 'preflight_sha256': pre})

    def test_old_PRE_does_not_gain_freshness_from_new_request(self):
        pre = self.f.bound_ready();self.f.worker.clock.advance(301)
        with self.assertRaises(c.header.SafeError):
            self.f.call('DISPATCH', {'slot': 'BUCKET_PRE', 'preflight_sha256': pre})

    def test_mutation_or_arbitrary_endpoint_cannot_enter_worker(self):
        pre = self.f.bound_ready()
        for slot in ('BUCKET_CREATE', 'APPLY_DENY', 'https://example.org', CANARY):
            with self.assertRaises(c.header.SafeError):
                self.f.call('DISPATCH', {'slot': slot, 'preflight_sha256': pre})
        self.assertIsNone(self.f.worker.transport)

    def test_slot_consumed_once_no_automatic_retry(self):
        pre = self.f.bound_ready();payload = {'slot': 'REST_CONFIG_PRE', 'preflight_sha256': pre}
        self.f.call('DISPATCH', payload)
        with self.assertRaises(c.header.SafeError):
            self.f.call('DISPATCH', payload)

    def test_expiry_during_dispatch_discards_late_response(self):
        pre = self.f.bound_ready()
        valid = c.header.frozen.diagnostic.simulate('REST_CONFIG_PRE', c.header.frozen.diagnostic.FakeCase())
        def late_valid(*_):
            self.f.worker.clock.advance(1800)
            return valid
        with patch.object(c.header.frozen.diagnostic, 'simulate', side_effect=late_valid):
            with self.assertRaises(c.header.SafeError):
                self.f.call('DISPATCH', {'slot': 'REST_CONFIG_PRE', 'preflight_sha256': pre})

    def test_source_guard_failure_prevents_key_handoff(self):
        pre = self.f.bound_ready()
        with patch.object(c, 'check_sources', side_effect=c.header.SafeError):
            with self.assertRaises(c.header.SafeError):
                self.f.call('DISPATCH', {'slot': 'BUCKET_PRE', 'preflight_sha256': pre})
        self.assertIsNone(self.f.worker.transport)

    def test_live_flags_or_cross_target_cannot_create_input_scope(self):
        scope = self.f.proofs.read('input');scope['runtime_gate'] = True
        self.f.proofs.path('input').write_bytes(c.canonical(scope))
        with self.assertRaises(c.header.SafeError):self.f.proofs.input()

    def test_strict_decoder_duplicates_size_and_NaN(self):
        for raw in (b'{"x":1,"x":2}', b'{"x":NaN}', b' ' * (c.MAX_FRAME + 1), b'not-json'):
            with self.assertRaises(c.header.SafeError):c.decode(raw)

    def test_arbitrary_root_is_rejected_before_file_access(self):
        with self.assertRaises(c.header.SafeError):c.checked_root(Path('C:/dev'))

    def test_terminal_cancel_clears_all_owned_key_copies(self):
        pre = self.f.bound_ready()
        self.f.call('DISPATCH', {'slot': 'REST_CONFIG_PRE', 'preflight_sha256': pre})
        self.f.worker.clear()
        self.assertFalse(self.f.worker.flow._keys)
        self.assertFalse(self.f.worker.transport.keys)


if __name__ == '__main__':
    unittest.main()
