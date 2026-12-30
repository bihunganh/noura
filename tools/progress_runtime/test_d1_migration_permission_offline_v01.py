from copy import deepcopy
import unittest
from unittest.mock import patch

import d1_migration_permission_offline_v01 as m
import d1_readonly_test_fixtures_v01 as fixture


def declaration():
    return {'kind':'OWNER_DECLARED_EXISTING_SCOPE_NOT_REVALIDATED',
        'project_id':m.integrated.observer.PROJECT['id'],'project_only':True,
        'database_read':True,'migrations_write':True,'database_write':False}


class Tests(unittest.TestCase):
    def test_wrapper_preserves_original_DDL_exactly_and_adds_no_elevation(self):
        for slot in m.SOURCES:
            plan=m.migration_proposal(slot);source=(m.ROOT/plan['source']).read_text(encoding='utf-8')
            self.assertEqual(plan['arguments']['query'].replace(m.GUARD,'',1),source)
            self.assertLess(plan['arguments']['query'].index(m.GUARD),plan['arguments']['query'].index('CREATE '))
            self.assertIn("current_user <> 'postgres'",m.GUARD)
            self.assertIn("current_setting('transaction_read_only')",m.GUARD)
            self.assertNotIn('SET ROLE',m.GUARD);self.assertNotIn('GRANT ',m.GUARD)
            self.assertNotIn('DISABLE ROW LEVEL SECURITY',m.GUARD)
            self.assertFalse(plan['guard_DB_tested']);self.assertFalse(plan['mutation_permitted'])

    def test_arguments_use_scoped_migration_tool_project_and_new_hash(self):
        old=m.integrated.read(m.integrated.PREDECESSOR)
        for slot in m.SOURCES:
            plan=m.migration_proposal(slot)
            self.assertEqual(plan['tool'],'mcp__supabase_noura_scoped__apply_migration')
            self.assertEqual(plan['arguments']['project_id'],m.integrated.observer.PROJECT['id'])
            self.assertEqual(plan['arguments']['name'],m.SOURCES[slot][1])
            prior=next(x for x in old['slots'] if x['slot']==slot)
            self.assertNotEqual(plan['arguments_sha256'],prior['arguments_sha256'])
            self.assertTrue(plan['new_manifest_and_owner_start_required'])

    def test_bucket_auth_rawsql_are_not_migration_slots(self):
        for slot in ('BUCKET_CREATE','AUTH','execute_sql','APPLY_OTHER'):
            with self.assertRaises(Exception):m.migration_proposal(slot)

    def test_scope_catalog_and_synthetic_claim_never_become_executor_proof(self):
        audit,blue=fixture.audit();before=deepcopy(audit)
        for claim in (None,{'kind':'SYNTHETIC_TEST_ONLY'},{'kind':'CATALOG_DECLARATION_ONLY'}):
            result=m.permission_observation(audit,token_declaration=declaration(),executor_claim=claim)
            self.assertTrue(result['minimum_token_scope_declared_not_revalidated'])
            self.assertTrue(result['catalog_declaration_observed'])
            self.assertFalse(result['observer_policy_owner_ok']);self.assertEqual(result['actual_observer'],'supabase_read_only_user')
            self.assertFalse(result['executor_permission_proven']);self.assertFalse(result['mutation_permitted'])
            self.assertFalse(result['direct_SQL_fallback_allowed']);self.assertFalse(result['token_elevation_requested'])
        self.assertEqual(audit,before)

    def test_missing_or_insufficient_scope_is_observed_without_auto_elevation(self):
        audit,blue=fixture.audit()
        for change in (None,{'migrations_write':False},{'project_only':False},{'database_read':False}):
            scope=None if change is None else {**declaration(),**change}
            result=m.permission_observation(audit,token_declaration=scope)
            self.assertFalse(result['minimum_token_scope_declared_not_revalidated'])
            self.assertFalse(result['token_elevation_requested'])

    def test_wrong_project_bool_alias_credentials_and_fake_attestations_rejected(self):
        audit,blue=fixture.audit()
        for change in ({'project_id':'other'},{'migrations_write':1},{'token':'SYNTHETIC_RAW_TOKEN'}):
            with self.assertRaises(Exception):m.permission_observation(audit,token_declaration={**declaration(),**change})
        with self.assertRaises(Exception):m.permission_observation(audit,executor_claim={'kind':'PROVIDER_ATTESTED','role':'postgres'})

    def test_no_network_or_provider_input_is_needed_for_permission_review(self):
        audit,blue=fixture.audit()
        with patch('socket.socket.connect',side_effect=AssertionError('DEV')),patch('getpass.getpass',side_effect=AssertionError('INPUT')):
            self.assertFalse(m.permission_observation(audit)['live_allowed'])
            self.assertFalse(m.migration_proposal('APPLY_DENY')['mutation_permitted'])

    def test_global_readonly_mode_is_separate_from_scope_and_never_inferred(self):
        audit,blue=fixture.audit()
        for mode in (None,False,True):
            result=m.permission_observation(audit,token_declaration=declaration(),client_read_only=mode)
            self.assertIs(result['client_global_read_only_mode'],mode)
            self.assertEqual('CLIENT_READONLY_MODE_BLOCKS_MIGRATION' in result['blockers'],mode is True)
            self.assertFalse(result['executor_permission_proven'])
        with self.assertRaises(Exception):m.permission_observation(audit,client_read_only=1)


if __name__=='__main__':unittest.main()
