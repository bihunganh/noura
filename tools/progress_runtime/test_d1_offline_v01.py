"""Loopback HTTP, durable-intent and failure tests; no hosted calls/credentials."""
import copy
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import tempfile
import threading
import unittest
from unittest.mock import patch

import d1_offline_v01 as d


class Lab:
    """Synthetic admin/Storage bridge, not live proof or real Storage."""
    def __init__(self):
        self.recipe = d.Recipe(*[str(i)*64 for i in range(1, 6)])
        self.deny = False
        self.media = False
        self.bucket = None
        self.sources = []
        self.calls = []
        self.counts = {}
        self.catalog_edit = lambda value, n: value
        self.fault = lambda path, n, value: (200, value)
        self.sql_apply = None
        self.catalog_hook = None
        self.bucket_create = None

    def catalog(self):
        if self.catalog_hook: return self.catalog_hook()
        r = self.recipe
        return {'mode': r.mode, 'project': d.PROJECT,
                'namespace_sha256': d.NAMESPACE, 'namespace_rows': 34,
                'old_schema_sha256': r.old_schema, 'other_storage_sha256': r.other_storage,
                'old_migrations_sha256': r.old_migrations,
                'deny_catalog_sha256': r.deny_catalog if self.deny else None,
                'media_catalog_sha256': r.media_catalog if self.media else None,
                'migration_sources': list(self.sources),
                'runtime_enabled': False if self.media else None,
                'other_media_rows': 0, 'bucket': copy.deepcopy(self.bucket),
                'storage_rls': True, 'policy_owner_ok': True,
                'client_bypass_absent': True, 'versioning_supported': True,
                'exposed_schemas': list(r.exposed_schemas)}

    def __enter__(self):
        lab = self
        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *_): pass
            def do_GET(self): self.handle_request()
            def do_POST(self): self.handle_request()
            def handle_request(self):
                try:
                    lab.calls.append((self.command, self.path))
                    n = lab.counts[self.path] = lab.counts.get(self.path, 0)+1
                    length = int(self.headers.get('Content-Length', 0))
                    if length > 65536: raise ValueError()
                    body = None if not length else d.strict_json(self.rfile.read(length))
                    if self.path.startswith('/storage/'):
                        assert self.headers.get('apikey') == d.SYNTHETIC_KEY
                        assert 'Authorization' not in self.headers
                    if self.path == '/offline/d1/project':
                        value = {'id': d.PROJECT, 'name': 'noura-dev',
                                 'status': 'ACTIVE_HEALTHY', 'mode': lab.recipe.mode}
                    elif self.path == '/offline/d1/catalog':
                        value = lab.catalog_edit(lab.catalog(), n)
                    elif self.path == '/offline/d1/apply':
                        assert body['index'] == len(lab.sources) and len(lab.sources) < 2
                        assert __import__('hashlib').sha256(body['sql'].encode()).hexdigest() == body['sha256']
                        if lab.sql_apply: lab.sql_apply(body['index'], body['sql'])
                        lab.sources.append(body['sha256'])
                        if body['index'] == 0: lab.deny = True
                        else: lab.media = True
                        value = {'applied_sha256': body['sha256']}
                    elif self.path == '/storage/v1/bucket' and self.command == 'POST':
                        assert body == d.BUCKET and lab.bucket is None and lab.media
                        if lab.bucket_create: lab.bucket_create(body)
                        lab.bucket = {**d.BUCKET, 'lifecycle_configuration': None, 'all_version_objects': 0}
                        value = {'name': 'progress-private'}
                    elif self.path == '/storage/v1/bucket/progress-private' and self.command == 'GET':
                        if lab.bucket is None:
                            self.send_response(404); self.end_headers(); return
                        value = lab.bucket
                    else: raise ValueError()
                    status, value = lab.fault(self.path, n, copy.deepcopy(value))
                    raw = value if isinstance(value, bytes) else d.canonical(value)
                    self.send_response(status)
                    self.send_header('Content-Type', 'application/json')
                    self.send_header('Content-Length', str(len(raw)))
                    self.end_headers(); self.wfile.write(raw)
                except Exception:
                    self.send_response(500); self.end_headers()
        self.server = ThreadingHTTPServer(('127.0.0.1', 0), Handler)
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()
        self.http = d.LoopbackHTTP('http://127.0.0.1:'+str(self.server.server_port))
        self.admin, self.storage = d.AdminBridge(self.http), d.StorageBridge(self.http)
        return self

    def __exit__(self, *_):
        self.server.shutdown(); self.server.server_close(); self.thread.join(5)


