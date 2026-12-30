"""OFFLINE-only postflight observer v3. No dispatch, permit, key prompt or socket.
Failed preconditions remain recorded failures. This module cannot authorize or
finalize deployment and never writes into consumed run roots.
"""
from copy import deepcopy
from pathlib import Path
import argparse
import hmac
import json
import sys

import d1_deployment_v02 as old

ROOT=old.ROOT
CAPSULE=ROOT/'docs/m3/PROGRESS_M3_D1_OWNER_POSTFLIGHT_SOURCE_CAPSULE_20261208.json'
FROZEN_RECEIPT=ROOT/'docs/m3/PROGRESS_M3_D1_V2_RESULT_20261208.receipt.json'
DERIVED_REPORT=ROOT/'docs/m3/PROGRESS_M3_D1_POSTFLIGHT_V3_FROZEN_REPLAY_20261208.json'
INPUTS={
 'tools/progress_runtime/d1_postflight_offline_v03.py',
 'tools/progress_runtime/test_d1_postflight_offline_v03.py',
 'tools/progress_runtime/d1_owner_capability_v03.READONLY.sql',
 'tools/progress_runtime/test_d1_owner_capability_v03_postgres.py',
 'docs/m3/PROGRESS_M3_D1_MINIMUM_PRIVILEGE_PROPOSAL_20261208.txt',
 'docs/m3/PROGRESS_M3_D1_OWNER_DISCOVERY_PROPOSAL_20261208.json',
}
need=old.need; fp=old.fp; stamp=old.stamp; definition_fp=old.definition_fp
wire=old.wire


def _audit_structure(raw,blueprint):
    need(type(raw) is dict and raw['current_user']=='postgres')
    stamp(raw['observed_at'])  # historical evidence; never a freshness permit
    defs=raw['d1'];policies=defs['deny'];media=defs['media']
    preconditions={k:defs[k] for k in ('storage_rls','policy_owner_ok','client_role_graph_safe')}
    need(all(type(v) is bool for v in preconditions.values()))
    has_deny=bool(policies);has_media=bool(media['schemas'])
    if not has_deny:need(raw['buckets']==[] and raw['object_counts']=={})
    if has_deny:need(definition_fp(policies)==blueprint['deny_catalog_sha256'])
    if has_media:need(has_deny and definition_fp(media)==blueprint['media_catalog_sha256'])
    else:need(media=={'schemas':[],'relations':[],'functions':[]})
    state=[raw[k] for k in ('runtime_rows','enabled_rows','build_rows','artifact_rows','grant_rows')]
    need(all(x is None or type(x) is int for x in state))
    need(state==([1,0,0,0,0] if has_media else [None]*5))
    need(raw['api_relations']==[])
    target=[b for b in raw['buckets'] if b['id']=='progress-private' or b['name']=='progress-private']
    need(len(target)<=1)
    if target:
        need(has_media and all(target[0].get(k)==v for k,v in wire.BUCKET.items()) and target[0]['public'] is False)
        need('lifecycle_configuration' in target[0] and target[0]['lifecycle_configuration'] is None)
        need(type(raw['object_counts'].get('progress-private',0)) is int and raw['object_counts'].get('progress-private',0)==0)
    need({'type','versioning_status','lifecycle_configuration'}<=set(raw['bucket_columns']))
    for override in raw['api_overrides']:
        k,value=override['setting'].split('=',1)
        if k=='pgrst.db_pre_config':need(not value)
        elif value:wire.schemas(value)
    functions=[f for f in raw['functions'] if f['schema'] not in ('noura_media_private','noura_media_api')]
    views=raw['views']
    triggers=raw['triggers'];events=raw['event_triggers']
    need(len(functions)<=512 and len(views)<=128 and len(triggers)<=512 and len(events)<=128)
    inventory=[{'kind':'function','identity':f['signature'],'sha256':fp(f)} for f in functions]
    inventory += [{'kind':'view','identity':v['schema']+'.'+v['name'],'sha256':fp(v)} for v in views]
    inventory += [{'kind':'trigger','identity':t['schema']+'.'+t['table']+'.'+t['name'],'sha256':fp(t)} for t in triggers]
    inventory += [{'kind':'event_trigger','identity':t['name'],'sha256':fp(t)} for t in events]
    invariant={k:raw[k] for k in ('role_graph','roles','default_acl','api_overrides')}
    invariant['functions']=functions;invariant['views']=views
    invariant['triggers']=triggers;invariant['event_triggers']=events
    invariant['policies']=[x for x in raw['policies'] if x['name'] not in ('noura_media_objects_deny_v01','noura_media_bucket_deny_v01')]
    invariant['buckets']=[x for x in raw['buckets'] if x['id']!='progress-private']
    invariant['objects']={k:v for k,v in raw['object_counts'].items() if k!='progress-private'}
    return {'observed_at':raw['observed_at'],'stage':int(has_deny)+int(has_media)+int(bool(target)),
            'inventory':inventory,'inventory_sha256':fp(inventory),'invariant_sha256':fp(invariant),
            'bucket_present':bool(target),'media_enabled':False,'preconditions':preconditions,
            'full_catalog_sha256':fp({k:v for k,v in raw.items() if k!='observed_at'}),
            'failed_preconditions':[k for k,v in preconditions.items() if not v]}


