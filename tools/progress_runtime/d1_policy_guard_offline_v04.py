"""Offline policy-declaration classifier/guard component v4. No live operator.
Recognition is separate from freshness, execution proof and owner authorization.
"""
from copy import deepcopy
from datetime import timedelta
import argparse
import hmac
import os
from pathlib import Path
import re
import sys

import d1_owner_discovery_launcher_v01 as discovery

old=discovery.old;s=old.s;ROOT=old.ROOT
CAPSULE=ROOT/'docs/m3/PROGRESS_M3_D1_POLICY_GUARD_V04_SOURCE_CAPSULE_20261208.json'
RESULT=ROOT/'docs/m3/PROGRESS_M3_D1_POLICY_GUARD_V04_ASSESSMENT_20261208.json'
RECEIPT=ROOT/'docs/m3/PROGRESS_M3_D1_OWNER_DISCOVERY_RESULT_20261208.receipt.json'
INPUTS={'tools/progress_runtime/d1_policy_guard_offline_v04.py',
 'tools/progress_runtime/test_d1_policy_guard_offline_v04.py',
 'docs/m3/PROGRESS_M3_D1_POLICY_GUARD_V04_CONTRACT_20261208.txt'}
TARGETS={'storage.buckets','storage.objects'}
SETTING_NAMES={'supautils.policy_grants','supautils.version','shared_preload_libraries','session_preload_libraries','local_preload_libraries'}
need=old.need;read=old.read;digest=old.digest;fp=old.fp;write=old.write


def normalize_raw(raw):
    """Only structured allowlisted facts, no GUC/body disclosure or clock permit."""
    need(type(raw) is dict and len(old.canonical(raw))<=65536)
    need(set(raw)=={'observed_at','current_user','session_user','database','server_version','role','settings','policy_grants','supautils_version','targets'})
    s.stamp(raw['observed_at'])
    settings=raw['settings'];need(type(settings) is list and len(settings)<=5)
    mapped={}
    for item in settings:
        need(type(item) is dict and set(item)=={'name','setting','context','source','pending_restart'})
        need(item['name'] in SETTING_NAMES and item['name'] not in mapped)
        need(type(item['setting']) is str and type(item['pending_restart']) is bool)
        need(type(item['context']) is str and type(item['source']) is str)
        mapped[item['name']]=item
    grant=mapped['supautils.policy_grants'];need(grant['setting']==raw['policy_grants'])
    parsed=s.decode(grant['setting'].encode('utf8'))
    need(type(parsed) is dict and type(parsed.get('postgres')) is list)
    items=parsed['postgres'];need(all(type(x) is str for x in items) and len(items)==len(set(items)))
    need(not any('*' in x for x in items))
    version=mapped.get('supautils.version')
    if version:
        need(version['context']=='internal' and version['setting']==raw['supautils_version'] and bool(version['setting']))
    else:need(raw['supautils_version'] is None)
    preloads={name:bool(mapped.get(name) and 'supautils' in [x.strip() for x in mapped[name]['setting'].split(',')])
      for name in ('shared_preload_libraries','session_preload_libraries','local_preload_libraries')}
    return {'evidence_kind':'RAW_OBSERVATION','observed_at':raw['observed_at'],
      'current_user':raw['current_user'],'session_user':raw['session_user'],'database':raw['database'],
      'server_version':raw['server_version'],'role':deepcopy(raw['role']),'targets':deepcopy(raw['targets']),
      'settings_metadata':[{k:x[k] for k in ('name','context','source','pending_restart')} for x in settings],
      'policy_grants_json_valid':True,'table_coverage':{name:name in items for name in sorted(TARGETS)},
      'preload_declarations':preloads,'version_registered':version is not None,
      'version_available':version is not None,'raw_metadata_sha256':fp(raw)}


