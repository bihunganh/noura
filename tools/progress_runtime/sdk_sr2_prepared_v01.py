"""Pinned SDK18/durable22 OFFLINE preparation, never a credential/live launcher."""
import argparse,json,pathlib,sys
import sr2_offline_contract as frozen
ROOT=pathlib.Path(__file__).resolve().parents[2]
MANIFEST=ROOT/'docs/m3/PROGRESS_M3_SR2_PREPARED_SDK_PACKAGE_20261207.json'
REQUIRED={
 'test/runtime/support/progress_sdk_sr2_runner_v01.dart',
 'test/runtime/support/progress_sr2_journal_v01.dart',
 'test/features/progress/progress_sdk_sr2_runner_v01_test.dart',
 'test/features/progress/progress_sr2_journal_v01_test.dart',
 'tools/progress_runtime/sdk_sr2_prepared_v01.py',
 'tools/progress_runtime/test_sdk_sr2_prepared_v01.py',
 'docs/m3/PROGRESS_M3_RPC_NORMALIZER_SDK_OFFLINE_CONTRACT_20261207.txt',
}
def need(ok):
    if not ok:raise frozen.OfflineStop('SR2_PREPARED_OFFLINE_STOPPED')
def check():
    p,plan=frozen.check();m=frozen.read(MANIFEST)
    need(m['kind']=='NOURA_SR2_PREPARED_SDK_OFFLINE_V1' and m['planned_run_id']==p['planned_run_id'])
    for field in ['live_execution_allowed','credential_prompt_available','Auth_DEV_Storage_device_allowed','Flutter_write_gate']:
        need(m[field] is False)
    need(m['requires_new_owner_start'] is True and m['real_admin_receipts_required_for_future_live'] is True)
    need(m['execution_surface']=='SYNTHETIC_LOOPBACK_ONLY' and m['request_budget']==p['budget'])
    need(m['frozen_scope_sha256']==p['frozen_scope_sha256'] and m['schedule_sha256']==p['schedule_sha256'] and m['namespace_sha256']==p['namespace_sha256'])
    need(set(m['source_sha256'])==REQUIRED)
    for rel,h in m['source_sha256'].items():
        path=(ROOT/rel).resolve();need(path.is_relative_to(ROOT.resolve()) and frozen.digest(path)==h)
    need(len(plan)==22 and len([x for x in plan if x['actor']!='admin'])==18)
    return {'kind':'PREPARED_REAL_SDK_CODE_OFFLINE_ONLY','status':'SOURCE_CHECK_PASS','SDK_requests':18,'total_slots':22,'network_scope':'HTTP_LOOPBACK_ONLY','live_permitted':False,'credential_prompt':False}
def main(argv=None):
    class Quiet(argparse.ArgumentParser):
        def error(self,_):self.exit(2,'SR2_PREPARED_NO_LIVE_OR_CREDENTIAL_ENTRY\n')
    parser=Quiet();parser.add_argument('--check',action='store_true');parser.add_argument('--describe',action='store_true');parser.parse_args(argv)
    try:print(json.dumps(check()));return 0
    except Exception:print('SR2_PREPARED_CHECK_STOPPED_REDACTED',file=sys.stderr);return 2
if __name__=='__main__':raise SystemExit(main())
