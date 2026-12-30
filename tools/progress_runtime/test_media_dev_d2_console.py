from contextlib import redirect_stdout, redirect_stderr
from datetime import datetime, timezone, timedelta
import io
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch
import uuid

import media_dev_d2_console as console
from media_dev_d2_config_transport import OperatingWorker
import test_media_dev_d2_channel as core
import test_media_dev_d2_postflight as vectors


class LocalPipe:
    """Synthetic in-process frames; no provider credentials in transport."""
    def __init__(self, worker, seal): self.worker, self.seal, self.frames, self.pending = worker, seal, [], None
    def send_bytes(self, data):
        self.frames.append(data)
        self.pending = console.c.canonical(self.worker.handle(console.c.decode(data), os.getpid()))
    def poll(self, _): return self.pending is not None
    def recv_bytes(self, _): value, self.pending = self.pending, None; return value
    def close(self): pass


class ConsoleTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix='noura-d2-console-tests-'); self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name).resolve(); clock = core.Clock()
        base = core.grant(clock); self.ops_root = self.root/('noura-d2-ops-SYNTHETIC-'+base['run_id'])
        self.authorization = self.root/'synthetic-authorization.json'
        self.grant = {'kind': 'D2_OPERATING_SYNTHETIC_ONLY_V01', 'operating_packet_sha256': console.sha(console.c.ROOT/console.PACKET),
            'console_approved': False, 'execution_approved': False, 'base_grant': base}
        self.authorization.write_bytes(console.c.canonical(self.grant))
        self.state = console.State(self.authorization, synthetic_directory=self.ops_root).prepare()

    def test_prepare_seals_only_control_caps_and_claim_is_single_use(self):
        caps = (self.state.root/'control-caps.dpapi').read_bytes()
        self.assertNotIn(self.state.seal.hex().encode(), caps)
        reopened = console.State(self.authorization, synthetic_directory=self.ops_root).open()
        self.assertEqual(reopened.seal, self.state.seal)
        with self.assertRaises(Exception): reopened.prepare()
        self.assertEqual(self.state.journal.claim(), console.postflight.expected_claim(self.grant['base_grant']))

    def test_source_drift_and_changed_authorization_deny_before_spawn(self):
        data = json.loads(self.authorization.read_text()); data['console_approved'] = True
        self.authorization.write_text(json.dumps(data))
        with self.assertRaises(Exception): self.state.check()

    def test_no_actual_console_can_open_for_synthetic_grant(self):
        with patch.object(console.subprocess, 'run') as spawn:
            with self.assertRaises(Exception): console.open_console(self.state)
        spawn.assert_not_called()

    def test_request_dto_has_fixed_scope_but_no_default_execution(self):
        operator = console.Operator(self.state)
        dto = operator.request('PROJECT_PRE')
        self.assertEqual(dto['tool'], 'mcp__supabase_noura_scoped__get_project')
        with self.assertRaises(Exception): operator.request('PROJECT_PRE')
        with self.assertRaises(Exception): operator.request('APPLY_BUNDLE')

    def test_inner_claim_and_outer_packet_remain_bound(self):
        before = self.state.binding(); self.state.open()
        self.assertEqual(before, self.state.binding())
        self.assertEqual(before['operating_packet_sha256'], self.grant['operating_packet_sha256'])

    def test_invalid_control_keys_are_rejected_without_exposing_values(self):
        operator = console.Operator(self.state)
        for command in [{'action': 'http', 'slot': 'BUCKET_PRE', 'apikey': 'SYNTHETIC_NEVER_FORWARD'},
                        {'action': 'unknown'}, {'action': 'status', 'secret': 'SYNTHETIC_NEVER_FORWARD'}]:
            with self.assertRaises(Exception): console.command(operator, command)

    def test_real_worker_entry_requires_absent_explicit_owner_authorization(self):
        output = io.StringIO()
        with patch.object(console.getpass, 'getpass') as reader, redirect_stdout(output), redirect_stderr(output):
            code = console.main(['--worker', '--run-id', str(uuid.uuid4())])
        self.assertEqual(code, 2); reader.assert_not_called(); self.assertNotIn('Traceback', output.getvalue())

    def test_unknown_cli_argument_does_not_echo_a_pasted_canary(self):
        output = io.StringIO()
        with redirect_stdout(output), redirect_stderr(output): code = console.main(['--key', 'SYNTHETIC_NEVER_ECHO'])
        self.assertEqual(code, 2); self.assertNotIn('SYNTHETIC_NEVER_ECHO', output.getvalue())

    def test_operator_worker_and_postflight_projection_use_real_callbacks(self):
        factory = core.Factory(); worker = OperatingWorker(self.state.journal, os.getpid(), self.state.seal,
            parent_alive=lambda: True, connection_factory=factory, operating_check=self.state.check)
        self.addCleanup(worker.clear)
        values = iter(core.KEYS.values()); worker.collect(lambda _: next(values), tty=True)
        operator = console.Operator(self.state); operator.connection = LocalPipe(worker, self.state.seal)
        operator.endpoint = {'worker_pid': os.getpid()}
        self.assertEqual(operator.status()['state'], 'READY')
        operator.request('PROJECT_PRE'); operator.mcp_outcome('PROJECT_PRE', dict(console.c.preflight.PROJECT))
        operator.bind()
        operator.request('NAMESPACE_PRE'); operator.mcp_outcome('NAMESPACE_PRE', vectors.namespace_fixture())
        operator.request('AUDIT_PRE'); operator.mcp_outcome('AUDIT_PRE', vectors.audit_fixture())
        for slot in console.c.SLOTS[3:6]: operator.http(slot)
        packet = self.state.read('projection-NAMESPACE_PRE')
        self.assertEqual(packet['binding'], self.state.binding())
        self.assertIsNotNone(packet['projection'])
        self.assertFalse(operator.assess()['infrastructure_verified_disabled'])
        for frame in operator.connection.frames:
            for key in core.KEYS.values(): self.assertNotIn(key.encode(), frame)
        operator.close(); self.assertEqual(worker.keys, {}); self.assertEqual(worker.config_cache, {})

    def test_late_archive_after_expiry_is_read_only_and_cannot_restart(self):
        future = datetime.now(timezone.utc)+timedelta(hours=2)
        class Later(datetime):
            @classmethod
            def now(cls, tz=None): return future
        before = {str(p): p.read_bytes() for p in self.root.rglob('*') if p.is_file()}
        with patch.object(console, 'datetime', Later):
            archived = console.State(self.authorization, synthetic_directory=self.ops_root, historical=True).open(historical=True)
            result = console.archive_assessment(archived)
            self.assertFalse(result['infrastructure_verified_disabled'])
            with self.assertRaises(Exception): archived.prepare()
        after = {str(p): p.read_bytes() for p in self.root.rglob('*') if p.is_file()}
        self.assertEqual(before, after)

    def test_torn_or_modified_archive_event_is_not_reinterpreted_as_success(self):
        self.state.journal.reserve('PROJECT_PRE')
        path = self.state.run_root/'event-0000.json'; value = json.loads(path.read_text()); value['seal'] = '0'*64
        path.write_text(json.dumps(value))
        with self.assertRaises(Exception): console.archive_assessment(self.state)

    def test_exit_recorder_checks_console_parent_and_stays_local_after_expiry(self):
        self.state.write('console-launched', {'console_pid': os.getpid(), 'start_ticks': console.process_start_ticks(os.getpid()),
            'executable': str(console.powershell(console.safe_environment()))})
        with self.assertRaises(Exception): console.record_exit(self.state, 0, os.getpid()+1)
        future = datetime.now(timezone.utc)+timedelta(hours=2)
        class Later(datetime):
            @classmethod
            def now(cls, tz=None): return future
        with patch.object(console, 'datetime', Later):
            archived = console.State(self.authorization, synthetic_directory=self.ops_root, historical=True).open(historical=True)
            console.record_exit(archived, 74, os.getpid())
        self.assertEqual(self.state.read('worker-exit')['worker_exit_code'], 74)

    def test_actual_windows_wrapper_probe_is_hidden_and_has_no_input(self):
        if os.name != 'nt': self.skipTest('Windows only')
        with tempfile.TemporaryDirectory(prefix='noura-d2-console-SYNTHETIC-') as probe_root:
            env = console.safe_environment(); executable = console.powershell(env)
            done = subprocess.run([str(executable), '-NoLogo', '-NoProfile', '-NonInteractive', '-File', str(console.WRAPPER),
                '-Probe', '-ProbeRoot', probe_root], env=env, cwd=console.c.ROOT, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                timeout=30, creationflags=subprocess.CREATE_NO_WINDOW)
            self.assertEqual(done.returncode, 0, 'Fixed metadata probe failed; raw output intentionally not asserted')
            value = console.c.decode(done.stdout)
            self.assertFalse(value['key_input']); self.assertEqual(value['DEV_calls'], 0)
            self.assertEqual(value['wrapper_sha256'], console.sha(console.WRAPPER))
            self.assertEqual(list(Path(probe_root).iterdir()), [])


if __name__ == '__main__': unittest.main(verbosity=2)
