"""Real loopback RPC with synthetic grants, never the live RETRY2 roots."""
import io
import json
import socket
import unittest
from contextlib import redirect_stdout
from unittest.mock import patch

import d1_retry2_channel_diagnostic_offline_v01 as harness


class Tests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.package = harness.d.check_package()

    def test_default_is_no_prompt_no_socket_no_grant(self):
        with patch.object(harness, 'run_case', side_effect=AssertionError('RUN')), \
             patch.object(harness.getpass, 'getpass', side_effect=AssertionError('PROMPT')), \
             patch.object(socket, 'socket', side_effect=AssertionError('SOCKET')), \
             redirect_stdout(io.StringIO()) as out:
            self.assertEqual(harness.main([]), 0)
        self.assertEqual(json.loads(out.getvalue()), harness.plan())

    def test_case_requires_explicit_synthetic_flag(self):
        with patch.object(harness, 'run_case') as run:
            with self.assertRaises(SystemExit) as caught:
                harness.main(['--case', 'real-source'])
        self.assertEqual(caught.exception.code, 2)
        run.assert_not_called()

    def test_network_guard_blocks_hostnames_nonloopback_and_datagrams(self):
        with harness.loopback_only():
            with self.assertRaisesRegex(RuntimeError, 'OFFLINE_NETWORK_DENIED'):
                socket.getaddrinfo('api.supabase.com', 443)
            with socket.socket() as sock:
                for target in [('1.1.1.1', 443), ('api.supabase.com', 443)]:
                    with self.assertRaisesRegex(RuntimeError, 'OFFLINE_NETWORK_DENIED'):
                        sock.connect(target)
                with self.assertRaisesRegex(RuntimeError, 'OFFLINE_DATAGRAM_DENIED'):
                    sock.sendto(b'SYNTHETIC', ('127.0.0.1', 1))

    def test_refuses_existing_validation_root(self):
        with self.assertRaisesRegex(RuntimeError, 'OFFLINE_ROOT_DENIED'):
            harness.synthetic_root(harness.d.root_for(self.package))

    def test_fast_validators_pass_real_IPC_fake_TLS_and_close(self):
        result = harness.run_case('fast', self.package)
        self.assertEqual(result['controller_result'], 'ACCEPTED')
        self.assertEqual(result['http_evaluation'], 'ACCEPTED')
        self.assertEqual(result['fake_TLS_constructors'], 1)
        self.assertTrue(result['valid_HTTP_outcome'])
        self.assertTrue(result['https_send_intent'])
        self.assertFalse(result['rejection_preserved'])
        self.assertTrue(result['close_ack'])
        self.assertTrue(result['synthetic_child_exit_observed'])
        self.assertFalse(result['mutations_reserved'])
        self.assertTrue(result['synthetic_key_canary_absent_from_JSON'])
        self.assertEqual(result['DEV_calls'], 0)

    def test_validator_refusal_fails_closed_before_TLS(self):
        result = harness.run_case('validator-refusal', self.package)
        self.assertEqual(result['controller_result'], 'CHANNEL_REJECTED')
        self.assertEqual(result['http_evaluation'], 'CHANNEL_MISSING_OR_INVALID')
        self.assertEqual(result['fake_TLS_constructors'], 0)
        self.assertFalse(result['valid_HTTP_outcome'])
        self.assertFalse(result['https_send_intent'])
        self.assertTrue(result['rejection_preserved'])
        self.assertTrue(result['synthetic_child_exit_observed'])
        self.assertFalse(result['mutations_reserved'])


if __name__ == '__main__':
    unittest.main()
