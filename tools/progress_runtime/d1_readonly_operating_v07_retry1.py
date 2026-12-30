"""D1v07 RETRY1 prepared-source proof and honest readonly observation adapter.

Eligibility for a separately approved guarded attempt is not executor proof.
No source/claim/owner authority from D1v06 is reused or modified.
"""
from copy import deepcopy
from pathlib import Path

import d1_readonly_preflight_offline_v01 as observer
import d1_readonly_recorder_offline_v01 as recording
import d1_migration_permission_offline_v01 as migration

ROOT=observer.ROOT
PACKAGE=ROOT/'docs/m3/PROGRESS_M3_D1_V07_RETRY1_PREPARED_PACKAGE_20261209.json'
MANIFEST=ROOT/'docs/m3/PROGRESS_M3_D1_V07_RETRY1_OPERATIONS_MANIFEST_20261209.json'
INPUTS={'tools/progress_runtime/'+name for name in (
    'd1_deployment_v07_retry1.py','d1_private_input_v04_retry1.py','d1_https_v07_retry1.py',
    'd1_launcher_v07_retry1.py','d1_console_host_v07_retry1.ps1','d1_controller_v07_retry1.py',
    'd1_readonly_operating_v07_retry1.py','test_d1_v07_retry1_operating.py',
    'test_d1_v07_retry1_launcher.py','test_d1_v07_retry1_controller.py')}
INPUTS|={'docs/m3/PROGRESS_M3_D1_V07_RETRY1_'+name+'_20261209.'+extension for name,extension in (
    ('CONTRACT','txt'),('OPERATIONS_MANIFEST','json'),('OWNER_GRANT_TEMPLATE','json'),('RUNBOOK','txt'))}


