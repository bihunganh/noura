from copy import deepcopy
from datetime import datetime,timezone,timedelta
import ast
import json
import unittest

import d1_readonly_preflight_offline_v01 as p
import d1_readonly_test_fixtures_v01 as f


class Tests(unittest.TestCase):
    def test_source_capsule_preserves_v06_and_history(self):
        capsule=p.check_sources()
        self.assertEqual(len(capsule['protected_source_sha256']),853)
        self.assertEqual(len(capsule['protected_external_sha256']),229)

    def test_namespace_SQL_is_derived_with_only_two_projection_changes(self):
        self.assertEqual((p.ROOT/'tools/progress_runtime/d1_readonly_namespace_v01.READONLY.sql').read_text(encoding='utf-8'),p.namespace_sql())
        sql=p.namespace_sql()
        self.assertNotIn('noura_progress_api.phase_json(p)',sql)
        self.assertNotIn('noura_progress_api.metric_json(p)',sql)
        for marker in ["'global_entity_hits'","'preferences'","'phases'","'metrics'","'previews'","'receipts'","AS aliases_match","AS media_absent"]:
            self.assertIn(marker,sql)
        self.assertIn("'transaction_read_only'",sql)

    def test_audit_SQL_never_labels_executor_as_current_user(self):
        sql=p.audit_sql()
        self.assertEqual((p.ROOT/'tools/progress_runtime/d1_readonly_audit_v01.READONLY.sql').read_text(encoding='utf-8'),sql)
        self.assertIn("'current_user',current_user",sql)
        self.assertIn("'identity_source','PG_CATALOG_NOT_SESSION'",sql)
        self.assertIn("'execution_proof',false",sql)
        self.assertNotIn('SET ROLE',sql)

    def test_exact34_and_hash_unchanged_with_real_observer_identity(self):
        value=f.namespace();original=deepcopy(value)
        result=p.namespace_observation(value)
        self.assertEqual(result['namespace_sha256'],'a4d954d1983fd5310be888f37dd23d6732fc54529c281ba2824468a109714221')
        self.assertEqual(result['rows'],34)
        self.assertEqual(result['observer']['current_user'],p.ROLE)
        self.assertFalse(result['identity_normalized']);self.assertFalse(result['mutation_permitted'])
        self.assertEqual(value,original)

    def test_old_oracle_stays_rejecting_readonly_role(self):
        from test_sdk_read_runner import synthetic_metadata
        import sdk_read_runner as old
        v=synthetic_metadata('post');v['database']['base']['current_user']=p.ROLE
        with self.assertRaises(Exception):old.metadata(v,'post')

    def test_observer_must_be_exact_readonly_role_not_a_client_or_writer(self):
        for role in ['postgres','authenticated','anon','service_role','unknown']:
            with self.subTest(role=role):
                v=f.namespace();v['observer']['current_user']=role
                with self.assertRaises(Exception):p.namespace_observation(v)

    def test_observer_missing_read_scope_bypass_or_readonly_transaction_rejected(self):
        for mutate in [lambda v:v['observer'].update(transaction_read_only=False),
                       lambda v:v['observer'].update(read_all_data_member=False),
                       lambda v:v['observer']['role'].update(super=True),
                       lambda v:v['observer']['role'].update(bypass=False),
                       lambda v:v['observer']['role'].update(inherit=False),
                       lambda v:v['observer'].update(session_user='postgres'),
                       lambda v:v['snapshot']['sdk_read_metadata']['base'].update(current_user='postgres')]:
            value=f.namespace();mutate(value)
            with self.assertRaises(Exception):p.namespace_observation(value)

    def test_business_guards_schema_migrations_counts_aliases_stay_strict(self):
        for mutate in [lambda v:v['snapshot'].update(aliases_match=False),
                       lambda v:v['snapshot']['sdk_read_metadata']['base'].update(server_version='18.0'),
                       lambda v:v['snapshot']['sdk_read_metadata']['base'].update(storage_bucket_count=1),
                       lambda v:v['snapshot']['sdk_read_metadata']['base']['migrations'].pop(),
                       lambda v:v['snapshot']['sdk_read_metadata']['base']['schema'].update(private_policies=99),
                       lambda v:v['snapshot']['sdk_read_metadata']['base']['accounts'][0]['progress_counts'].update(previews=11),
                       lambda v:v['snapshot']['sdk_read_metadata']['base']['accounts'][0]['progress_counts'].update(account_preferences=True)]:
            value=f.namespace();mutate(value)
            with self.assertRaises(Exception):p.namespace_observation(value)

    def test_exact_owner_rows_and_duplicate_preview_multiset_preserved(self):
        for mutate in [lambda v:v['snapshot']['sdk_read_metadata']['namespace']['metrics'][0]['row'].update(version=999),
                       lambda v:v['snapshot']['sdk_read_metadata']['namespace']['previews'].pop(),
                       lambda v:v['snapshot']['sdk_read_metadata']['base']['accounts'][0].update(owner_id='CROSS_OWNER'),
                       lambda v:v['snapshot']['sdk_read_metadata']['namespace']['preferences'].append({'actor':'C','timezone':'UTC','version':1})]:
            value=f.namespace();mutate(value)
            with self.assertRaises(Exception):p.namespace_observation(value)

    def test_retained_expiry_and_clock_bounds_not_relaxed(self):
        for mutate in [lambda v:v['snapshot']['sdk_read_metadata']['namespace']['previews'][0].update(expired=False),
                       lambda v:v['snapshot']['sdk_read_metadata']['namespace']['previews'][0].update(expired=1)]:
            value=f.namespace();mutate(value)
            with self.assertRaises(Exception):p.namespace_observation(value)
        with self.assertRaises(Exception):p.namespace_observation(f.namespace(),at=(datetime.now(timezone.utc)+timedelta(minutes=6)).isoformat())

    def test_exact_known_infrastructure_delta_only(self):
        for stage in range(4):
            with self.subTest(stage=stage):self.assertEqual(p.namespace_observation(f.namespace(stage),stage=stage)['rows'],34)
        value=f.namespace(2);value['snapshot']['sdk_read_metadata']['base']['migrations'].append({'name':p.MIGRATIONS[0],'version':'DUPLICATE'})
        with self.assertRaises(Exception):p.namespace_observation(value,stage=2)

    def test_audit_can_record_failed_owner_flag_without_forging_writer(self):
        value,blue=f.audit();original=deepcopy(value)
        r=p.audit_observation(value,blue)
        self.assertEqual(r['observed_current_user'],p.ROLE)
        self.assertFalse(r['preconditions']['policy_owner_ok']);self.assertIn('policy_owner_ok',r['failed_preconditions'])
        self.assertTrue(r['declaration_observed'])
        self.assertFalse(r['executor_permission_proven']);self.assertFalse(r['actual_DDL_tested'])
        self.assertFalse(r['deployment_pass']);self.assertFalse(r['mutation_permitted']);self.assertEqual(value,original)

    def test_audit_inventory_and_invariants_match_frozen_structural_logic(self):
        from d1_postflight_offline_v03 import _audit_structure
        for stage in range(4):
            value,blue=f.audit(stage)
            old=deepcopy(value['audit']['d1_audit']);old['current_user']='postgres'
            expected=_audit_structure(old,blue);actual=p.audit_observation(value,blue)
            for key in ('inventory','inventory_sha256','invariant_sha256','stage','preconditions','failed_preconditions'):
                self.assertEqual(actual[key],expected[key])
            # This alteration is a test fixture comparison only, never production normalization.
            self.assertEqual(actual['observed_current_user'],p.ROLE)

    def test_audit_rejects_runtime_data_bucket_policy_or_owner_identity_drift(self):
        for mutate in [lambda v:v['audit']['d1_audit']['d1'].update(media={'schemas':[{'name':'bad'}],'relations':[],'functions':[]}),
                       lambda v:v['audit']['d1_audit'].update(enabled_rows=1),
                       lambda v:v['audit']['d1_audit'].update(api_relations=['LEAK']),
                       lambda v:v['audit']['d1_owner_capability'].update(current_user='postgres'),
                       lambda v:v['audit']['d1_owner_capability']['role'].update(bypass=False),
                       lambda v:v['audit']['d1_owner_capability'].update(database='other'),
                       lambda v:v.update(execution_proof=True),
                       lambda v:v['catalog_executor'].update(identity_source='CURRENT_SESSION')]:
            value,blue=f.audit();mutate(value)
            with self.assertRaises(Exception):p.audit_observation(value,blue)

    def test_no_policy_declaration_is_still_an_observation_not_ddl_admission(self):
        value,blue=f.audit();value['audit']['d1_owner_capability']['policy_grants']=None
        r=p.audit_observation(value,blue)
        self.assertFalse(r['declaration_observed']);self.assertFalse(r['mutation_permitted'])
        self.assertIn('EXECUTOR_DDL_UNPROVEN',r['blockers'])


if __name__=='__main__':unittest.main()
