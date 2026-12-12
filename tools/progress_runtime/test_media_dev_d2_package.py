"""Offline artifact checks only: no DB apply, network, subprocess or real keys."""
from pathlib import Path
import socket
import unittest
from unittest.mock import patch

import media_dev_d2_package as d2


class PackageTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.sql, cls.manifest = d2.compile_package()

    def test_deterministic_existing_artifacts(self):
        self.assertEqual(d2.check(), self.manifest)
        self.assertEqual(d2.compile_package(), (self.sql, self.manifest))

    def test_six_sources_unchanged_with_original_order(self):
        self.assertEqual(len(d2.FILES), 6)
        positions = [self.sql.index('-- SOURCE ' + name) for name in d2.FILES]
        self.assertEqual(positions, sorted(positions))
        self.assertTrue(self.sql.endswith('COMMIT;\n'))
        self.assertEqual(self.sql.count('\nBEGIN;\n'), 1)
        self.assertEqual(self.sql.count('\nCOMMIT;\n'), 1)

    def test_no_source_import_execution(self):
        source = Path(d2.__file__).read_text(encoding='utf-8')
        self.assertIn('ast.literal_eval', source)
        self.assertNotIn('import d1_', source)
        with patch.object(socket, 'create_connection', side_effect=AssertionError('No network')):
            d2.check()

    def test_every_fixed_source_mismatch_blocks(self):
        original = d2.checked
        for name in [*d2.FILES, d2.GUARD_FILE, *self.manifest['read_only_sources']]:
            def mismatch(root, target, digest, selected=name):
                if target == selected:
                    raise ValueError('SYNTHETIC_MISMATCH')
                return original(root, target, digest)
            with self.subTest(name=name), patch.object(d2, 'checked', side_effect=mismatch):
                with self.assertRaises(ValueError):
                    d2.compile_package()

    def test_boundary_rewriter_rejects_unreviewed_shape(self):
        for value in ['BEGIN;\nCOMMIT;', '\nBEGIN;\nSELECT 1;',
                      '\nBEGIN;\nBEGIN;\nSELECT 1;\nCOMMIT;',
                      '\nBEGIN;\nCOMMIT;\nSELECT 1;\nCOMMIT;']:
            with self.subTest(value=value), self.assertRaises(ValueError):
                d2.body(value)

    def test_plpgsql_bodies_unchanged_inside_outer_transaction(self):
        for name, expected in d2.FILES.items():
            self.assertIn(d2.body(d2.checked(d2.ROOT, name, expected)), self.sql)
        self.assertEqual(len(self.manifest['expected_function_body_sha256_lf']), 27)
        self.assertEqual(set(map(len, self.manifest['expected_function_body_sha256_lf'].values())), {64})

    def test_original_executor_guard_and_postconditions_present(self):
        self.assertLess(self.sql.index('$noura_executor_guard_v01$'), self.sql.index('-- SOURCE '))
        for text in ['current_user <> \'postgres\'', 'transaction_read_only',
                     "runtime_config WHERE enabled", 'D2 must not create application rows',
                     'D2 unfenced writer grant forbidden', "relkind='r'", 'client function access forbidden']:
            self.assertIn(text, self.sql)

    def test_no_storage_dml_or_runtime_enable(self):
        self.assertNotIn('INSERT INTO storage.', self.sql)
        self.assertNotIn('UPDATE storage.', self.sql)
        self.assertNotIn('DELETE FROM storage.', self.sql)
        self.assertIn('VALUES(true,false)', self.sql)
        self.assertNotIn('ALTER ROLE', self.sql)
        self.assertNotIn('ALTER SYSTEM', self.sql)

    def test_fourteen_slots_are_unique_and_mutations_only_two(self):
        slots = self.manifest['slots']
        self.assertEqual(len(slots), 14)
        self.assertEqual(len({s['slot'] for s in slots}), 14)
        self.assertEqual([s['slot'] for s in slots if s['mutation']], ['APPLY_BUNDLE', 'BUCKET_CREATE'])
        self.assertEqual(slots[6]['slot'], 'APPLY_BUNDLE')
        self.assertEqual(slots[7]['slot'], 'BUCKET_CREATE')

    def test_no_execution_authority_or_automatic_retry(self):
        for field in ['execution_authorized', 'input_collection_authorized',
                      'old_D1_replay_allowed', 'automatic_retry',
                      'executor_permission_preproven', 'guard_DB_tested']:
            self.assertIs(self.manifest[field], False)
        self.assertTrue(self.manifest['not_product_acceptance'])

    def test_exact_scoped_mcp_binding(self):
        m = self.manifest
        self.assertEqual(m['connection'], 'supabase_noura_scoped')
        self.assertEqual(m['migration']['tool'], 'mcp__supabase_noura_scoped__apply_migration')
        self.assertEqual(m['migration']['project_id'], d2.PROJECT)
        self.assertEqual(m['migration']['query_sha256'], d2.sha(self.sql.encode()))
        self.assertEqual(m['max_caller_slots'], 14)

    def test_actual_request_argument_shapes_match_available_tool_schema(self):
        a = d2.request_arguments('APPLY_BUNDLE')
        self.assertEqual(set(a['arguments']), {'name', 'project_id', 'query'})
        self.assertEqual(a['arguments']['query'], self.sql)
        for slot in ['AUDIT_PRE', 'NAMESPACE_POST']:
            self.assertEqual(set(d2.request_arguments(slot)['arguments']), {'project_id', 'query'})
        self.assertEqual(d2.request_arguments('PROJECT_PRE')['arguments'], {'id': d2.PROJECT})
        for slot in ['DROP', 'AUTH', 'BUCKET_VERIFY', 'PROJECT_RETRY']:
            with self.assertRaises(ValueError):
                d2.request_arguments(slot)

    def test_no_keys_or_auth_request_in_declared_https_arguments(self):
        for step in self.manifest['slots']:
            value = d2.request_arguments(step['slot'])
            if value['tool'] == 'private_https':
                self.assertIn(value['arguments']['host'], ['api.supabase.com', d2.PROJECT + '.supabase.co'])
                self.assertNotIn('headers', value['arguments'])
                self.assertNotIn('/auth/', value['arguments']['path'])
        self.assertFalse(self.manifest['private_bridge_D2_binding_verified'])
        self.assertTrue(self.manifest['scope_review_is_not_start_approval'])

    def test_bucket_is_private_empty_target_no_upsert(self):
        b = self.manifest['bucket_create']
        self.assertEqual(b['host'], d2.PROJECT + '.supabase.co')
        self.assertEqual(b['method'], 'POST')
        self.assertEqual(b['path'], '/storage/v1/bucket')
        self.assertEqual(b['body']['public'], False)
        self.assertEqual(b['body']['versioning_status'], 'DISABLED')
        self.assertEqual(b['body']['file_size_limit'], 5242880)
        self.assertNotIn('objects', b['path'])

    def test_audit_never_accepts_rls_filtered_zero_as_absence(self):
        sql = d2.audit_query()
        for part in ['count_visibility_verified', 'rolsuper OR rolbypassrls',
                     "has_table_privilege(current_user,c.oid,'SELECT')",
                     'ELSE NULL END', 'function_body_sha256_lf']:
            self.assertIn(part, sql)
        self.assertNotIn('CREATE FUNCTION', sql)
        self.assertNotIn('GRANT SELECT', sql)

    def test_committed_artifact_tampering_rejected(self):
        real = Path.read_text
        for selected in [d2.BUNDLE, d2.MANIFEST, d2.AUDIT]:
            def changed(path, *args, target=selected, **kwargs):
                value = real(path, *args, **kwargs)
                return value + 'x' if path == d2.ROOT / target else value
            with self.subTest(file=selected), patch.object(Path, 'read_text', changed):
                with self.assertRaises((ValueError, __import__('json').JSONDecodeError)):
                    d2.check()


if __name__ == '__main__':
    unittest.main(verbosity=2)
