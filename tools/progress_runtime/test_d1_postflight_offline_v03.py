"""Synthetic observer/proposal tests plus immutable historical replay. No DEV."""
from copy import deepcopy
from datetime import timedelta
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import d1_postflight_offline_v03 as p


SIX=['PROJECT_PRE','NAMESPACE_PRE','AUDIT_PRE','AUDIT_POST','NAMESPACE_POST','PROJECT_POST']


def declared():
    grants=json.dumps({'postgres':['storage.objects','storage.buckets']})
    return {'current_user':'postgres','session_user':'postgres','role':{'name':'postgres','super':False,'bypass':True},
      'supautils_version':'SYNTHETIC_DECLARATION_NOT_A_LOADED_LIBRARY','policy_grants':grants,
      'settings':[{'name':'shared_preload_libraries','setting':'pg_stat_statements,supautils','context':'postmaster','pending_restart':False},
        {'name':'supautils.version','setting':'SYNTHETIC_DECLARATION_NOT_A_LOADED_LIBRARY','context':'internal','pending_restart':False},
        {'name':'supautils.policy_grants','setting':grants,'context':'superuser','pending_restart':False}],
      'targets':[{'schema':'storage','name':x,'owner':'synthetic_storage_owner','owner_usage':False,'owner_member':False,'rls':True,'client_owner_membership':[]} for x in ('objects','buckets')]}


class PostflightTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.package=p.old.check_package();p.old.frozen_reader()
        from test_d1_deployment_v02 import Model
        cls.Model=Model

    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory();self.m=self.Model(self.package,self.tmp.name)
        self.raw=self.m.audit();self.blue=self.m.blue
        self.raw['d1']['policy_owner_ok']=False

    def tearDown(self):self.tmp.cleanup()

    def observe(self,raw=None):return p.audit_observation(self.raw if raw is None else raw,self.blue)

    def comparison(self,raw=None,slots=None):
        pre=self.observe();post=deepcopy(self.raw if raw is None else raw)
        post['observed_at']=(p.old.stamp(self.raw['observed_at'])+timedelta(seconds=2)).isoformat()
        ns1=p.namespace_observation(self.m.row(),'pre',0,self.m.p['SR2_namespace_stable_sha256'])
        row=self.m.row();row['sdk_read_metadata']['observed_at']=(p.old.stamp(ns1['observed_at'])+timedelta(seconds=2)).isoformat()
        ns2=p.namespace_observation(row,'post',0,self.m.p['SR2_namespace_stable_sha256'])
        return p.classify_postflight(pre,self.observe(post),ns1,ns2,SIX if slots is None else slots)

    def test_owner_false_is_recorded_without_coercion_or_mutation_permission(self):
        before=deepcopy(self.raw);r=self.observe()
        self.assertTrue(r['interpreted']);self.assertFalse(r['preconditions']['policy_owner_ok'])
        self.assertEqual(r['failed_preconditions'],['policy_owner_ok']);self.assertFalse(r['mutation_permitted'])
        self.assertEqual(self.raw,before)

    def test_original_owner_guard_still_rejects_same_payload(self):
        with self.assertRaises(Exception):p.old.audit_summary(self.raw,self.blue)

    def test_each_failed_predicate_remains_visible(self):
        for key in ('storage_rls','policy_owner_ok','client_role_graph_safe'):
            raw=self.m.audit();raw['d1'][key]=False;r=self.observe(raw)
            self.assertTrue(r['interpreted']);self.assertIn(key,r['failed_preconditions'])
            self.assertFalse(r['deployment_pass'])

    def test_invalid_predicate_not_coerced_to_boolean(self):
        for value in (None,0,1,'false'):
            raw=deepcopy(self.raw);raw['d1']['policy_owner_ok']=value
            self.assertFalse(self.observe(raw)['interpreted'])

    def test_historical_timestamp_is_not_freshness_permit(self):
        self.raw['observed_at']='2000-01-01T00:00:00Z'
        self.assertTrue(self.observe()['interpreted']);self.assertFalse(self.observe()['mutation_permitted'])

    def test_complete_unchanged_stop_needs_no_successful_preflight_receipt(self):
        r=self.comparison();self.assertEqual(r['status'],'FAILED_PREFLIGHT_NO_MUTATION_BASELINE_UNCHANGED')
        self.assertFalse(r['deployment_pass']);self.assertFalse(r['mutation_permitted'])

    def test_even_all_true_preconditions_do_not_produce_deployment_pass(self):
        self.raw['d1']['policy_owner_ok']=True
        r=self.comparison();self.assertEqual(r['status'],'STOPPED_NO_MUTATION_BASELINE_UNCHANGED')
        self.assertFalse(r['deployment_pass'])

    def test_missing_or_duplicate_ledger_slots_rejected(self):
        for slots in (SIX[:-1],SIX+[SIX[0]],SIX+['UNKNOWN']):
            with self.assertRaises(Exception):self.comparison(slots=slots)

    def test_out_of_order_observer_or_namespace_time_not_unchanged(self):
        pre=self.observe();ns=p.namespace_observation(self.m.row(),'pre',0,self.m.p['SR2_namespace_stable_sha256'])
        r=p.classify_postflight(pre,pre,ns,ns,SIX)
        self.assertEqual(r['status'],'DRIFT_OR_OUT_OF_ORDER_NO_SUCCESS_CLAIM')

    def test_namespace_row_count_cannot_be_relabelled_as_34(self):
        ns=p.namespace_observation(self.m.row(),'pre',0,self.m.p['SR2_namespace_stable_sha256']);ns['rows']=33
        with self.assertRaises(Exception):p.classify_postflight(self.observe(),self.observe(),ns,ns,SIX)

    def test_any_mutation_dispatch_requires_reconciliation_even_without_commit(self):
        for slot in p.old.MUTATIONS:
            r=self.comparison(slots=SIX+[slot])
            self.assertEqual(r['status'],'MUTATION_DISPATCHED_OUTCOME_REQUIRES_RECONCILIATION')
            self.assertFalse(r['deployment_pass'])

    def test_function_and_role_drift_not_reported_unchanged(self):
        for key in ('functions','roles'):
            raw=deepcopy(self.raw);raw[key].append({'schema':'public','signature':'changed()'} if key=='functions' else {'name':'changed'})
            self.assertEqual(self.comparison(raw)['status'],'DRIFT_OR_OUT_OF_ORDER_NO_SUCCESS_CLAIM')

    def test_malformed_or_noncanonical_catalog_is_recorded_as_uninterpretable(self):
        raw=deepcopy(self.raw);raw['d1']['deny']=[{'name':'foreign'}]
        self.assertFalse(self.observe(raw)['interpreted'])
        self.assertEqual(self.comparison(raw)['status'],'UNINTERPRETABLE_POSTFLIGHT_NO_SUCCESS_CLAIM')

    def test_namespace_real_oracle_detects_changed_content_equal_count(self):
        row=self.m.row();row['sdk_read_metadata']['namespace']['phases'][0]['name']='changed'
        with self.assertRaises(Exception):p.namespace_observation(row,'post',0,self.m.p['SR2_namespace_stable_sha256'])

    def test_namespace_no_dependency_on_audit_reply_file_or_owner(self):
        r=p.namespace_observation(self.m.row(),'post',0,self.m.p['SR2_namespace_stable_sha256'])
        self.assertEqual(r['rows'],34);self.assertIn('NO_FRESHNESS_PERMIT',r['interpretation'])

    def test_noncanonical_bucket_or_runtime_enable_stays_uninterpretable(self):
        self.m.stage=3
        for key,value in [('versioning_status','SUSPENDED'),('public',True)]:
            raw=self.m.audit();raw['buckets'][0][key]=value
            self.assertFalse(self.observe(raw)['interpreted'])
        raw=self.m.audit();raw['enabled_rows']=1;self.assertFalse(self.observe(raw)['interpreted'])

    def test_secrets_in_unknown_raw_fields_not_returned(self):
        self.raw['unknown_secret']='NEVER_RETURN_SOURCE_TEXT'
        self.assertNotIn('NEVER_RETURN_SOURCE_TEXT',json.dumps(self.observe()))

    def test_capability_declaration_can_cover_nonowner_without_authorizing_DDL(self):
        r=p.policy_capability_observation(declared())
        self.assertEqual(r['status'],'DECLARED_POLICY_CAPABILITY_CANDIDATE')
        self.assertFalse(r['actual_DDL_tested']);self.assertFalse(r['mutation_permitted'])

    def test_partial_policy_coverage_not_enough_for_two_table_design(self):
        raw=declared();g=json.dumps({'postgres':['storage.objects']});raw['policy_grants']=g;raw['settings'][2]['setting']=g
        self.assertEqual(p.policy_capability_observation(raw)['status'],'DECLARED_POLICY_CAPABILITY_INCOMPLETE')

    def test_missing_loaded_library_or_internal_version_does_not_attest_capability(self):
        for key in ('libs','version_context','restart'):
            raw=declared()
            if key=='libs':raw['settings'][0]['setting']=''
            elif key=='version_context':raw['settings'][1]['context']='user'
            else:raw['settings'][2]['pending_restart']=True
            self.assertEqual(p.policy_capability_observation(raw)['status'],'UNVERIFIED_POLICY_CAPABILITY')

    def test_wildcard_duplicate_JSON_or_wrong_role_no_candidate(self):
        for grants in ('{"postgres":["storage.*"]}','{"postgres":[],"postgres":["storage.objects","storage.buckets"]}'):
            raw=declared();raw['policy_grants']=grants;raw['settings'][2]['setting']=grants
            self.assertNotEqual(p.policy_capability_observation(raw)['status'],'DECLARED_POLICY_CAPABILITY_CANDIDATE')
        raw=declared();raw['current_user']='service_role'
        self.assertEqual(p.policy_capability_observation(raw)['status'],'UNVERIFIED_POLICY_CAPABILITY')

    def test_unsafe_client_owner_graph_blocks_capability_candidate(self):
        raw=declared();raw['targets'][0]['client_owner_membership']=['authenticated']
        self.assertEqual(p.policy_capability_observation(raw)['status'],'UNVERIFIED_POLICY_CAPABILITY')

    def test_frozen_replay_preserves_twenty_old_files_and_never_creates_receipts(self):
        receipt=p.old.read(p.FROZEN_RECEIPT);run=Path(receipt['run_root'])
        before={x.relative_to(run).as_posix():p.old.digest(x) for x in run.rglob('*') if x.is_file()}
        r=p.replay_frozen();self.assertFalse(r['raw_reply_replayed']);self.assertFalse(r['old_run_reopened'])
        self.assertFalse(r['deployment_pass']);self.assertEqual(r['namespace_rows'],34)
        self.assertEqual(before,{x.relative_to(run).as_posix():p.old.digest(x) for x in run.rglob('*') if x.is_file()})

    def test_capsule_or_frozen_evidence_tamper_rejected_before_replay(self):
        actual=p.old.digest
        def tampered(path):return '0'*64 if str(path).endswith('assessment.json') else actual(path)
        with patch.object(p.old,'digest',side_effect=tampered),self.assertRaises(Exception):p.replay_frozen()

    def test_derived_writer_uses_new_artifact_and_refuses_overwrite(self):
        output=Path(self.tmp.name)/'derived.json'
        with patch.object(p,'DERIVED_REPORT',output):
            r=p.write_derived_report();before=output.read_bytes()
            self.assertFalse(r['deployment_pass']);self.assertFalse(p.old.read(output)['is_operational_receipt'])
            with self.assertRaises(Exception):p.write_derived_report()
            self.assertEqual(output.read_bytes(),before)


if __name__=='__main__':unittest.main()