def audit_observation(raw,blueprint):
    """A failed predicate is observable evidence, never a mutation permit."""
    raw_hash=fp(raw)
    try:
        summary=_audit_structure(raw,blueprint)
        return {**summary,'interpreted':True,'raw_sha256':raw_hash,
                'observation_status':'RECORDED_FAILED_PRECONDITIONS' if summary['failed_preconditions'] else 'RECORDED_STRUCTURE',
                'mutation_permitted':False,'deployment_pass':False}
    except Exception:
        return {'interpreted':False,'raw_sha256':raw_hash,
                'observation_status':'RECORDED_UNINTERPRETABLE_AUDIT',
                'mutation_permitted':False,'deployment_pass':False}


def namespace_observation(row,phase,stage,expected_hash):
    need(phase in ('pre','post') and type(stage) is int and 0<=stage<=3)
    need(type(row) is dict and set(row)=={'sdk_read_metadata','aliases_match','media_absent'})
    need(row['aliases_match'] is True and row['media_absent'] is (stage==0))
    db=deepcopy(row['sdk_read_metadata'])
    # Exact known infrastructure delta only; no original/data normalization.
    if phase=='post':
        n=min(stage,2);migrations=db['base']['migrations']
        removed=[x for x in migrations if x['name'] in old.MIGRATIONS]
        need(len(removed)==n and {x['name'] for x in removed}==set(old.MIGRATIONS[:n]))
        need(db['base']['storage_bucket_count']==int(stage==3))
        db['base']['migrations']=[x for x in migrations if x['name'] not in old.MIGRATIONS]
        db['base']['storage_bucket_count']=0
    else:need(stage==0)
    meta={'evidence_kind':'MCP_READONLY_M3_SDK_READ_METADATA','stage':phase,'project':old.s.PROJECT,'database':db}
    reader=old.frozen_reader();reader.metadata(meta,phase,fresh=False)
    digest=old.s.sha(reader.stable(meta).encode());need(digest==expected_hash)
    return {'observed_at':db['observed_at'],'namespace_sha256':digest,'rows':34,
            'interpretation':'HISTORICAL_OFFLINE_NO_FRESHNESS_PERMIT'}


def classify_postflight(pre,post,namespace_pre,namespace_post,dispatched):
    need(type(dispatched) is list and len(dispatched)==len(set(dispatched)) and set(dispatched)<=set(old.SLOTS))
    need({'PROJECT_PRE','NAMESPACE_PRE','AUDIT_PRE','AUDIT_POST','NAMESPACE_POST','PROJECT_POST'}<=set(dispatched))
    for namespace in (namespace_pre,namespace_post):
        need(namespace['rows']==34 and type(namespace['rows']) is int
             and namespace['interpretation']=='HISTORICAL_OFFLINE_NO_FRESHNESS_PERMIT')
    result={'mutation_permitted':False,'deployment_pass':False,'Flutter_write_gate':False,
            'evidence_kind':'OFFLINE_POSTFLIGHT_OBSERVATION_NOT_AUTHORIZATION'}
    if set(dispatched)&old.MUTATIONS:
        return {**result,'status':'MUTATION_DISPATCHED_OUTCOME_REQUIRES_RECONCILIATION'}
    if not (pre.get('interpreted') is True and post.get('interpreted') is True):
        return {**result,'status':'UNINTERPRETABLE_POSTFLIGHT_NO_SUCCESS_CLAIM'}
    if (pre['stage']!=0 or post['stage']!=0 or pre['full_catalog_sha256']!=post['full_catalog_sha256']
        or namespace_pre['namespace_sha256']!=namespace_post['namespace_sha256']
        or stamp(post['observed_at'])<=stamp(pre['observed_at'])
        or stamp(namespace_post['observed_at'])<=stamp(namespace_pre['observed_at'])):
        return {**result,'status':'DRIFT_OR_OUT_OF_ORDER_NO_SUCCESS_CLAIM'}
    return {**result,'status':'FAILED_PREFLIGHT_NO_MUTATION_BASELINE_UNCHANGED' if pre['failed_preconditions'] else 'STOPPED_NO_MUTATION_BASELINE_UNCHANGED',
            'failed_preconditions':pre['failed_preconditions'],'namespace_rows':34}