def classify_facts(facts):
    result={'kind':'POLICY_DECLARATION_CLASSIFICATION_V04','status':'UNVERIFIED_POLICY_DECLARATION',
      'declaration_candidate':False,'mutation_permitted':False,'deployment_pass':False,
      'actual_DDL_tested':False,'provider_deployed_commit_known':False,'facts_sha256':fp(facts)}
    try:
        need(facts['evidence_kind'] in ('RAW_OBSERVATION','FROZEN_SANITIZED_OBSERVATION'))
        s.stamp(facts['observed_at'])
        need(facts['current_user']==facts['session_user']=='postgres' and facts['database']=='postgres')
        need(type(facts['server_version']) is str and re.fullmatch(r'17\.\d+(?:\.\d+)?',facts['server_version']))
        role=facts['role'];need(type(role) is dict and set(role)=={'name','super','bypass','inherit'})
        need(role['name']=='postgres' and role['super'] is False)
        need(type(role['bypass']) is bool and type(role['inherit']) is bool)
        targets=facts['targets'];need(type(targets) is list and len(targets)==2)
        names={x['schema']+'.'+x['name'] for x in targets};need(names==TARGETS)
        for target in targets:
            need(set(target)=={'schema','name','owner','rls','force_rls','owner_usage','owner_member','client_owner_membership'})
            need(target['owner']=='supabase_storage_admin' and target['rls'] is True)
            need(all(type(target[k]) is bool for k in ('force_rls','owner_usage','owner_member')))
            need(target['client_owner_membership']==[])
        need(facts['policy_grants_json_valid'] is True and set(facts['table_coverage'])==TARGETS)
        need(all(type(x) is bool for x in facts['table_coverage'].values()))
        settings=facts['settings_metadata'];need(type(settings) is list and len(settings)<=5)
        mapped={}
        for item in settings:
            need(type(item) is dict and set(item)=={'name','context','source','pending_restart'})
            need(item['name'] in SETTING_NAMES and item['name'] not in mapped and type(item['pending_restart']) is bool)
            need(type(item['context']) is str and type(item['source']) is str)
            need(item['pending_restart'] is False);mapped[item['name']]=item
        grant=mapped['supautils.policy_grants']
        need(grant['context']=='sighup' and grant['source']=='configuration file')
        preloads=facts['preload_declarations'];need(set(preloads)=={'shared_preload_libraries','session_preload_libraries','local_preload_libraries'})
        need(all(type(x) is bool for x in preloads.values()))
        trusted=[]
        for name,context in [('session_preload_libraries','superuser'),('shared_preload_libraries','postmaster')]:
            if preloads[name]:
                item=mapped[name];need(item['context']==context and item['source']=='configuration file');trusted.append(name)
        need(bool(trusted))  # user local_preload_libraries alone is not trusted
        need(type(facts['version_registered']) is bool and type(facts['version_available']) is bool)
        need(facts['version_registered']==('supautils.version' in mapped))
        if facts['version_registered']:
            need(mapped['supautils.version']['context']=='internal' and facts['version_available'] is True)
        else:need(facts['version_available'] is False)
        complete=all(facts['table_coverage'].values())
        return {**result,'status':'SUPPORTED_POLICY_DECLARATION_CANDIDATE' if complete else 'INCOMPLETE_POLICY_DECLARATION',
          'declaration_candidate':complete,'profile':'PG17_REGISTERED_SIGHUP_POLICY_DECLARATION',
          'evidence_kind':facts['evidence_kind'],'observed_at':facts['observed_at'],
          'table_coverage':facts['table_coverage'],'trusted_preload_declarations':trusted,
          'version_known':facts['version_available'],'version_diagnostic':'AVAILABLE' if facts['version_available'] else 'UNAVAILABLE_NO_DEPLOYED_VERSION_CLAIM',
          'native_owner_flags':[{'table':x['schema']+'.'+x['name'],'owner_usage':x['owner_usage'],'owner_member':x['owner_member']} for x in targets]}
    except Exception:return result


