import json
from pathlib import Path
import unittest

import d1_bucket_mcp_diagnostic_offline_v01 as diag

BASE = Path('C:/Users/naru miner/AppData/Local/NouraAI/validation')
RUN = BASE/'m3-d1-v07-retry1/faa41448-7d96-49bc-b40d-5cf3317b757f'


class Tests(unittest.TestCase):
    def test_three_different_error_causes_collapse_to_same_retained_observation(self):
        report = diag.synthetic_report()
        self.assertTrue(report['identical_retained_observation'])
        self.assertEqual(report['all_error_body_reads'], [0, 0, 0])
        self.assertEqual(report['all_error_header_reads'], [0, 0, 0])

    def test_400_does_not_touch_even_invalid_or_secret_bearing_body(self):
        for data in [b'not JSON', b'{"secret":"SYNTHETIC_PRIVATE_CANARY"}', b'x'*100000]:
            with self.subTest(size=len(data)):
                r = diag.replay_frozen_status(400, data)
                self.assertEqual(r['body_reads'], 0)
                self.assertNotIn('SYNTHETIC_PRIVATE_CANARY', json.dumps(r))
                self.assertFalse(r['result']['diagnostic']['accepted'])
                self.assertTrue(r['closed'])

    def test_frozen_404_PRE_is_accepted_without_body_but_POST_is_rejected(self):
        pre = diag.replay_frozen_status(404, b'invalid')
        post = diag.replay_frozen_status(404, b'invalid', 'BUCKET_POST')
        self.assertTrue(pre['result']['diagnostic']['accepted'])
        self.assertFalse(post['result']['diagnostic']['accepted'])
        self.assertEqual((pre['body_reads'], post['body_reads']), (0, 0))

    def test_200_does_read_payload_so_zero_reads_is_not_a_broken_stub(self):
        r = diag.replay_frozen_status(200, b'not JSON')
        self.assertEqual(r['body_reads'], 1)
        self.assertEqual(r['result']['diagnostic']['code'], 'JSON_INVALID')

    def test_closed_PRE_and_POST_outcome_exists_and_does_not_prove_key_or_absence(self):
        for slot in ['BUCKET_PRE', 'BUCKET_POST']:
            with self.subTest(slot=slot):
                outcome = json.loads((RUN/(slot+'.http-outcome.json')).read_text())
                evaluation = json.loads((RUN/(slot+'.http-evaluation.json')).read_text())['body']['code']
                facts = diag.bucket_facts(outcome, evaluation)
                self.assertEqual(facts['HTTP_status'], 400)
                self.assertTrue(facts['response_observed'])
                self.assertFalse(facts['body_available_in_retained_evidence'])
                self.assertFalse(facts['missing_outcome_label_supported'])
                self.assertEqual(evaluation, 'TRANSPORT_REJECTED')
                self.assertFalse(facts['key_invalid_proven'])
                self.assertFalse(facts['bucket_absence_proven_by_HTTP_status_only'])
                self.assertFalse(facts['mutation_allowed'])

    def test_MCP_retained_error_does_not_authorize_reauth_or_determine_status(self):
        facts = diag.mcp_retained_facts({'name': 'Error', 'message': 'Failed to check user auth status'})
        self.assertFalse(facts['HTTP_status_known'])
        self.assertFalse(facts['expired_token_proven'])
        self.assertFalse(facts['network_loss_proven'])
        self.assertFalse(facts['reauth_allowed'])

    def test_no_arbitrary_error_text_or_secret_is_forwarded(self):
        for value in [{'name': 'Error', 'message': 'SYNTHETIC_PRIVATE_CANARY'}, None, {}]:
            with self.assertRaises(ValueError):
                diag.mcp_retained_facts(value)

    def test_synthetic_probe_has_no_socket_or_provider_client(self):
        r = diag.replay_frozen_status(403, b'{}')
        self.assertEqual(r['synthetic_requests'], 1)
        self.assertEqual(r['DEV_requests'], 0)
        self.assertEqual(r['result']['diagnostic']['source'], 'SIMULATED')

    def test_frozen_Broker_keeps_first_evaluation_and_raises_policy_Stop(self):
        r = diag.replay_rejected_outcome_branch(through_bridge=False)
        self.assertEqual(r['exception_class'], 'Stop')
        self.assertEqual(r['evaluation'], 'TRANSPORT_REJECTED')
        self.assertTrue(r['accepted_envelope_file_exists'])
        self.assertEqual(r['DEV_requests'], 0)

    def test_frozen_bridge_mislabels_durable_rejection_without_replaying_transport(self):
        r = diag.replay_rejected_outcome_branch(through_bridge=True)
        self.assertEqual((r['phase'], r['code']), ('OUTCOME', 'OUTCOME_UNAVAILABLE'))
        self.assertTrue(r['durable_worker_outcome_exists'])
        self.assertTrue(r['accepted_envelope_file_exists'])
        self.assertEqual(r['evaluation'], 'TRANSPORT_REJECTED')
        self.assertEqual((r['request_reservations'], r['fake_RPC_calls']), (1, 1))


if __name__ == '__main__':
    unittest.main()
