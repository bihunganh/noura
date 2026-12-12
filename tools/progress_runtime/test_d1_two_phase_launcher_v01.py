"""Real Windows subprocess/pipe integration, always synthetic credentials."""
import io
import multiprocessing as mp
import os
from pathlib import Path
import shutil
import socket
import subprocess
import sys
import threading
import time
from contextlib import redirect_stdout
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import unittest
from unittest.mock import patch
from types import SimpleNamespace

import d1_two_phase_launcher_v01 as c
from d1_two_phase_worker_v01 import ParentHandle, SYNTHETIC_KEYS


def crash_parent(channel, release, exit_code):
    try:
        launcher = c.OfflineLauncher()
        launcher.collect_synthetic()
        channel.send((launcher.child.pid, str(launcher.root)))  # PID/path only; no provider keys.
        if release.wait(15):
            os._exit(exit_code)
    except BaseException:
        channel.send(None)


class Loopback:
    def __init__(self, status):
        self.calls = []
        owner = self
        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *_):
                pass
            def do_GET(self):
                # Validate fixed fake headers without recording them.
                if self.headers.get('apikey') != SYNTHETIC_KEYS['storage']:
                    self.send_error(403)
                    return
                owner.calls.append(self.path)
                self.send_response(status)
                if status == 302:
                    self.send_header('Location', 'http://127.0.0.1:1/never-follow')
                self.end_headers()
            def do_POST(self):
                raise AssertionError('MUTATION_DENIED')
        self.server = ThreadingHTTPServer(('127.0.0.1', 0), Handler)
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()
        self.origin = 'http://127.0.0.1:' + str(self.server.server_port)

    def close(self):
        self.server.shutdown();self.server.server_close();self.thread.join(2)