def classify_raw(raw):
    try:return classify_facts(normalize_raw(raw))
    except Exception:return {'kind':'POLICY_DECLARATION_CLASSIFICATION_V04','status':'UNVERIFIED_POLICY_DECLARATION',
      'declaration_candidate':False,'mutation_permitted':False,'deployment_pass':False,'actual_DDL_tested':False,
      'raw_metadata_sha256':fp(raw)}


def guard_component(audit,capability,blueprint,at=None):
    """Diagnostic preflight component only. No authorization/file/client actions."""
    observation=discovery.observer.audit_observation(audit,blueprint)
    blocks=['NEW_REVIEWED_LIVE_PACKAGE_REQUIRED','FRESH_NAMESPACE_CONFIG_AND_SOURCE_AUDIT_REQUIRED','EXPLICIT_OWNER_START_REQUIRED']
    try:
        supported=(capability['kind']=='POLICY_DECLARATION_CLASSIFICATION_V04'
          and capability['status']=='SUPPORTED_POLICY_DECLARATION_CANDIDATE'
          and capability['profile']=='PG17_REGISTERED_SIGHUP_POLICY_DECLARATION'
          and capability['declaration_candidate'] is True and capability['mutation_permitted'] is False
          and capability['deployment_pass'] is False and capability['actual_DDL_tested'] is False
          and set(capability['table_coverage'])==TARGETS and all(x is True for x in capability['table_coverage'].values()))
    except Exception:supported=False
    if not supported:blocks.append('POLICY_DECLARATION_UNVERIFIED')
    if not observation.get('interpreted'):blocks.append('AUDIT_UNINTERPRETABLE')
    else:
        for key in ('storage_rls','client_role_graph_safe'):
            if observation['preconditions'][key] is not True:blocks.append(key.upper())
        if observation['stage']!=0:blocks.append('NONEMPTY_OR_PARTIAL_D1_PREFIX')
    if capability.get('evidence_kind')!='RAW_OBSERVATION':blocks.append('HISTORICAL_EVIDENCE_NEEDS_FRESH_OBSERVATION')
    clock=s.now() if at is None else s.stamp(at)
    for name,value in [('CAPABILITY',capability.get('observed_at')),('AUDIT',observation.get('observed_at'))]:
        try:need(-timedelta(seconds=30)<=clock-s.stamp(value)<=timedelta(minutes=5))
        except Exception:blocks.append(name+'_STALE_OR_UNAVAILABLE')
    native=observation.get('preconditions',{}).get('policy_owner_ok')
    if supported:
        try:
            flags=capability['native_owner_flags']
            need(len(flags)==2 and {x['table'] for x in flags}==TARGETS)
            need(all(type(x['owner_usage']) is bool and type(x['owner_member']) is bool for x in flags))
            need(native is all(x['owner_usage'] for x in flags))
        except Exception:blocks.append('OWNERSHIP_OBSERVATION_MISMATCH')
    return {'kind':'OFFLINE_POLICY_GUARD_COMPONENT_V04','policy_declaration_supported':supported,
      'native_policy_owner_ok':native,'native_flag_overridden':False,'blockers':blocks,
      'mutation_permitted':False,'deployment_pass':False,'Flutter_write_gate':False}


def check_sources():
    discovery.check_package();c=read(CAPSULE)
    need(c['kind']=='NOURA_POLICY_GUARD_V04_OFFLINE_CAPSULE' and c['live_allowed'] is False)
    need(set(c['source_sha256'])==INPUTS and len(c['protected_source_sha256'])==694)
    need(INPUTS.isdisjoint(c['protected_source_sha256']))
    for rel,h in {**c['protected_source_sha256'],**c['source_sha256']}.items():
        path=(ROOT/rel).resolve();need(path.is_relative_to(ROOT.resolve()) and digest(path)==h)
    for path,h in {**c['protected_external_sha256'],**c['public_source_sha256']}.items():need(digest(path)==h)
    receipt=read(RECEIPT);run=Path(receipt['run_root'])
    need({x.relative_to(run).as_posix() for x in run.rglob('*') if x.is_file()}==set(receipt['root_file_sha256']))
    for rel,h in receipt['root_file_sha256'].items():need(digest(run/rel)==h)
    return c,receipt,run