def policy_capability_observation(raw):
    """Read-only declaration classifier, not a DDL permission attestation."""
    result={'raw_sha256':fp(raw),'mutation_permitted':False,'deployment_pass':False,
            'status':'UNVERIFIED_POLICY_CAPABILITY','actual_DDL_tested':False}
    try:
        need(raw['current_user']=='postgres' and raw['role']['name']=='postgres')
        need(type(raw['role']['super']) is bool and type(raw['role']['bypass']) is bool)
        targets=raw['targets'];need(len(targets)==2)
        names={t['schema']+'.'+t['name'] for t in targets}
        need(names=={'storage.objects','storage.buckets'})
        need(all(t['rls'] is True and t['client_owner_membership']==[] for t in targets))
        settings={x['name']:x for x in raw['settings']};need(len(settings)==len(raw['settings']))
        need(all(type(x['pending_restart']) is bool for x in settings.values()))
        ver=settings['supautils.version'];grants=settings['supautils.policy_grants']
        need(ver['context']=='internal' and bool(ver['setting']) and ver['setting']==raw['supautils_version'])
        need(grants['context'] in ('superuser','internal') and grants['setting']==raw['policy_grants'])
        need(not any(x['pending_restart'] for x in settings.values()))
        libs=[]
        for name in ('shared_preload_libraries','session_preload_libraries','local_preload_libraries'):
            if name in settings:libs.extend(x.strip() for x in settings[name]['setting'].split(','))
        need('supautils' in libs)
        parsed=old.s.decode(raw['policy_grants'].encode('utf-8'))
        need(type(parsed) is dict and type(parsed.get('postgres')) is list
             and all(type(x) is str for x in parsed['postgres']))
        covered={name:name in parsed['postgres'] for name in sorted(names)}
        return {**result,'status':'DECLARED_POLICY_CAPABILITY_CANDIDATE' if all(covered.values()) else 'DECLARED_POLICY_CAPABILITY_INCOMPLETE',
                'current_user':'postgres','table_policy_coverage':covered,'version':ver['setting'],
                'owner_role_change_requested':False,'provider_path_not_execution_proof':True}
    except Exception:return result


def check_sources():
    p=old.check_package();c=old.read(CAPSULE)
    need(c['kind']=='NOURA_D1_OWNER_POSTFLIGHT_OFFLINE_CAPSULE' and c['live_allowed'] is False)
    need(set(c['source_sha256'])==INPUTS and len(c['protected_source_sha256'])==674)
    need(INPUTS.isdisjoint(c['protected_source_sha256']))
    for rel,h in {**c['protected_source_sha256'],**c['source_sha256']}.items():
        path=(ROOT/rel).resolve();need(path.is_relative_to(ROOT.resolve()) and old.digest(path)==h)
    receipt=old.read(FROZEN_RECEIPT);run=Path(receipt['run_root'])
    need({x.relative_to(run).as_posix() for x in run.rglob('*') if x.is_file()}==set(receipt['root_file_sha256']))
    for rel,h in receipt['root_file_sha256'].items():need(old.digest(run/rel)==h)
    for path,h in c['consumed_external_sha256'].items():need(old.digest(path)==h)
    return p,c