class D1Tests(unittest.TestCase):
    def execute(self, lab, directory, journal=None):
        j = journal or d.Journal(Path(directory)/'claim', lab.recipe)
        return d.Runner(lab.recipe, lab.admin, lab.storage, j).run()

    def test_success_all12slots_and_intent_before_every_socket(self):
        with tempfile.TemporaryDirectory() as td, Lab() as lab:
            journal = d.Journal(Path(td)/'claim', lab.recipe)
            original = lab.http.request
            def observed(*args, **kwargs):
                events = [json.loads(x) for x in (journal.root/'events.jsonl').read_text().splitlines()]
                self.assertEqual(events[-1]['state'], 'dispatched')
                return original(*args, **kwargs)
            with patch.object(lab.http, 'request', side_effect=observed):
                result = self.execute(lab, td, journal)
            self.assertEqual(result['status'], 'PASS')
            self.assertEqual(len(lab.calls), 12)
            self.assertEqual(result['verified_slots'], list(d.SLOTS))
            events = [json.loads(x) for x in (journal.root/'events.jsonl').read_text().splitlines()]
            self.assertEqual([x['seq'] for x in events], list(range(48)))

    def test_claim_collision_never_reopens(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)/'claim'; j = d.Journal(root, Lab().recipe); j.close()
            before = (root/'claim.json').read_bytes()
            with self.assertRaises(FileExistsError): d.Journal(root, Lab().recipe)
            self.assertEqual(before, (root/'claim.json').read_bytes())

    def test_partial_directory_claim_collision(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)/'claim'; root.mkdir()
            with self.assertRaises(FileExistsError): d.Journal(root, Lab().recipe)

    def test_remote_and_ambiguous_origins_denied_before_socket(self):
        for origin in ['https://'+d.PROJECT+'.supabase.co', 'http://localhost:1234',
                       'http://127.0.0.2:1234', 'http://127.0.0.1:1234/',
                       'http://user:pass@127.0.0.1:1234', 'http://127.0.0.1:1234?x=1',
                       'https://127.0.0.1:1234', 'http://2130706433:1234']:
            with self.subTest(origin=origin), self.assertRaises(d.Stop): d.LoopbackHTTP(origin)

    def test_origin_mutation_rechecked_before_dispatch(self):
        with tempfile.TemporaryDirectory() as td, Lab() as lab:
            lab.http.origin = 'https://'+d.PROJECT+'.supabase.co'
            self.assertEqual(self.execute(lab, td)['status'], 'STOP')
            self.assertEqual(lab.calls, [])

    def test_rejects_auth_object_and_other_bucket_routes(self):
        h = d.LoopbackHTTP('http://127.0.0.1:1')
        for method, path in [('POST', '/auth/v1/token'), ('GET', '/storage/v1/object/x'),
                             ('DELETE', '/storage/v1/bucket/progress-private'),
                             ('GET', '/storage/v1/bucket/other')]:
            with self.subTest(path=path), self.assertRaises(d.Stop): h.request(method, path, storage=True)

    def test_snapshot_preconditions_fail_closed_no_mutation(self):
        bads = {'namespace_rows': 33, 'namespace_sha256': 'f'*64,
                'old_schema_sha256': 'f'*64, 'other_storage_sha256': 'f'*64,
                'old_migrations_sha256': 'f'*64, 'storage_rls': False,
                'policy_owner_ok': False, 'client_bypass_absent': False,
                'versioning_supported': False, 'exposed_schemas': ['public', 'noura_media_api'],
                'project': 'other', 'other_media_rows': 1, 'mode': 'LIVE',
                'migration_sources': ['unknown']}
        for field, value in bads.items():
            with self.subTest(field=field), tempfile.TemporaryDirectory() as td, Lab() as lab:
                lab.catalog_edit = lambda v, n, k=field, x=value: {**v, k: x}
                result = self.execute(lab, td)
                self.assertEqual(result['status'], 'STOP')
                self.assertFalse(any(x[1] in ('/offline/d1/apply', '/storage/v1/bucket') for x in lab.calls))

    def test_unknown_snapshot_key_rejected(self):
        with tempfile.TemporaryDirectory() as td, Lab() as lab:
            lab.catalog_edit = lambda v, n: {**v, 'unknown': True}
            self.assertEqual(self.execute(lab, td)['status'], 'STOP')

    def test_bucket_collision_before_apply(self):
        with tempfile.TemporaryDirectory() as td, Lab() as lab:
            lab.bucket = {**d.BUCKET, 'lifecycle_configuration': None, 'all_version_objects': 0}
            result = self.execute(lab, td)
            self.assertEqual(result['status'], 'STOP'); self.assertEqual(lab.sources, [])

    def test_committed_apply_unknown_stops_and_preserves_partial_infra(self):
        with tempfile.TemporaryDirectory() as td, Lab() as lab:
            lab.fault = lambda p, n, v: (500, {'secret': 'DO_NOT_LOG'}) if p == '/offline/d1/apply' else (200, v)
            result = self.execute(lab, td)
            self.assertEqual(result['status'], 'STOP'); self.assertTrue(result['postflight_verified'])
            self.assertTrue(lab.deny); self.assertFalse(lab.media)
            self.assertEqual(lab.counts['/offline/d1/apply'], 1)
            content = ''.join(p.read_text() for p in (Path(td)/'claim').iterdir())
            self.assertNotIn('DO_NOT_LOG', content); self.assertNotIn(d.SYNTHETIC_KEY, content)

    def test_commit_unknown_bucket_create_no_resend(self):
        with tempfile.TemporaryDirectory() as td, Lab() as lab:
            lab.fault = lambda p, n, v: (500, {}) if p == '/storage/v1/bucket' else (200, v)
            result = self.execute(lab, td)
            self.assertEqual(result['status'], 'STOP'); self.assertIsNotNone(lab.bucket)
            self.assertTrue(result['postflight_verified']); self.assertEqual(lab.counts['/storage/v1/bucket'], 1)

    def test_wrong_ack_stops_before_next_apply(self):
        with tempfile.TemporaryDirectory() as td, Lab() as lab:
            lab.fault = lambda p, n, v: (200, {'applied_sha256': 'f'*64}) if p == '/offline/d1/apply' else (200, v)
            self.assertEqual(self.execute(lab, td)['status'], 'STOP')
            self.assertEqual(len(lab.sources), 1)

    def test_drift_after_deny_stops_before_rpc(self):
        with tempfile.TemporaryDirectory() as td, Lab() as lab:
            lab.catalog_edit = lambda v, n: {**v, 'old_schema_sha256': 'f'*64} if n >= 2 else v
            result = self.execute(lab, td)
            self.assertEqual(result['status'], 'STOP'); self.assertEqual(len(lab.sources), 1)
            self.assertTrue(result['admin_postflight_required'])

    def test_postflight_mismatch_cannot_pass(self):
        with tempfile.TemporaryDirectory() as td, Lab() as lab:
            lab.catalog_edit = lambda v, n: {**v, 'runtime_enabled': True} if n == 4 else v
            result = self.execute(lab, td)
            self.assertEqual(result['status'], 'STOP'); self.assertTrue(result['admin_postflight_required'])

    def test_missing_versioning_public_bucket_objects_or_lifecycle_reject(self):
        for key, value in [('versioning_status', None), ('public', True),
                           ('all_version_objects', 1), ('lifecycle_configuration', {}),
                           ('allowed_mime_types', ['image/png'])]:
            with self.subTest(key=key), tempfile.TemporaryDirectory() as td, Lab() as lab:
                def fault(p, n, v):
                    if p.endswith('/progress-private') and isinstance(v, dict): v[key] = value
                    return 200, v
                lab.fault = fault
                self.assertEqual(self.execute(lab, td)['status'], 'STOP')

    def test_redirect_and_response_bounds_no_retry(self):
        for status, payload in [(302, {}), (401, {'secret': 'DO_NOT_LOG'}),
                                (200, b'{' + b' '*65537), (200, b'{"a":1,"a":2}'),
                                (200, b'{"a":NaN}')]:
            with self.subTest(status=status, size=len(str(payload))), tempfile.TemporaryDirectory() as td, Lab() as lab:
                lab.fault = lambda p, n, v: (status, payload) if p == '/offline/d1/project' else (200, v)
                result = self.execute(lab, td)
                self.assertEqual(result['status'], 'STOP'); self.assertEqual(lab.sources, [])

    def test_disk_failure_before_intent_no_requests(self):
        with tempfile.TemporaryDirectory() as td, Lab() as lab:
            j = d.Journal(Path(td)/'claim', lab.recipe)
            j.stream.close()
            result = self.execute(lab, td, j)
            self.assertTrue(result['journal_io_failed']); self.assertEqual(lab.calls, [])

    def test_journal_failure_after_dispatch_no_more_requests(self):
        with tempfile.TemporaryDirectory() as td, Lab() as lab:
            j = d.Journal(Path(td)/'claim', lab.recipe); original = lab.http.request
            def fault(*a, **kw):
                value = original(*a, **kw); j.stream.close(); return value
            with patch.object(lab.http, 'request', side_effect=fault): result = self.execute(lab, td, j)
            self.assertTrue(result['journal_io_failed']); self.assertEqual(len(lab.calls), 1)

    def test_preflight_age_expired_no_mutation(self):
        with tempfile.TemporaryDirectory() as td, Lab() as lab:
            with patch.object(d.time, 'monotonic', side_effect=[0, 31]):
                result = self.execute(lab, td)
            self.assertEqual(result['status'], 'STOP'); self.assertEqual(lab.sources, [])

    def test_boolean_rowcount_not_integer_proof(self):
        with tempfile.TemporaryDirectory() as td, Lab() as lab:
            lab.catalog_edit = lambda v, n: {**v, 'namespace_rows': True}
            self.assertEqual(self.execute(lab, td)['status'], 'STOP')

    def test_gate_and_cli_package(self):
        self.assertFalse(d.check_package()['live_permitted'])
        for option in ('--live', '--auth', '--credentials', '--apply', '--activate'):
            with self.subTest(option=option), self.assertRaises(SystemExit) as e:
                d.main([option])
            self.assertEqual(e.exception.code, 2)

    def test_incomplete_source_capsule_rejected(self):
        original = d.file_json(d.ROOT/d.PACKAGE)
        original['source_sha256'].pop('supabase/proposals/progress_media_grants_v01.sql')
        read = d.file_json
        def modified(path): return original if Path(path) == d.ROOT/d.PACKAGE else read(path)
        with patch.object(d, 'file_json', side_effect=modified), self.assertRaises(d.Stop):
            d.check_package()

    def test_failed_source_check_makes_no_requests(self):
        with tempfile.TemporaryDirectory() as td, Lab() as lab:
            with patch.object(d, 'check_package', side_effect=d.Stop()):
                result = self.execute(lab, td)
            self.assertEqual(result['status'], 'STOP'); self.assertEqual(lab.calls, [])

    def test_source_drift_before_second_mutation_stops(self):
        with tempfile.TemporaryDirectory() as td, Lab() as lab:
            original = d.check_package
            calls = []
            def check():
                calls.append(1)
                if len(calls) == 3: raise d.Stop()
                return original()
            with patch.object(d, 'check_package', side_effect=check): result = self.execute(lab, td)
            self.assertEqual(result['status'], 'STOP'); self.assertEqual(len(lab.sources), 1)

    def test_close_failure_cannot_leave_pass_result(self):
        with tempfile.TemporaryDirectory() as td, Lab() as lab:
            j = d.Journal(Path(td)/'claim', lab.recipe)
            close = j.close
            def broken_close(): close(); j.bad = True
            with patch.object(j, 'close', side_effect=broken_close): result = self.execute(lab, td, j)
            self.assertEqual(result['status'], 'STOP'); self.assertTrue(result['admin_postflight_required'])

    def test_result_file_collision_preserves_existing_bytes(self):
        with tempfile.TemporaryDirectory() as td, Lab() as lab:
            j = d.Journal(Path(td)/'claim', lab.recipe)
            (j.root/'result.json').write_text('preserve')
            result = self.execute(lab, td, j)
            self.assertEqual(result['status'], 'STOP')
            self.assertEqual((j.root/'result.json').read_text(), 'preserve')


if __name__ == '__main__': unittest.main()