def frozen_facts():
    _,receipt,run=check_sources();p=discovery.read(discovery.PACKAGE)
    key=s.dpapi((run/'seal.dpapi').read_bytes(),False);broker=discovery.Broker(run,p,key)
    sealed=read(run/'assessment.sealed.json');assessment=read(run/'assessment.json')
    need(sealed['body']==assessment and hmac.compare_digest(sealed['seal'],hmac.new(key,old.canonical(assessment),'sha256').hexdigest()))
    need(assessment['status']=='DISCOVERY_COMPLETE_DECLARATIONS_ONLY' and assessment['requests']==3)
    for slot in discovery.SLOTS:need(digest(run/(slot+'.reply.json'))==assessment['accepted_reply_sha256'][slot]);broker.reply(slot)
    body=broker.reply('OWNER_CAPABILITY');summary=body['summary']
    supplementary=read(Path(receipt['external_audit_dir'])/'sanitized-observation.json')
    need(supplementary['source_capability_reply_sha256']==digest(run/'OWNER_CAPABILITY.reply.json'))
    need(supplementary['raw_reply_sha256']==body['raw_reply_sha256'] and supplementary['metadata_sha256']==summary['capability']['raw_sha256'])
    need(supplementary['server_observed_at']==summary['observed_at'] and supplementary['server_version']==summary['server_version'])
    need(summary['capability']['status']==assessment['capability']['status']=='UNVERIFIED_POLICY_CAPABILITY')
    return {'evidence_kind':'FROZEN_SANITIZED_OBSERVATION','observed_at':summary['observed_at'],
      'current_user':summary['current_user'],'session_user':summary['session_user'],'database':summary['database'],
      'server_version':summary['server_version'],'role':summary['role'],'targets':summary['targets'],
      'settings_metadata':summary['settings_metadata'],'policy_grants_json_valid':supplementary['policy_grants_json_valid'],
      'table_coverage':supplementary['postgres_policy_table_coverage'],'preload_declarations':supplementary['supautils_in_preload_declarations'],
      'version_registered':supplementary['registered_version_setting_present'],'version_available':supplementary['version_value_available'],
      'source_receipt_sha256':digest(RECEIPT),'source_capability_reply_sha256':digest(run/'OWNER_CAPABILITY.reply.json'),
      'raw_metadata_sha256':supplementary['metadata_sha256'],'source_run_id':p['planned_run_id']}


def assess_frozen():
    facts=frozen_facts();classification=classify_facts(facts)
    result={'kind':'NOURA_POLICY_GUARD_V04_DERIVED_OFFLINE_ASSESSMENT','classification':classification,
      'facts':facts,'original_classifier_status':'UNVERIFIED_POLICY_CAPABILITY','original_result_changed':False,
      'raw_reply_replayed':False,'raw_metadata_reconstructed':False,'source_capsule_sha256':digest(CAPSULE),
      'public_upstream_is_not_deployed_version_proof':True,'DEV_requests':0,'mutation_permitted':False,
      'deployment_pass':False,'Flutter_write_gate':False,'M3':'PARTIAL'}
    write(RESULT,result);return result


def main(argv=None):
    parser=argparse.ArgumentParser();mode=parser.add_mutually_exclusive_group()
    mode.add_argument('--check',action='store_true');mode.add_argument('--assess-frozen',action='store_true')
    args=parser.parse_args(argv)
    try:
        if args.assess_frozen:result=assess_frozen()
        else:check_sources();result={'status':'OFFLINE_SOURCE_CHECK_PASS','DEV_requests':0,'mutation_permitted':False}
        print(old.canonical(result).decode());return 0
    except Exception:
        print('POLICY_GUARD_OFFLINE_REJECTED_REDACTED',file=sys.stderr);return 2


if __name__=='__main__':raise SystemExit(main())
