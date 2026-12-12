"""Offline profile/guard regressions plus immutable, sealed historical facts."""
from copy import deepcopy
from datetime import timedelta
import io
from contextlib import redirect_stdout, redirect_stderr
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import d1_policy_guard_offline_v04 as g


def synthetic():
    from test_d1_owner_discovery_launcher_v01 import metadata
    raw=metadata();raw['server_version']='17.11';raw['supautils_version']=None
    raw['settings']=[x for x in raw['settings'] if x['name']!='supautils.version']
    for item in raw['settings']:
        if item['name']=='supautils.policy_grants':item['context']='sighup'
        if item['name']=='shared_preload_libraries':item['setting']='pg_stat_statements'
        if item['name']=='session_preload_libraries':item['setting']='supautils'
    if not any(x['name']=='session_preload_libraries' for x in raw['settings']):
        raw['settings'].append({'name':'session_preload_libraries','setting':'supautils','context':'superuser','source':'configuration file','pending_restart':False})
    for target in raw['targets']:target['owner']='supabase_storage_admin'
    return raw


class GuardTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.package=g.discovery.check_package();g.old.frozen_reader()
        from test_d1_deployment_v02 import Model
        cls.Model=Model

    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory();self.raw=synthetic()
        self.model=self.Model(self.package,Path(self.tmp.name));self.audit=self.model.audit()
        self.audit['d1']['policy_owner_ok']=False

    def tearDown(self):self.tmp.cleanup()

    def classify(self,raw=None):return g.classify_raw(self.raw if raw is None else raw)

    def test_observed_shape_candidate_without_claiming_known_version_or_execution(self):
        before=deepcopy(self.raw);r=self.classify()
        self.assertEqual(r['status'],'SUPPORTED_POLICY_DECLARATION_CANDIDATE')
        self.assertFalse(r['version_known']);self.assertFalse(r['actual_DDL_tested']);self.assertFalse(r['provider_deployed_commit_known'])
        self.assertFalse(r['mutation_permitted']);self.assertFalse(r['deployment_pass']);self.assertEqual(self.raw,before)

    def test_old_classifier_and_owner_guard_remain_rejecting_same_fixture(self):
        self.assertEqual(g.discovery.observer.policy_capability_observation(self.raw)['status'],'UNVERIFIED_POLICY_CAPABILITY')
        with self.assertRaises(Exception):g.old.audit_summary(self.audit,self.model.blue)

    def test_registered_internal_version_optional_but_if_present_must_match(self):
        raw=deepcopy(self.raw);raw['supautils_version']='SYNTHETIC_VERSION'
        raw['settings'].append({'name':'supautils.version','setting':'SYNTHETIC_VERSION','context':'internal','source':'default','pending_restart':False})
        self.assertTrue(self.classify(raw)['declaration_candidate'])
        raw['settings'][-1]['context']='user';self.assertFalse(self.classify(raw)['declaration_candidate'])

    def test_missing_registered_version_cannot_carry_spoofed_value(self):
        self.raw['supautils_version']='SPOOFED';self.assertFalse(self.classify()['declaration_candidate'])

    def test_no_pg18_or_unknown_server_version_inference_from_missing_version(self):
        for version in ('18.0','17.11-custom','unknown',17):
            raw=deepcopy(self.raw);raw['server_version']=version
            self.assertFalse(self.classify(raw)['declaration_candidate'])

    def test_user_guc_or_wrong_provenance_not_supported(self):
        for key,value in [('context','user'),('source','session'),('source','client')]:
            raw=deepcopy(self.raw);item=next(x for x in raw['settings'] if x['name']=='supautils.policy_grants');item[key]=value
            self.assertFalse(self.classify(raw)['declaration_candidate'])

    def test_pending_restart_and_nontyped_restart_rejected(self):
        for value in (True,0,'false'):
            raw=deepcopy(self.raw);raw['settings'][0]['pending_restart']=value
            self.assertFalse(self.classify(raw)['declaration_candidate'])

    def test_local_preload_only_or_library_lookalike_cannot_attest(self):
        for text in ('supautils_evil',''):
            raw=deepcopy(self.raw)
            for item in raw['settings']:
                if item['name'] in ('session_preload_libraries','shared_preload_libraries'):item['setting']=text
            raw['settings'].append({'name':'local_preload_libraries','setting':'supautils','context':'user','source':'session','pending_restart':False})
            self.assertFalse(self.classify(raw)['declaration_candidate'])

    def test_shared_preload_config_path_is_supported_as_declaration_only(self):
        raw=deepcopy(self.raw)
        for item in raw['settings']:
            if item['name']=='session_preload_libraries':item['setting']=''
            if item['name']=='shared_preload_libraries':item['setting']='supautils'
        r=self.classify(raw);self.assertTrue(r['declaration_candidate']);self.assertFalse(r['deployment_pass'])

    def test_policy_json_duplicate_key_or_wildcard_rejected(self):
        for value in ('{"postgres":[],"postgres":["storage.buckets","storage.objects"]}','{"postgres":["storage.*"]}'):
            raw=deepcopy(self.raw);raw['policy_grants']=value
            next(x for x in raw['settings'] if x['name']=='supautils.policy_grants')['setting']=value
            self.assertFalse(self.classify(raw)['declaration_candidate'])

    def test_single_table_coverage_is_incomplete_not_candidate(self):
        value='{"postgres":["storage.objects"]}';self.raw['policy_grants']=value
        next(x for x in self.raw['settings'] if x['name']=='supautils.policy_grants')['setting']=value
        self.assertEqual(self.classify()['status'],'INCOMPLETE_POLICY_DECLARATION')

    def test_duplicate_setting_or_target_rejected(self):
        raw=deepcopy(self.raw);raw['settings'].append(deepcopy(raw['settings'][0]));self.assertFalse(self.classify(raw)['declaration_candidate'])
        raw=deepcopy(self.raw);raw['targets'][1]=deepcopy(raw['targets'][0]);self.assertFalse(self.classify(raw)['declaration_candidate'])

    def test_wrong_principal_owner_superuser_or_unsafe_clients_rejected(self):
        for key in ('principal','owner','super','clients'):
            raw=deepcopy(self.raw)
            if key=='principal':raw['session_user']='service_role'
            elif key=='owner':raw['targets'][0]['owner']='changed_owner'
            elif key=='super':raw['role']['super']=True
            else:raw['targets'][0]['client_owner_membership']=['authenticated']
            self.assertFalse(self.classify(raw)['declaration_candidate'])

    def test_false_native_owner_is_retained_and_never_rewritten(self):
        r=self.classify();self.assertTrue(all(x['owner_usage'] is False for x in r['native_owner_flags']))
        guarded=g.guard_component(self.audit,r,self.model.blue)
        self.assertTrue(guarded['policy_declaration_supported']);self.assertFalse(guarded['native_policy_owner_ok'])
        self.assertFalse(guarded['native_flag_overridden']);self.assertFalse(guarded['mutation_permitted'])

    def test_guard_does_not_skip_storage_rls_or_client_role_safety(self):
        for key in ('storage_rls','client_role_graph_safe'):
            audit=deepcopy(self.audit);audit['d1'][key]=False
            r=g.guard_component(audit,self.classify(),self.model.blue)
            self.assertIn(key.upper(),r['blockers']);self.assertFalse(r['deployment_pass'])

    def test_noncanonical_or_partial_audit_cannot_be_admission(self):
        audit=deepcopy(self.audit);audit['d1']['deny']=[{'name':'wrong'}]
        self.assertIn('AUDIT_UNINTERPRETABLE',g.guard_component(audit,self.classify(),self.model.blue)['blockers'])
        self.model.stage=3
        self.assertIn('NONEMPTY_OR_PARTIAL_D1_PREFIX',g.guard_component(self.model.audit(),self.classify(),self.model.blue)['blockers'])

    def test_stale_evidence_blocks_even_recognized_profile(self):
        r=self.classify();r['observed_at']=(g.s.now()-timedelta(minutes=6)).isoformat()
        self.assertIn('CAPABILITY_STALE_OR_UNAVAILABLE',g.guard_component(self.audit,r,self.model.blue)['blockers'])

    def test_historical_evidence_never_becomes_fresh_admission_even_at_same_time(self):
        facts=g.normalize_raw(self.raw);facts['evidence_kind']='FROZEN_SANITIZED_OBSERVATION';r=g.classify_facts(facts)
        guarded=g.guard_component(self.audit,r,self.model.blue,at=facts['observed_at'])
        self.assertIn('HISTORICAL_EVIDENCE_NEEDS_FRESH_OBSERVATION',guarded['blockers']);self.assertFalse(guarded['deployment_pass'])

    def test_all_guard_paths_still_require_owner_start_namespace_config_and_audit(self):
        r=g.guard_component(self.audit,self.classify(),self.model.blue)
        self.assertIn('EXPLICIT_OWNER_START_REQUIRED',r['blockers']);self.assertIn('FRESH_NAMESPACE_CONFIG_AND_SOURCE_AUDIT_REQUIRED',r['blockers'])
        self.assertFalse(r['mutation_permitted'])

    def test_bare_true_flag_or_execution_claim_cannot_impersonate_profile(self):
        for value in ({'declaration_candidate':True},{**self.classify(),'actual_DDL_tested':True}):
            r=g.guard_component(self.audit,value,self.model.blue)
            self.assertFalse(r['policy_declaration_supported']);self.assertIn('POLICY_DECLARATION_UNVERIFIED',r['blockers'])

    def test_native_ownership_observation_drift_is_visible_not_overridden(self):
        raw=deepcopy(self.raw)
        for target in raw['targets']:target['owner_usage']=True;target['owner_member']=True
        r=g.guard_component(self.audit,self.classify(raw),self.model.blue)
        self.assertIn('OWNERSHIP_OBSERVATION_MISMATCH',r['blockers']);self.assertFalse(r['native_flag_overridden'])

    def test_output_omits_policy_json_and_unknown_raw_values(self):
        self.raw['unused_secret']='NEVER_EXPOSE_RAW'
        r=self.classify();self.assertNotIn('NEVER_EXPOSE_RAW',str(r))
        self.assertNotIn('policy_grants',str(r))

    def test_frozen_facts_are_bound_to_receipt_and_do_not_reconstruct_raw(self):
        facts=g.frozen_facts();r=g.classify_facts(facts)
        self.assertEqual(facts['evidence_kind'],'FROZEN_SANITIZED_OBSERVATION')
        self.assertTrue(r['declaration_candidate']);self.assertFalse(r['version_known'])
        self.assertNotIn('policy_grants',facts);self.assertFalse(r['deployment_pass'])

    def test_tampered_frozen_reply_hash_rejected_before_reclassification(self):
        original=g.digest
        with patch.object(g,'digest',side_effect=lambda path:'0'*64 if str(path).endswith('OWNER_CAPABILITY.reply.json') else original(path)),self.assertRaises(Exception):g.frozen_facts()

    def test_assessment_writer_is_new_exclusive_and_leaves_original_status_intact(self):
        receipt=g.read(g.RECEIPT);run=Path(receipt['run_root']);before={x.relative_to(run).as_posix():g.digest(x) for x in run.rglob('*') if x.is_file()}
        with patch.object(g,'RESULT',Path(self.tmp.name)/'derived.json'):
            r=g.assess_frozen();self.assertFalse(r['original_result_changed']);self.assertFalse(r['raw_metadata_reconstructed'])
            self.assertEqual(r['original_classifier_status'],'UNVERIFIED_POLICY_CAPABILITY')
            with self.assertRaises(Exception):g.assess_frozen()
        self.assertEqual(before,{x.relative_to(run).as_posix():g.digest(x) for x in run.rglob('*') if x.is_file()})

    def test_default_check_has_no_live_dispatch_start_or_output_write(self):
        with redirect_stdout(io.StringIO()),redirect_stderr(io.StringIO()):self.assertEqual(g.main(['--check']),0)
        self.assertFalse(g.read(g.RECEIPT)['deployment_pass'])


if __name__=='__main__':unittest.main()