class Tests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        c.check_sources()

    def assert_no_keys(self, launcher):
        for path in launcher.root.iterdir():
            for value in SYNTHETIC_KEYS.values():
                self.assertNotIn(value, path.read_text(encoding='utf-8'))

    def test_real_child_pipe_handoff_and_three_synthetic_outcomes(self):
        with c.OfflineLauncher() as launch:
            self.assertNotEqual(launch.child.pid, os.getpid())
            self.assertEqual(c.peer_pid(launch.connection, server=True), launch.child.pid)
            self.assertFalse(launch.status()['body']['ready'])
            launch.collect_synthetic()
            self.assertTrue(launch.status()['body']['ready'])
            self.assertFalse(launch.proofs.path('permit').exists())
            launch.bind_execution();launch.preflight()
            for slot in c.SLOTS:
                value = launch.dispatch(slot)
                self.assertTrue(value['result']['diagnostic']['accepted'])
                self.assertEqual(value['result']['diagnostic']['source'], 'SIMULATED')
            self.assert_no_keys(launch)
            child = launch.child
            launch.finish()
        self.assertFalse(child.is_alive())

    def test_31min_wait_before_input_does_not_spend_future_PRE_or_permit(self):
        with c.OfflineLauncher() as launch:
            launch.advance_synthetic_clock(1860)
            self.assertFalse(launch.proofs.path('permit').exists())
            self.assertFalse(launch.proofs.path('claim').exists())
            launch.collect_synthetic();launch.status();launch.bind_execution()
            permit = launch.proofs.read('permit');scope = launch.proofs.input()
            self.assertEqual(permit['expires_at'], scope['expires_at'])
            seconds = (c.s.stamp(permit['expires_at']) - c.s.stamp(permit['issued_at'])).total_seconds()
            self.assertGreater(seconds, 1700);self.assertLess(seconds, 1740)
            launch.preflight()
            self.assertTrue(launch.dispatch('REST_CONFIG_PRE')['result']['diagnostic']['accepted'])

    def test_actual_loopback_key_handoff_404_is_one_GET_no_create(self):
        local = Loopback(404)
        try:
            with c.OfflineLauncher(test_origin=local.origin) as launch:
                launch.collect_synthetic();launch.status();launch.bind_execution();launch.preflight()
                value = launch.dispatch('BUCKET_PRE')
                self.assertEqual(value['result']['summary'], {'status': 404, 'bucket': None})
                self.assertEqual(value['result']['diagnostic']['source'], 'NUMERIC_LOOPBACK')
                self.assertEqual(local.calls, ['/storage/v1/bucket/progress-private'])
                self.assert_no_keys(launch)
                with self.assertRaises(c.header.SafeError):launch.dispatch('BUCKET_PRE')
                self.assertEqual(len(local.calls), 1)
        finally:local.close()

    def test_403_failure_has_safe_outcome_then_worker_stops(self):
        local = Loopback(403)
        try:
            with c.OfflineLauncher(test_origin=local.origin) as launch:
                launch.collect_synthetic();launch.status();launch.bind_execution();launch.preflight()
                value = launch.dispatch('BUCKET_PRE')
                self.assertEqual(value['result']['diagnostic']['code'], 'HTTP_FORBIDDEN')
                self.assertFalse(launch.child.is_alive())
                self.assertEqual(len(local.calls), 1)
        finally:local.close()

    def test_idle_input_expiry_exits_real_child_without_poll_or_socket(self):
        with c.OfflineLauncher() as launch:
            launch.collect_synthetic();launch.advance_synthetic_clock(3600)
            launch.child.join(3)
            self.assertFalse(launch.child.is_alive())
            self.assertEqual(launch.child.exitcode, 74)

    def test_idle_bound_expiry_exits_real_child(self):
        with c.OfflineLauncher() as launch:
            launch.collect_synthetic();launch.status();launch.bind_execution()
            launch.advance_synthetic_clock(1800)
            launch.child.join(3)
            self.assertFalse(launch.child.is_alive())
            self.assertEqual(launch.child.exitcode, 74)

    def test_stale_READY_cannot_create_permit_in_controller(self):
        launch = c.OfflineLauncher()
        try:
            launch.collect_synthetic();launch.status();launch.advance_synthetic_clock(31)
            root = launch.root
            with self.assertRaises(c.header.SafeError):launch.bind_execution()
            self.assertFalse(launch.child.is_alive())
            self.assertFalse(root.exists())
        finally:launch.close()

    def test_no_reader_or_live_cli_surface(self):
        for args in (['--key', 'SYNTHETIC_PRIVATE_DO_NOT_ECHO'], ['--live'], ['--secret-worker'], ['--begin']):
            p = subprocess.run([sys.executable, str(Path(c.__file__)), *args], capture_output=True)
            self.assertEqual(p.returncode, 2)
            self.assertNotIn(b'SYNTHETIC_PRIVATE_DO_NOT_ECHO', p.stdout + p.stderr)
        with patch('getpass.getpass', side_effect=AssertionError('NO_PROMPT')), patch.object(socket, 'socket', side_effect=AssertionError('NO_NETWORK')):
            stream = io.StringIO()
            with redirect_stdout(stream):self.assertEqual(c.main(['--check']), 0)

    def test_post_receive_validation_failure_closes_controller(self):
        from unittest.mock import Mock
        for method, args in [('status', ()), ('collect_synthetic', ()), ('advance_synthetic_clock', (1,))]:
            launch = object.__new__(c.OfflineLauncher)
            launch.child = SimpleNamespace(pid=500)
            launch.binding = c.model.Binding(str(c.s.uuid.uuid4()), str(c.s.uuid.uuid4()), 'a' * 64, 'b' * 64)
            launch._input_seal = b'I' * 32;launch.clock = c.Clock()
            launch._exchange = Mock(return_value={'kind': 'UNTRUSTED'})
            launch.close = Mock()
            with self.assertRaises(c.header.SafeError):getattr(launch, method)(*args)
            launch.close.assert_called_once()

    def test_nonloopback_endpoint_rejected_before_child(self):
        for origin in ('https://127.0.0.1:443', 'http://localhost:80', 'http://1.1.1.1:80', 'http://127.0.0.1:80/raw'):
            with self.assertRaises(Exception):c.OfflineLauncher(test_origin=origin)

    def check_parent_death(self, exit_code):
        context = mp.get_context('spawn')
        receive, send = context.Pipe(duplex=False)
        release = context.Event()
        parent = context.Process(target=crash_parent, args=(send, release, exit_code))
        root = handle = None
        try:
            parent.start();send.close()
            self.assertTrue(receive.poll(25))
            info = receive.recv();self.assertIsNotNone(info)
            pid, root = info;handle = ParentHandle(pid)
            release.set();parent.join(5)
            self.assertEqual(parent.exitcode, exit_code)
            deadline = time.monotonic() + 5
            while handle.alive() and time.monotonic() < deadline:time.sleep(0.05)
            self.assertFalse(handle.alive())
        finally:
            receive.close()
            if parent.is_alive():parent.terminate();parent.join(2)
            if handle is not None:handle.close()
            if root is not None:
                checked = c.checked_root(root)  # Exact owned synthetic temp directory before cleanup.
                if checked.exists():shutil.rmtree(checked)

    def test_parent_death_terminates_owned_worker_without_restart(self):
        self.check_parent_death(93)

    def test_parent_exit259_is_dead_not_STILL_ACTIVE(self):
        self.check_parent_death(259)


if __name__ == '__main__':
    unittest.main()