def initial_check(d):
    p=d.read(PACKAGE)
    d.need(p['kind']=='NOURA_D1V07R1_PREPARED_PACKAGE' and p['mode']=='PREPARED_DISABLED_INFRASTRUCTURE')
    for field in ('owner_start_approved','input_collection_approved','execution_started','Flutter_write_gate',
        'Auth_allowed','fixture_allowed','privilege_change_allowed','runtime_enabled','new_timing_live_approved'):
        d.need(p[field] is False)
    d.need(len(p['protected_source_sha256'])==911 and len(p['protected_external_sha256'])==359)
    d.need(set(p['source_sha256'])==INPUTS and INPUTS.isdisjoint(p['protected_source_sha256']))
    for rel,h in {**p['protected_source_sha256'],**p['source_sha256']}.items():
        path=(ROOT/rel).resolve(strict=True);d.need(path.is_relative_to(ROOT.resolve()) and d.digest(path)==h)
    for path,h in {**p['protected_external_sha256'],**p['launcher_toolchain_sha256']}.items():d.need(d.digest(path)==h)
    origin=Path(p['original_repo'])
    for rel,h in p['original_runtime_sha256'].items():d.need(d.digest(origin/rel)==h)
    import subprocess
    for repo,branch in ((ROOT,'feat/m3-completion-20261207'),(origin,'feat/ai-workflow-v2')):
        for args,expected in ((['branch','--show-current'],branch),(['rev-parse','HEAD'],
            'baa327057527ba9c3648e0a270e02e3f05b132f7'),(['diff','--cached','--name-only'],'')):
            # Read-only proof forbids opening even NUL with write flags; use a
            # pipe for this initial capture, without weakening the frozen hook.
            d.need(subprocess.check_output(['git',*args],cwd=repo,stderr=subprocess.PIPE).decode().strip()==expected)
    prior=d.read(ROOT/'docs/m3/PROGRESS_M3_D1_V06_PREPARED_PACKAGE_20261208.json')
    for field in ('target','slots','SQL_sha256','request_budget','timing_policy','migration_names','bucket_body'):
        d.need(p[field]==prior[field])
    import d1_input_stage_offline_v01 as model
    model.Binding(p['planned_input_id'],p['planned_run_id'],d.digest(PACKAGE),d.fp(p['source_sha256']))
    d.need({p['planned_input_id'],p['planned_run_id']}.isdisjoint({prior['planned_input_id'],prior['planned_run_id']}))
    # Capture exact historical inventories in VerifiedSources, not only hashes.
    receipt=d.read(ROOT/'docs/m3/PROGRESS_M3_D1_V06_RESULT_20261209.receipt.json')
    for key in ('run_and_input_and_authority_files_sha256','admission_observation_and_preserved_cache_evidence_sha256'):
        entries=receipt[key]
        for folder in {Path(x).parent for x in entries}:
            actual={x.relative_to(folder).as_posix() for x in folder.rglob('*') if x.is_file()}
            expected={Path(x).relative_to(folder).as_posix() for x in entries if Path(x).is_relative_to(folder)}
            d.need(actual==expected)
    manifest=d.read(MANIFEST)
    d.need(manifest['kind']=='NOURA_D1V07R1_OPERATIONS_MANIFEST' and manifest['owner_start_approved'] is False)
    d.need(d.digest(MANIFEST)==p['operations_manifest_sha256'])
    for field in ('request_budget','timing_policy','credential_policy'):
        d.need(manifest[field]==p[field])
    d.need(manifest['input_id']==p['planned_input_id'] and manifest['run_id']==p['planned_run_id'])
    d.need(manifest['guarded_runtime_permission_attempt_proposed'] is True and manifest['executor_permission_preproven'] is False)
    broker=d.Broker(Path('C:/NOURA_SYNTHETIC_ARGUMENTS_ONLY'),p,b'SYNTHETIC_D1V03_LOCAL_SEAL_ONLY___',_test_source='SIMULATED')
    d.need(len(manifest['slots'])==20)
    for row,slot in zip(manifest['slots'],d.SLOTS,strict=True):
        tool,args=broker.arguments(slot)
        d.need(row['slot']==slot and row['order']==d.SLOTS.index(slot)+1 and row['operation']==tool and row['arguments_sha256']==d.fp(args))
        d.need(row['mutating'] is (slot in d.MUTATIONS) and row['postflight'] is (slot in d.POST))
    for root, entries in p['preserved_aborted_v07_inventories'].items():
        folder=Path(root)
        d.need({x.relative_to(folder).as_posix() for x in folder.rglob('*') if x.is_file()}==set(entries))
        for rel, expected in entries.items():d.need(d.digest(folder/rel)==expected)
    return p


def audit(value,blueprint):
    summary=observer.audit_observation(value,blueprint)
    cap=value['audit']['d1_owner_capability'];executor=value['catalog_executor']
    role=executor['role'];targets=executor['targets']
    eligible=(type(role) is dict and role.get('name')=='postgres'
        and all(type(role.get(x)) is bool for x in ('super','bypass','inherit'))
        and len(targets)==2 and {x['schema']+'.'+x['name'] for x in targets}=={'storage.objects','storage.buckets'}
        and all(x['owner']=='supabase_storage_admin' and x['rls'] is True for x in targets))
    return {**summary,'interpreted':True,
        'capability_stable_sha256':observer.digest({k:v for k,v in cap.items() if k!='observed_at'}),
        'guarded_attempt_eligible':eligible,'executor_permission_preproven':False,
        'guarded_attempt_requires_new_owner_approval':True}


def observation_ready(summary,stage,fresh):
    try:
        observer.need(summary['interpreted'] is True and summary['stage']==stage)
        observer.need(summary['preconditions']['storage_rls'] is True and summary['preconditions']['client_role_graph_safe'] is True)
        observer.need(summary['guarded_attempt_eligible'] is True and summary['executor_permission_preproven'] is False)
        observer.need(summary['identity_normalized'] is False)
        fresh(summary['observed_at'])
        return True
    except Exception:return False


def namespace(row,stage):
    summary=observer.namespace_observation(row,stage=stage)
    return {**summary,'interpreted':True}
