"""Synthetic discovery lifecycle plus real local DPAPI; zero hosted requests."""
from copy import deepcopy
from datetime import timedelta
from contextlib import redirect_stdout, redirect_stderr
import io
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import d1_owner_discovery_launcher_v01 as d


def metadata():
    from test_d1_postflight_offline_v03 import declared
    raw=declared();raw.update(observed_at=d.now().isoformat(),database='postgres',server_version='17.6')
    raw['role']['inherit']=True
    for row in raw['settings']:row['source']='configuration file'
    for row in raw['targets']:row['force_rls']=False
    return raw


class DiscoveryTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.package=d.check_package();d.old.frozen_reader()

    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory();self.root=Path(self.tmp.name)/'run';self.root.mkdir()
        self.p=deepcopy(self.package);self.p['planned_run_id']='10000000-0000-4000-8000-000000000003'
        self.b=d.Broker(self.root,self.p,b'SYNTHETIC_LOCAL_SEAL_32_BYTES____')
        d.write(self.root/'claim.json',{'kind':'SYNTHETIC_CLAIM','run_id':self.p['planned_run_id']})
        self.auth=Path(self.tmp.name)/'synthetic-start.json'

    def tearDown(self):self.tmp.cleanup()

    def step(self,slot,raw=None):
        req=self.b.request(slot)
        value=[{'d1_owner_capability':metadata()}] if slot=='OWNER_CAPABILITY' else d.s.PROJECT
        result=self.b.accept(slot,value if raw is None else raw);return req,result

    def full(self):
        for slot in d.SLOTS:self.step(slot)
        return self.b.finalize()

    def authorization(self):
        start=d.now();a={'kind':'NOURA_OWNER_DISCOVERY_FRESH_START_V1','run_id':self.p['planned_run_id'],
          'package_sha256':d.digest(d.PACKAGE),'owner_start_approved':True,'owner_statement':'SYNTHETIC TEST ONLY',
          'scope':'READONLY_POLICY_CAPABILITY_DISCOVERY_ONLY','issued_at':start.isoformat(),'expires_at':(start+timedelta(minutes=20)).isoformat()}
        d.write(self.auth,a);return a

    def test_complete_three_calls_only_declaration_not_deployment_permission(self):
        r=self.full();self.assertEqual(r['requests'],3)
        self.assertEqual(r['status'],'DISCOVERY_COMPLETE_DECLARATIONS_ONLY')
        self.assertEqual(r['capability']['status'],'DECLARED_POLICY_CAPABILITY_CANDIDATE')
        self.assertFalse(r['mutation_permitted']);self.assertFalse(r['deployment_pass'])
        self.assertEqual(r['Auth']+r['SQL_apply']+r['Storage_HTTP'],0)

    def test_exact_connector_arguments_query_bytes_and_fixed_project(self):
        req,_=self.step('OWNER_PROJECT_PRE');self.assertEqual(req['arguments'],{'id':d.s.PROJECT['id']})
        req,_=self.step('OWNER_CAPABILITY');self.assertEqual(req['tool'],'execute_sql')
        self.assertEqual(req['arguments']['query'].encode('utf8'),d.QUERY.read_bytes())
        self.assertEqual(req['arguments']['project_id'],d.s.PROJECT['id'])

    def test_missing_provider_settings_is_complete_observation_unverified(self):
        self.step('OWNER_PROJECT_PRE');raw=metadata();raw['settings']=[];raw['policy_grants']=None;raw['supautils_version']=None
        self.step('OWNER_CAPABILITY',[{'d1_owner_capability':raw}]);self.step('OWNER_PROJECT_POST')
        r=self.b.finalize();self.assertEqual(r['capability']['status'],'UNVERIFIED_POLICY_CAPABILITY');self.assertFalse(r['deployment_pass'])

    def test_native_owner_false_is_preserved_not_a_parser_failure(self):
        _,r=self.step('OWNER_PROJECT_PRE');_,r=self.step('OWNER_CAPABILITY')
        self.assertTrue(all(x['owner_usage'] is False for x in r['targets']))
        self.assertFalse((self.root/'unknown.json').exists())

    def test_missing_storage_target_is_recorded_without_claiming_capability(self):
        self.step('OWNER_PROJECT_PRE');raw=metadata();raw['targets']=[]
        _,r=self.step('OWNER_CAPABILITY',[{'d1_owner_capability':raw}])
        self.assertEqual(r['capability']['status'],'UNVERIFIED_POLICY_CAPABILITY')

    def test_order_and_early_postflight_fence_block_new_normal_calls(self):
        with self.assertRaises(Exception):self.b.request('OWNER_CAPABILITY')
        with self.assertRaises(Exception):self.b.request('OWNER_PROJECT_POST')
        self.step('OWNER_PROJECT_PRE');self.step('OWNER_PROJECT_POST')
        with self.assertRaises(Exception):self.b.request('OWNER_CAPABILITY')
        self.assertEqual(self.b.finalize()['status'],'DISCOVERY_STOPPED_OR_UNRESOLVED')

    def test_wrong_project_stops_capability_but_allows_one_postflight(self):
        self.b.request('OWNER_PROJECT_PRE')
        with self.assertRaises(Exception):self.b.accept('OWNER_PROJECT_PRE',{**d.s.PROJECT,'id':'OTHER'})
        with self.assertRaises(Exception):self.b.request('OWNER_CAPABILITY')
        self.step('OWNER_PROJECT_POST');r=self.b.finalize();self.assertEqual(r['requests'],2)
        self.assertEqual(r['status'],'DISCOVERY_STOPPED_OR_UNRESOLVED')

    def test_provider_error_is_hashed_not_saved_and_never_retried(self):
        self.step('OWNER_PROJECT_PRE');self.b.request('OWNER_CAPABILITY');raw={'isError':True,'message':'NEVER_LOG_THIS_PROVIDER_ERROR'}
        with self.assertRaises(Exception):self.b.accept('OWNER_CAPABILITY',raw)
        rejected=d.read(self.root/'OWNER_CAPABILITY.rejected.json')['body'];self.assertEqual(rejected['raw_reply_sha256'],d.fp(raw))
        self.assertNotIn('NEVER_LOG_THIS_PROVIDER_ERROR',''.join(x.read_text(encoding='utf8') for x in self.root.glob('*.json')))
        with self.assertRaises(Exception):self.b.request('OWNER_CAPABILITY')
        self.step('OWNER_PROJECT_POST');self.assertFalse(self.b.finalize()['deployment_pass'])

    def test_transport_unknown_preserved_no_retry_or_false_success(self):
        self.step('OWNER_PROJECT_PRE');self.b.request('OWNER_CAPABILITY');self.b.reject('OWNER_CAPABILITY')
        self.step('OWNER_PROJECT_POST');r=self.b.finalize()
        self.assertEqual(r['status'],'DISCOVERY_STOPPED_OR_UNRESOLVED');self.assertIn('OWNER_CAPABILITY',r['rejected_slots'])

    def test_reservation_tamper_cannot_recode_query_even_with_updated_digest(self):
        self.step('OWNER_PROJECT_PRE');req=self.b.request('OWNER_CAPABILITY');req['arguments']['query']='SELECT MUTATING_FUNCTION()'
        (self.root/'OWNER_CAPABILITY.reserved.json').write_bytes(d.canonical(req))
        (self.root/'OWNER_CAPABILITY.dispatched.json').write_bytes(d.canonical({'slot':'OWNER_CAPABILITY','request_sha256':d.fp(req)}))
        with self.assertRaises(Exception):self.b.accept('OWNER_CAPABILITY',[{'d1_owner_capability':metadata()}])

    def test_reply_seal_and_claim_tamper_rejected(self):
        self.step('OWNER_PROJECT_PRE');path=self.root/'OWNER_PROJECT_PRE.reply.json';r=d.read(path);r['body']['summary']['project']['name']='changed';path.write_bytes(d.canonical(r))
        with self.assertRaises(Exception):self.b.reply('OWNER_PROJECT_PRE')

    def test_duplicate_callback_is_conservatively_rejected_without_new_request(self):
        self.step('OWNER_PROJECT_PRE')
        with self.assertRaises(Exception):self.b.accept('OWNER_PROJECT_PRE',d.s.PROJECT)
        with self.assertRaises(Exception):self.b.request('OWNER_PROJECT_PRE')
        self.assertEqual(len(list(self.root.glob('*.dispatched.json'))),1)

    def test_finalization_requires_attempted_terminal_postflight(self):
        self.step('OWNER_PROJECT_PRE');self.step('OWNER_CAPABILITY')
        with self.assertRaises(Exception):self.b.finalize()
        self.assertFalse((self.root/'assessment.json').exists())

    def test_settled_run_is_immutable_to_all_further_callbacks_and_requests(self):
        self.full();before={x.name:d.digest(x) for x in self.root.iterdir()}
        with self.assertRaises(Exception):self.b.reject('OWNER_CAPABILITY')
        with self.assertRaises(Exception):self.b.accept('OWNER_CAPABILITY',[{'d1_owner_capability':metadata()}])
        with self.assertRaises(Exception):self.b.request('OWNER_PROJECT_POST')
        with self.assertRaises(Exception):self.b.finalize()
        self.assertEqual(before,{x.name:d.digest(x) for x in self.root.iterdir()})

    def test_stale_or_future_server_metadata_rejected_without_clock_adjustment(self):
        for delta in (timedelta(minutes=-6),timedelta(minutes=2)):
            raw=metadata();raw['observed_at']=(d.now()+delta).isoformat()
            with self.assertRaises(Exception):d.capability_summary(raw)

    def test_unknown_settings_and_nontyped_role_flags_rejected(self):
        raw=metadata();raw['settings'][0]['name']='jwt_secret'
        with self.assertRaises(Exception):d.capability_summary(raw)
        raw=metadata();raw['role']['bypass']=1
        with self.assertRaises(Exception):d.capability_summary(raw)

    def test_settings_values_are_hashed_not_returned(self):
        raw=metadata();raw['settings'][0]['setting']='NEVER_RETURN_SETTING_BODY'
        r=d.capability_summary(raw);self.assertNotIn('NEVER_RETURN_SETTING_BODY',str(r))

    def test_oversize_reply_consumes_slot_and_keeps_only_hash(self):
        self.step('OWNER_PROJECT_PRE');self.b.request('OWNER_CAPABILITY')
        with self.assertRaises(Exception):self.b.accept('OWNER_CAPABILITY',{'value':'z'*70000})
        self.assertLess((self.root/'OWNER_CAPABILITY.rejected.json').stat().st_size,2048)

    def test_cli_denies_without_live_authorization_and_creates_no_live_claim(self):
        self.assertFalse(d.root_for(self.package).exists());self.assertFalse(d.permit_path(self.package).exists())
        for args in (['--begin'],['--request','OWNER_PROJECT_PRE'],['--finalize']):self.assertEqual(d.main(args),2)
        self.assertFalse(d.root_for(self.package).exists());self.assertFalse(d.permit_path(self.package).exists())

    def test_permit_rejects_wrong_scope_false_flag_and_overlong_lifetime(self):
        a=self.authorization()
        with patch.object(d,'permit_path',return_value=self.auth):
            for key,value in [('scope','DDL'),('owner_start_approved',False),('package_sha256','0'*64),('expires_at',(d.stamp(a['issued_at'])+timedelta(minutes=31)).isoformat())]:
                wrong={**a,key:value};self.auth.write_bytes(d.canonical(wrong))
                with self.assertRaises(Exception):d.permit(self.p)

    def test_real_DPAPI_claim_binding_exclusive_start_and_no_authorization_renewal(self):
        self.authorization();newroot=Path(self.tmp.name)/'actual-dpapi-synthetic'
        with patch.object(d,'permit_path',return_value=self.auth),patch.object(d,'root_for',return_value=newroot):
            b=d.Broker.create(self.p);reopened=d.Broker.open(self.p);self.assertEqual(b.key,reopened.key)
            with self.assertRaises(Exception):d.Broker.create(self.p)
            a=d.read(self.auth);a['owner_statement']='SYNTHETIC RENEWAL';self.auth.write_bytes(d.canonical(a))
            with self.assertRaises(Exception):d.Broker.open(self.p)

    def test_expired_authorization_blocks_new_pre_cap_but_allows_postflight(self):
        a=self.authorization();newroot=Path(self.tmp.name)/'expired-synthetic'
        with patch.object(d,'permit_path',return_value=self.auth),patch.object(d,'root_for',return_value=newroot):
            b=d.Broker.create(self.p);b.request('OWNER_PROJECT_PRE');b.accept('OWNER_PROJECT_PRE',d.s.PROJECT)
            with patch.object(d,'now',return_value=d.stamp(a['expires_at'])+timedelta(seconds=1)):
                with self.assertRaises(Exception):d.Broker.open(self.p)
                b=d.Broker.open(self.p,postflight=True);b.request('OWNER_PROJECT_POST');b.accept('OWNER_PROJECT_POST',d.s.PROJECT)
                self.assertEqual(b.finalize()['status'],'DISCOVERY_STOPPED_OR_UNRESOLVED')

    def test_actual_CLI_modes_private_stdin_and_DPAPI_complete_synthetic_lifecycle(self):
        self.authorization();newroot=Path(self.tmp.name)/'cli-only-synthetic'
        with patch.object(d,'check_package',return_value=self.p),patch.object(d,'root_for',return_value=newroot),patch.object(d,'permit_path',return_value=self.auth):
            with redirect_stdout(io.StringIO()),redirect_stderr(io.StringIO()):
                self.assertEqual(d.main(['--begin']),0)
                for slot in d.SLOTS:
                    self.assertEqual(d.main(['--request',slot]),0)
                    raw=[{'d1_owner_capability':metadata()}] if slot=='OWNER_CAPABILITY' else d.s.PROJECT
                    with patch.object(d.sys,'stdin',io.TextIOWrapper(io.BytesIO(d.canonical(raw)),encoding='utf8')):
                        self.assertEqual(d.main(['--accept',slot]),0)
                self.assertEqual(d.main(['--finalize']),0)
            r=d.read(newroot/'assessment.json')
            self.assertEqual(r['requests'],3);self.assertFalse(r['deployment_pass'])
            self.assertTrue((newroot/'assessment.sealed.json').exists())

    def test_CLI_duplicate_JSON_key_rejects_private_input_without_echo(self):
        self.authorization();newroot=Path(self.tmp.name)/'cli-reject-synthetic'
        with patch.object(d,'check_package',return_value=self.p),patch.object(d,'root_for',return_value=newroot),patch.object(d,'permit_path',return_value=self.auth):
            out=io.StringIO();err=io.StringIO()
            with redirect_stdout(out),redirect_stderr(err):
                self.assertEqual(d.main(['--begin']),0);self.assertEqual(d.main(['--request','OWNER_PROJECT_PRE']),0)
                with patch.object(d.sys,'stdin',io.TextIOWrapper(io.BytesIO(b'{"secret":"NEVER_ECHO","secret":"duplicate"}'),encoding='utf8')):
                    self.assertEqual(d.main(['--accept','OWNER_PROJECT_PRE']),2)
            self.assertNotIn('NEVER_ECHO',out.getvalue()+err.getvalue())
            self.assertTrue((newroot/'OWNER_PROJECT_PRE.rejected.json').exists())

    def test_CLI_oversize_input_hash_is_explicitly_truncated_not_full_reply(self):
        self.authorization();newroot=Path(self.tmp.name)/'cli-oversize-synthetic'
        with patch.object(d,'check_package',return_value=self.p),patch.object(d,'root_for',return_value=newroot),patch.object(d,'permit_path',return_value=self.auth):
            with redirect_stdout(io.StringIO()),redirect_stderr(io.StringIO()):
                self.assertEqual(d.main(['--begin']),0);self.assertEqual(d.main(['--request','OWNER_PROJECT_PRE']),0)
                with patch.object(d.sys,'stdin',io.TextIOWrapper(io.BytesIO(b'x'*70000),encoding='utf8')):
                    self.assertEqual(d.main(['--accept','OWNER_PROJECT_PRE']),2)
            r=d.read(newroot/'OWNER_PROJECT_PRE.rejected.json')['body']
            self.assertIsNone(r['raw_reply_sha256']);self.assertEqual(r['input_hash_basis'],'FIRST_65537_BYTES')
            self.assertEqual(r['input_sha256'],d.s.sha(b'x'*65537))


if __name__=='__main__':unittest.main()
