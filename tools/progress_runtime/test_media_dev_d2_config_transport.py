import json
import unittest
from unittest.mock import patch

import media_dev_d2_config_transport as transport
import test_media_dev_d2_channel as old


class ConfigTransportTests(unittest.TestCase):
    def setUp(self):
        self.h = old.ChannelTests('runTest'); self.h.setUp(); self.addCleanup(self.h.doCleanups)
        self.h.worker.clear()
        self.h.worker = transport.OperatingWorker(self.h.j, old.os.getpid(), old.SEAL,
            parent_alive=lambda: True, connection_factory=self.h.factory, operating_check=lambda: True)
        self.addCleanup(self.h.worker.clear)

    def test_all_fourteen_slots_keep_core_claim_and_replay_guards(self):
        old.ChannelTests.test_all_14_slots_and_postflight_never_automatic_acceptance(self.h)

    def test_config_hash_contains_selected_fields_only_not_the_full_body(self):
        self.h.preflight(); record = self.h.j.records()['REST_CONFIG_PRE']['summary']
        selected = {'db_schema': 'public,noura_progress_api', 'db_extra_search_path': 'public,extensions'}
        self.assertEqual(record['existing_observation']['summary']['config_sha256'], old.c.package.sha(old.c.canonical(selected)))
        self.assertEqual(record['safe_config_projection'], 'SELECTED_NON_SECRET_FIELDS_V01')
        self.assertNotIn(b'SYNTHETIC_RAW_CONFIG_SECRET', self.h.disk())

    def test_secret_only_change_is_detected_without_a_secret_digest(self):
        cache, parity = {}, {}
        before = {'db_schema': 'public,noura_progress_api', 'jwt_secret': 'SYNTHETIC_A'}
        after = {**before, 'jwt_secret': 'SYNTHETIC_B'}
        a = transport.select_response(old.Response(200, before), 'REST_CONFIG_PRE', cache, parity).read(65537)
        b = transport.select_response(old.Response(200, after), 'REST_CONFIG_POST', cache, parity).read(65537)
        self.assertEqual(a, b); self.assertFalse(parity['REST_CONFIG'])
        self.assertNotIn(b'SYNTHETIC_', a+b)

    def test_operating_source_failure_blocks_reader(self):
        self.h.worker.operating_check = lambda: old.c.need(False)
        with self.assertRaises(Exception): self.h.collect()
        self.assertEqual(self.h.worker.keys, {}); self.assertEqual(self.h.factory.calls, [])

    def test_cancel_and_stale_preflight_after_reservation_still_block(self):
        old.ChannelTests.test_cancel_after_reserved_bucket_create_blocks_connect(self.h)

    def test_nonce_replay_still_clears_private_worker(self):
        old.ChannelTests.test_nonce_peer_claim_and_mac_replay_fail_closed(self.h)

    def test_invalid_or_oversize_config_is_rejected_before_old_hash(self):
        for raw in [[], {'db_schema': 1}, {'db_schema': 'x'*70000}]:
            with self.subTest(raw_type=type(raw).__name__), self.assertRaises(Exception):
                transport.select_response(old.Response(200, raw), 'REST_CONFIG_PRE', {}, {})


if __name__ == '__main__': unittest.main(verbosity=2)
