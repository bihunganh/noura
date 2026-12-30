"""Offline operator contract tests; never Auth/DEV/device. All metadata synthetic."""
from copy import deepcopy
from datetime import timedelta
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import r0_runner as c
import sdk_read_runner as s
import progress_native_apk as apk

def synthetic_metadata(stage):
    m=c.read(c.REPO/'docs/m3/PROGRESS_M3_W1_RECOVERY_MANIFEST_20261207.json')
    now=c.utcnow().isoformat()
    return {'evidence_kind':'MCP_READONLY_M3_SDK_READ_METADATA','stage':stage,
      'project':{'id':c.PROJECT,'name':'noura-dev','region':'ap-southeast-1','status':'ACTIVE_HEALTHY'},
      'database':{'phase':'post','observed_at':now,'base':{'observed_at':now,'current_user':'postgres','server_version':'17.11',
        'schema':{**m['baseline']['expected_schema'],'observed_at':now,'postgres_version':'17.11'},
        'migrations':m['baseline']['expected_migrations'],'storage_bucket_count':0,
        'accounts':[{'role':role,'owner_id':uid,'user_exists':True,'email_confirmed':True,'user_flags_eligible':True,
          'profile_guard_eligible':True,'progress_counts':m['postflight']['owner_counts'][role]} for role,uid in c.OWNERS.items()]},
        'namespace':{**m['postflight']['expected_namespace'],'previews':[{**row,'expired':True} for row in m['postflight']['expected_namespace']['previews']]}}}

class ReaderTests(unittest.TestCase):
    def test_closed_before_input_or_claim(self):
        with patch.object(s.getpass,'getpass',side_effect=AssertionError('must not prompt')):
            with self.assertRaises(c.ScopeError):s.permit({'live_permitted':False,'auth_start_approved':False})

    def test_metadata_accepts_exact34_synthetic_model_only_as_contract_unit(self):
        s.metadata(synthetic_metadata('pre'),'pre')

    def test_metadata_drift_and_synthetic_label_rejected(self):
        for mutate in [lambda v:v.update(evidence_kind='SYNTHETIC'),
          lambda v:v['database']['base']['accounts'][0]['progress_counts'].update(previews=11),
          lambda v:v['database']['namespace']['metrics'][0]['row'].update(version=4),
          lambda v:v['database']['base'].update(storage_bucket_count=1)]:
            v=synthetic_metadata('post');mutate(v)
            with self.assertRaises(Exception):s.metadata(v,'post')

    def test_metadata_stale_is_not_fresh_preflight(self):
        v=synthetic_metadata('pre')
        with self.assertRaises(Exception):s.metadata(v,'pre',now=c.utcnow()+timedelta(minutes=6))

    def test_postflight_multiset_keeps_two_expired_same_key_previews(self):
        v=synthetic_metadata('post');rows=v['database']['namespace']['previews']
        key='97a04647-5e61-4201-ad18-0761264f63bb'
        self.assertEqual(sum(row['key']==key for row in rows),2)
        rows.pop(next(i for i,row in enumerate(rows) if row['key']==key))
        with self.assertRaises(Exception):s.metadata(v,'post')

    def result(self):
        scope=c.read(s.SCOPE);now=c.utcnow()
        return scope,{'status':'AWAITING_ADMIN_POSTFLIGHT','evidence_kind':'LIVE_SDK_READ_HTTP',
          'cases':{k:'PASS' for k in s.CASES},'stage':'COMPLETE','reason':'NONE','flutter_write_gate':False,
          'pending_writes':0,'storage_operations':0,'old_expired_attempt_retired':False,
          'cleanup':{k:'LOCAL_REQUEST_ACCEPTED_NOT_REVOKE_PROOF' for k in c.OWNERS},
          'request_trace':[{'request_id':q['id'],'actor':q['actor'],'channel':q['channel'],'http_status':q['expected_http'],'binding':'VERIFIED'} for q in scope['schedule']],
          'started_at':(now-timedelta(seconds=2)).isoformat(),'finished_at':(now-timedelta(seconds=1)).isoformat()}

    def test_result_requires_exact18_trace_and_all_bindings(self):
        scope,result=self.result();s.verify_result(result,scope)
        for mutate in [lambda v:v.update(evidence_kind='SYNTHETIC_SDK_READ_LOOPBACK'),
          lambda v:v['request_trace'].pop(),lambda v:v['request_trace'][4].update(binding='NONE'),
          lambda v:v.update(pending_writes=1),lambda v:v.update(old_expired_attempt_retired=True),
          lambda v:v['cleanup'].update(A='NOT_CONFIRMED')]:
            bad=deepcopy(result);mutate(bad)
            with self.assertRaises(c.ScopeError):s.verify_result(bad,scope)

    def test_finalizer_binds_claim_files_and_writes_once_only_under_mocked_temp_root(self):
        # No live root/start exists. Patches are confined to unit-test package/root/permit.
        scope,result=self.result()
        with tempfile.TemporaryDirectory() as t:
            root=Path(t).resolve();wrapper=root/'wrapper.json';c.write_new(wrapper,{})
            w={'run_id':scope['run_id']};result.update(run_id=w['run_id'],wrapper_sha256=c.sha(wrapper))
            pre=synthetic_metadata('pre');pre['database']['observed_at']=result['started_at'];pre['database']['base']['observed_at']=result['started_at']
            c.write_new(root/'pre.json',pre);c.write_new(root/'post.json',synthetic_metadata('post'))
            c.write_new(root/'result.json',result)
            c.write_new(root/'claim.json',{'run_id':w['run_id'],'wrapper_sha256':c.sha(wrapper),'scope_sha256':c.sha(s.SCOPE),'preflight_sha256':c.sha(root/'pre.json')})
            c.write_new(root/'started.json',{'run_id':w['run_id'],'pid':123})
            c.write_new(root/'launcher-status.json',{'run_id':w['run_id'],'child_exit':0})
            with patch.object(s,'package',return_value=(w,scope)),patch.object(s,'permit'),patch.object(s,'root',return_value=root):
                s.finalize(wrapper,root/'result.json',root/'pre.json',root/'post.json',root/'finalized.json')
                self.assertEqual(c.read(root/'finalized.json')['status'],'PASS_SDK_READ_8_CASES_EXACT34')
                with self.assertRaises(Exception):s.finalize(wrapper,root/'result.json',root/'pre.json',root/'post.json',root/'finalized.json')

    def test_apk_parser_rejects_internet_normal_package_backup_wrong_version(self):
        badging="package: name='com.example.noura.progressm3diag' versionCode='5001'\nlaunchable-activity: name='com.example.noura.ProgressDiagActivity'"
        xml='android:allowBackup (type 0x12)0x0\nandroid:debuggable (type 0x12)0xffffffff\ndataExtractionRules'
        self.assertTrue(apk.parse(badging,xml,'Verifies')['signature_verified'])
        for b,x in [(badging,xml+'android.permission.INTERNET'),(badging.replace('5001','4003'),xml),
          (badging.replace('.progressm3diag',''),xml),(badging,xml.replace('0x0\n','0xffffffff\n'))]:
            with self.assertRaises(c.ScopeError):apk.parse(b,x,'Verifies')

if __name__=='__main__':unittest.main()