def replay_frozen():
    """No raw historical audit files exist; derive from sealed assessment only."""
    p,_=check_sources();receipt=old.read(FROZEN_RECEIPT);run=Path(receipt['run_root'])
    a=old.read(run/'assessment.json');sealed=old.read(run/'assessment.sealed.json')
    key=old.s.dpapi((run/'seal.dpapi').read_bytes(),False)
    need(sealed['body']==a and hmac.compare_digest(sealed['seal'],hmac.new(key,old.canonical(a),'sha256').hexdigest()))
    need(a['status']=='STOP_PREFLIGHT_STORAGE_POLICY_OWNER_PERMISSION' and a['D1_PASS'] is False)
    need(a['run_id']==p['planned_run_id'] and a['package_sha256']==old.digest(old.PACKAGE))
    need(a['claim_sha256']==old.digest(run/'claim.json'))
    slots={'PROJECT_PRE','NAMESPACE_PRE','AUDIT_PRE','AUDIT_POST','NAMESPACE_POST','PROJECT_POST'}
    need(set(a['request_slots'])==slots and a['requests_executed']==6)
    need({x.name.removesuffix('.dispatched.json') for x in run.glob('*.dispatched.json')}==slots)
    broker=old.Broker(run,p,key)  # read existing seals; no permit or claim creation
    for slot in slots:
        req=old.read(run/(slot+'.reserved.json'))
        need(req['slot']==slot and req['run_id']==p['planned_run_id'])
        need(old.fp(req)==old.read(run/(slot+'.dispatched.json'))['request_sha256'])
        if slot.startswith('PROJECT'):need(req['tool']=='get_project' and req['arguments']=={'id':old.s.PROJECT['id']})
        else:
            source=old.AUDIT_SQL if slot.startswith('AUDIT') else old.NS_SQL
            need(req['tool']=='execute_sql' and req['arguments']=={'project_id':old.s.PROJECT['id'],'query':source.read_bytes().decode('utf8')})
    for slot in ('PROJECT_PRE','PROJECT_POST','NAMESPACE_PRE'):broker.reply(slot)
    need(a['audit']['full_catalog_pre_post_equal'] is True and a['audit']['policy_owner_ok'] is False)
    need(a['audit']['bucket_count']==0 and a['audit']['media_schema_count']==0 and a['audit']['new_deny_policy_count']==0)
    for phase in ('pre','post'):need(a['namespace'][phase]['namespace_sha256']==p['SR2_namespace_stable_sha256'] and a['namespace'][phase]['retained_rows']==34)
    need(stamp(a['namespace']['post']['observed_at'])>stamp(a['namespace']['pre']['observed_at']))
    return {'kind':'NOURA_D1_OFFLINE_DERIVED_POSTFLIGHT_V3','status':'FAILED_PREFLIGHT_NO_MUTATION_BASELINE_UNCHANGED',
      'source_run_id':p['planned_run_id'],'source_assessment_sha256':old.digest(run/'assessment.json'),
      'source_receipt_sha256':old.digest(FROZEN_RECEIPT),'source_run_files':20,'namespace_rows':34,
      'historical_failed_preconditions':['policy_owner_ok'],'raw_reply_replayed':False,
      'provenance':'DERIVED_FROM_FROZEN_LOCAL_SEALED_ASSESSMENT_NOT_NEW_PROVIDER_CALL',
      'mutation_permitted':False,'deployment_pass':False,'Flutter_write_gate':False,'live_requests':0,
      'old_receipts_replaced':False,'old_run_reopened':False}


def write_derived_report():
    # Fixed NEW output, no user path or writes into a consumed evidence root.
    result=replay_frozen()
    result={**result,'source_capsule_sha256':old.digest(CAPSULE),'is_operational_receipt':False}
    old.write(DERIVED_REPORT,result)  # exclusive create + fsync, no overwrite
    return {'status':'OFFLINE_DERIVED_REPORT_WRITTEN','path':str(DERIVED_REPORT),
            'sha256':old.digest(DERIVED_REPORT),'deployment_pass':False,'mutation_permitted':False}


def main(argv=None):
    parser=argparse.ArgumentParser();mode=parser.add_mutually_exclusive_group()
    for flag in ('replay-frozen','check','write-derived'):mode.add_argument('--'+flag,action='store_true')
    args=parser.parse_args(argv)
    try:
        if args.write_derived:result=write_derived_report()
        elif args.replay_frozen:result=replay_frozen()
        else:check_sources();result={'status':'OFFLINE_SOURCE_CHECK_PASS','live_requests':0,'mutation_permitted':False}
        print(old.canonical(result).decode());return 0
    except Exception:
        print('D1_POSTFLIGHT_OFFLINE_REJECTED_REDACTED',file=sys.stderr);return 2


if __name__=='__main__':raise SystemExit(main())
