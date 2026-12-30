"""Offline synthetic adversarial observations and actual numeric-loopback HTTP."""
from copy import deepcopy
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import io
import json
import subprocess
import threading
import unittest
from contextlib import redirect_stdout
from unittest.mock import patch

import d1_https_diagnostic_offline_v01 as d

SECRET = 'SYNTHETIC_secret_body_header_error_do_not_log'


def run(slot='REST_CONFIG_PRE', **kwargs):
    o = d.OfflineWire().dispatch(slot, case=d.FakeCase(**kwargs))
    d.encode(o)
    return o


class Tests(unittest.TestCase):
    @classmethod
    def setUpClass(cls): d.check_sources()

    def test_frozen_731_sources_and_44_retry1_run_files_unchanged(self):
        c = d.check_sources()
        self.assertEqual(len(c['protected_source_sha256']), 731)
        self.assertFalse(c['live_allowed'])

    def test_default_has_no_network_keys_or_prompt(self):
        with patch.object(d.http.client, 'HTTPConnection', side_effect=AssertionError('socket')), patch.object(d.http.client, 'HTTPSConnection', side_effect=AssertionError('TLS')):
            o = d.OfflineWire().dispatch('REST_CONFIG_PRE')
        self.assertEqual(o['code'], 'LIVE_DISABLED'); d.encode(o)

    def test_production_and_hostnames_userinfo_paths_queries_denied_before_socket(self):
        targets = ['https://api.supabase.com', 'https://127.0.0.1:1234',
            'http://localhost:1234', 'http://127.0.0.2:1234', 'http://0.0.0.0:1234',
            'http://2130706433:1234', 'http://127.0.0.1:1234/', 'http://127.0.0.1:1234?'+SECRET,
            'http://user:'+SECRET+'@127.0.0.1:1234', 'http://127.0.0.1:1234#'+SECRET,
            'file:///C:/'+SECRET, None]
        with patch.object(d.http.client, 'HTTPConnection', side_effect=AssertionError('network')):
            for target in targets:
                with self.subTest(target_kind=type(target).__name__):
                    o = d.OfflineWire(test_origin=target).dispatch('REST_CONFIG_PRE')
                    self.assertIn(o['code'], ('TARGET_DENIED', 'LIVE_DISABLED'))
                    self.assertNotIn(SECRET, d.encode(o).decode())

    def test_mutation_and_arbitrary_slot_names_are_never_emitted(self):
        for slot in ('BUCKET_CREATE', 'APPLY_DENY', 'APPLY_RPC', SECRET, None, [], {}):
            o = d.OfflineWire().dispatch(slot, case=d.FakeCase())
            self.assertEqual(o['slot'], 'DENIED'); self.assertEqual(o['code'], 'SLOT_DENIED')
            self.assertNotIn(SECRET, d.encode(o).decode())

    def test_same_slot_cannot_retry_after_success_or_failure(self):
        for case in (d.FakeCase(), d.FakeCase(status=403)):
            w = d.OfflineWire(); w.dispatch('REST_CONFIG_PRE', case=case)
            self.assertEqual(w.dispatch('REST_CONFIG_PRE', case=d.FakeCase())['code'], 'SLOT_ALREADY_USED')

    def test_simulated_transport_faults_keep_phase_and_never_error_text(self):
        faults = ['DNS_FAILURE', 'TIMEOUT', 'TLS_CERTIFICATE_FAILURE', 'TLS_FAILURE',
            'CONNECTION_FAILURE', 'HTTP_PROTOCOL_FAILURE', 'IO_FAILURE', 'UNCLASSIFIED_FAILURE']
        for phase in ('CONNECT', 'REQUEST', 'RESPONSE', 'CONTENT_TYPE', 'BODY'):
            for fault in faults:
                with self.subTest(phase=phase, fault=fault):
                    o = run(fault_phase=phase, fault=fault)
                    self.assertEqual((o['phase'], o['code']), (phase, fault))
                    self.assertNotIn('SYNTHETIC_SENSITIVE', d.encode(o).decode())
                    self.assertFalse(o['accepted'])

    def test_http_statuses_are_observed_without_inventing_key_or_network_cause(self):
        for status, code in [(401, 'HTTP_UNAUTHORIZED'), (403, 'HTTP_FORBIDDEN'),
            (404, 'HTTP_NOT_FOUND'), (429, 'HTTP_RATE_LIMITED'), (302, 'HTTP_REDIRECT'),
            (503, 'HTTP_SERVER_ERROR'), (201, 'HTTP_STATUS_UNEXPECTED')]:
            o = run(status=status, body=SECRET.encode())
            self.assertEqual((o['status'], o['code'], o['phase']), (status, code, 'STATUS'))
            self.assertIsNone(o['body_bytes']); self.assertNotIn(SECRET, d.encode(o).decode())

    def test_status_bool_string_or_out_of_range_is_not_HTTP_status(self):
        for status in (True, '403', 99, 600, None):
            o = run(status=status); self.assertEqual(o['code'], 'STATUS_INVALID'); self.assertIsNone(o['status'])

    def test_404_is_acceptable_only_for_bucket_pre_and_skips_body(self):
        o = run('BUCKET_PRE', status=404, content_type='text/html', body=SECRET.encode(), fault_phase='BODY')
        self.assertTrue(o['accepted']); self.assertIsNone(o['body_bytes'])
        self.assertEqual(run('BUCKET_POST', status=404)['code'], 'HTTP_NOT_FOUND')

    def test_content_type_is_only_a_category_not_raw_header(self):
        for value, category in [(None, 'MISSING'), ('', 'MISSING'), (SECRET, 'OTHER'), (17, 'OTHER')]:
            o = run(content_type=value); self.assertEqual(o['content_type'], category)
            self.assertEqual(o['code'], 'CONTENT_TYPE_UNEXPECTED'); self.assertNotIn(SECRET, d.encode(o).decode())
        self.assertTrue(run(content_type='application/json; charset=utf-8')['accepted'])

    def test_size_limit_and_type_are_bounded_without_body_snippets(self):
        o = run(body=(SECRET*5000).encode()); self.assertEqual(o['code'], 'BODY_LIMIT_EXCEEDED')
        self.assertEqual(o['body_bytes'], 65537); self.assertNotIn(SECRET, d.encode(o).decode())
        self.assertEqual(run(body='not-bytes')['code'], 'BODY_TYPE_INVALID')

    def test_invalid_json_utf8_duplicates_nonfinite_all_hide_payload(self):
        for body in [b'\xff', SECRET.encode(), b'{"k":1,"k":2}', b'{"k":NaN}', b'{"k":Infinity}']:
            o = run(body=body); self.assertEqual(o['code'], 'JSON_INVALID')
            self.assertNotIn(SECRET, d.encode(o).decode())

    def test_incomplete_read_does_not_retain_partial_error_body(self):
        o = run(body=SECRET.encode(), fault_phase='BODY', fault='INCOMPLETE_BODY')
        self.assertEqual(o['code'], 'INCOMPLETE_BODY'); self.assertNotIn(SECRET, d.encode(o).decode())

    def test_payload_must_be_object(self):
        for value in ([], None, True, SECRET):
            self.assertEqual(run(body=json.dumps(value).encode())['code'], 'PAYLOAD_NOT_OBJECT')

    def test_rest_missing_type_grammar_and_media_schema_are_distinct(self):
        cases = [({}, 'FIELD_MISSING', 'db_schema'), ({'db_schema': []}, 'FIELD_TYPE_INVALID', 'db_schema'),
            ({'db_schema': 'public', 'db_extra_search_path': None}, 'FIELD_TYPE_INVALID', 'db_extra_search_path'),
            ({'db_schema': 'public,public'}, 'SCHEMA_LIST_INVALID', 'db_schema'),
            ({'db_schema': ' public, noura_media_private '}, 'MEDIA_SCHEMA_EXPOSED', 'db_schema')]
        for value, code, field in cases:
            value['jwt_secret'] = SECRET
            o = run(body=json.dumps(value).encode()); self.assertEqual((o['code'], o['field']), (code, field))
            self.assertNotIn(SECRET, d.encode(o).decode())

    def test_valid_rest_discards_even_frozen_summary_schemas_and_config_hash(self):
        value = {'db_schema': 'public,noura_progress_api', 'db_extra_search_path': 'extensions', 'jwt_secret': SECRET}
        o = run(body=json.dumps(value).encode()); self.assertTrue(o['accepted'])
        encoded = d.encode(o).decode()
        for token in (SECRET, 'noura_progress_api', 'config_sha256', 'jwt_secret'):
            self.assertNotIn(token, encoded)

    def test_storage_capability_and_size_diagnostics(self):
        good = {'fileSizeLimit': 10485760, 'capabilities': {'object_versioning': True}, 'migrationVersion': 'synthetic'}
        cases = [({}, 'FIELD_MISSING', 'fileSizeLimit'),
            ({**good, 'fileSizeLimit': True}, 'FIELD_TYPE_INVALID', 'fileSizeLimit'),
            ({**good, 'fileSizeLimit': 1}, 'STORAGE_LIMIT_TOO_SMALL', 'fileSizeLimit'),
            ({**good, 'capabilities': {}}, 'FIELD_MISSING', 'object_versioning'),
            ({**good, 'capabilities': {'object_versioning': 'true'}}, 'FIELD_TYPE_INVALID', 'object_versioning'),
            ({**good, 'capabilities': {'object_versioning': False}}, 'VERSIONING_CAPABILITY_REQUIRED', 'object_versioning'),
            ({**good, 'migrationVersion': ''}, 'MIGRATION_VERSION_EMPTY', 'migrationVersion')]
        for value, code, field in cases:
            o = run('STORAGE_CONFIG_PRE', body=json.dumps(value).encode())
            self.assertEqual((o['code'], o['field']), (code, field))
        self.assertTrue(run('STORAGE_CONFIG_POST', body=json.dumps(good).encode())['accepted'])

    def test_bucket_configuration_strictness_matches_frozen_validator(self):
        good = {k: v for k, v in d.w.BUCKET.items() if k != 'type'}
        self.assertTrue(run('BUCKET_VERIFY', body=json.dumps(good).encode())['accepted'])
        for key, value in [('public', True), ('versioning_status', 'SUSPENDED'), ('file_size_limit', True), ('allowed_mime_types', ['image/png'])]:
            o = run('BUCKET_POST', body=json.dumps({**good, key: value}).encode())
            self.assertEqual(o['code'], 'BUCKET_CONFIGURATION_MISMATCH')

    def test_close_error_keeps_primary_failure_or_rejects_otherwise_success(self):
        o = run(close_fails=True); self.assertEqual((o['code'], o['phase']), ('CLOSE_FAILURE', 'CLOSE'))
        self.assertFalse(o['accepted']); self.assertNotIn('CLOSE_SECRET', d.encode(o).decode())
        o = run(status=403, close_fails=True); self.assertEqual(o['code'], 'HTTP_FORBIDDEN')
        self.assertEqual(o['close_code'], 'CLOSE_FAILED')

    def test_toxic_exception_str_and_repr_are_never_called(self):
        class Toxic(Exception):
            def __str__(self): raise AssertionError(SECRET)
            def __repr__(self): raise AssertionError(SECRET)
        self.assertEqual(d.exception_code(Toxic(SECRET)), 'UNCLASSIFIED_FAILURE')
        with patch.object(d._FakeConnection, 'connect', side_effect=Toxic(SECRET)):
            o = run()
        self.assertEqual(o['code'], 'UNCLASSIFIED_FAILURE'); self.assertNotIn(SECRET, d.encode(o).decode())

    def test_connection_construction_error_is_sanitized_before_any_socket(self):
        with patch.object(d.http.client, 'HTTPConnection', side_effect=ValueError(SECRET)):
            o = d.OfflineWire(test_origin='http://127.0.0.1:1234').dispatch('REST_CONFIG_PRE')
        self.assertEqual(o['code'], 'UNCLASSIFIED_FAILURE'); self.assertEqual(o['close_code'], 'NOT_OPENED')
        self.assertNotIn(SECRET, d.encode(o).decode())

    def test_post_init_endpoint_tamper_cannot_reach_a_public_socket(self):
        with patch.object(d.http.client, 'HTTPConnection', side_effect=AssertionError('network')) as connection:
            for endpoint in [('api.supabase.com', 443), ('localhost', 1234), ('127.0.0.1', True),
                             ('127.0.0.1', 65536), ['127.0.0.1', 1234]]:
                wire = d.OfflineWire(test_origin='http://127.0.0.1:1234'); wire.endpoint = endpoint
                o = wire.dispatch('REST_CONFIG_PRE'); self.assertEqual(o['code'], 'TARGET_DENIED'); d.encode(o)
            connection.assert_not_called()

    def test_codec_rejects_raw_fields_untrusted_codes_or_permission_flips(self):
        valid = run()
        for field, value in [('raw_body', SECRET), ('code', SECRET), ('field', SECRET), ('status', True),
            ('body_bytes', 65538), ('runtime_gate', True), ('retry_allowed', True), ('live_allowed', True),
            ('mutation_permitted', True), ('raw_retained', True), ('source', 'DEV')]:
            o = deepcopy(valid); o[field] = value
            with self.assertRaises(d.SafeError) as caught: d.encode(o)
            self.assertNotIn(SECRET, str(caught.exception))

    def test_codec_rejects_inconsistent_success_and_progress(self):
        for patch_value in [{'accepted': False}, {'code': 'TIMEOUT'}, {'phase': 'ADMISSION'},
            {'request_intent': False}, {'request_completed_locally': False},
            {'status': 401}, {'status': None}, {'body_bytes': None},
            {'content_type': 'OTHER'}, {'close_code': 'NOT_OPENED'}, {'slot_consumed': False}]:
            o = {**run(), **patch_value}
            with self.assertRaises(d.SafeError): d.encode(o)

    def test_codec_cannot_turn_denied_slot_into_success(self):
        o = {**run(), 'slot': 'DENIED'}
        with self.assertRaises(d.SafeError): d.encode(o)

    def test_source_gate_rejects_frozen_evidence_map_forgery(self):
        c = deepcopy(d.s.read(d.CAPSULE));c['retry1_run_file_sha256'] = {}
        original = d.s.read
        def read(path): return c if d.Path(path) == d.CAPSULE else original(path)
        with patch.object(d.s, 'read', side_effect=read):
            with self.assertRaises(d.SafeError): d.check_sources()

    def test_fake_repr_does_not_print_payload_or_header(self):
        self.assertNotIn(SECRET, repr(d.FakeCase(body=SECRET.encode(), content_type=SECRET)))

    def test_CLI_no_live_or_key_switch_and_default_has_no_network(self):
        with patch.object(d.http.client, 'HTTPConnection', side_effect=AssertionError('network')):
            out = io.StringIO()
            with redirect_stdout(out): self.assertEqual(d.main([]), 0)
            self.assertIn('OFFLINE_SOURCE_CHECK_PASS', out.getvalue())
        p = subprocess.run(['python', str(d.Path(d.__file__)), '--key', SECRET], capture_output=True)
        self.assertEqual(p.returncode, 2); self.assertNotIn(SECRET.encode(), p.stdout+p.stderr)

    def test_real_loopback_fixed_GET_synthetic_headers_no_redirect_follow_or_retry(self):
        seen = []; test = self
        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *_args): pass
            def do_GET(self):
                seen.append(self.path)
                if len(seen) == 1:
                    test.assertEqual(self.headers['Authorization'], 'Bearer sbp_SYNTHETIC')
                    self.send_response(302); self.send_header('Location', 'https://api.supabase.com/'+SECRET)
                    self.end_headers(); self.wfile.write(SECRET.encode())
                elif len(seen) == 2:
                    # Storage CONFIG is a Management API route, hence PAT.
                    test.assertEqual(self.headers['Authorization'], 'Bearer sbp_SYNTHETIC')
                    test.assertIsNone(self.headers.get('apikey'))
                    self.send_response(200); self.send_header('Content-Type', 'application/json')
                    self.end_headers(); self.wfile.write(json.dumps({'fileSizeLimit': 10485760, 'capabilities': {'object_versioning': True}, 'migrationVersion': SECRET}).encode())
                else:
                    test.assertEqual(self.headers['apikey'], 'sb_secret_SYNTHETIC')
                    test.assertIsNone(self.headers.get('Authorization'))
                    self.send_response(404); self.end_headers(); self.wfile.write(SECRET.encode())
        server = ThreadingHTTPServer(('127.0.0.1', 0), Handler)
        thread = threading.Thread(target=server.serve_forever, daemon=True); thread.start()
        try:
            wire = d.OfflineWire(test_origin='http://127.0.0.1:'+str(server.server_port))
            first = wire.dispatch('REST_CONFIG_PRE'); self.assertEqual(first['code'], 'HTTP_REDIRECT')
            self.assertEqual(wire.dispatch('REST_CONFIG_PRE')['code'], 'SLOT_ALREADY_USED')
            second = wire.dispatch('STORAGE_CONFIG_PRE'); self.assertTrue(second['accepted'])
            third = wire.dispatch('BUCKET_PRE'); self.assertTrue(third['accepted'])
            self.assertEqual(first['source'], 'NUMERIC_LOOPBACK'); self.assertEqual(len(seen), 3)
            for o in (first, second, third): self.assertNotIn(SECRET, d.encode(o).decode())
        finally:
            server.shutdown(); server.server_close(); thread.join(5)


if __name__ == '__main__': unittest.main()
