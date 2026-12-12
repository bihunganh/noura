"""Pure read-observer v1. No transport, key reader, grant or live execution.

The real observer stays supabase_read_only_user. Catalog facts about a different
executor are observations, never a substitute for its identity or DDL proof.
"""
from collections import Counter
from copy import deepcopy
from datetime import datetime, timedelta, timezone
import hashlib
import json
from pathlib import Path
import re
import subprocess

ROOT = Path(__file__).resolve().parents[2]
CAPSULE = ROOT/'docs/m3/PROGRESS_M3_D1_READONLY_FIX_V01_SOURCE_CAPSULE_20261209.json'
ROLE = 'supabase_read_only_user'
PROJECT = {'id':'wuhxwgbhioooibquvbrt','name':'noura-dev',
           'region':'ap-southeast-1','status':'ACTIVE_HEALTHY'}
MIGRATIONS = ('noura_m3_d1_v03_storage_deny_20261208',
              'noura_m3_d1_v03_media_grants_20261208')
PHASE_PROJECTION = """pg_catalog.jsonb_build_object('id',p.id,'owner_id',p.owner_id,
 'start_date',p.start_date,'end_date',p.end_date,'name',p.name,
 'objective',p.objective,'note',p.note,'version',p.version,
 'deleted',p.deleted_at IS NOT NULL)"""
METRIC_PROJECTION = """pg_catalog.jsonb_build_object('id',p.id,'owner_id',p.owner_id,
 'date',p.metric_date,'timezone_snapshot',p.timezone_snapshot,'version',p.version,
 'deleted',p.deleted_at IS NOT NULL,
 'weight_kg',CASE WHEN p.weight_kg IS NULL THEN NULL ELSE pg_catalog.to_char(p.weight_kg,'FM9990.00') END,
 'waist_cm',CASE WHEN p.waist_cm IS NULL THEN NULL ELSE pg_catalog.to_char(p.waist_cm,'FM9990.00') END)"""
OBSERVER_SQL = """pg_catalog.jsonb_build_object(
 'current_user',current_user,'session_user',session_user,
 'transaction_read_only',pg_catalog.current_setting('transaction_read_only')::boolean,
 'read_all_data_member',pg_catalog.pg_has_role(current_user,'pg_read_all_data','USAGE'),
 'role',(SELECT pg_catalog.jsonb_build_object('name',rolname,'super',rolsuper,
 'bypass',rolbypassrls,'inherit',rolinherit) FROM pg_catalog.pg_roles WHERE rolname=current_user))"""


class Rejected(Exception):
    def __str__(self):
        return 'READONLY_PREFLIGHT_REJECTED'


def need(value):
    if not value:
        raise Rejected()


def canonical(value):
    return json.dumps(value,ensure_ascii=False,sort_keys=True,separators=(',',':'),allow_nan=False).encode('utf-8')


def digest(value):
    return hashlib.sha256(canonical(value)).hexdigest()


def same(a,b):
    return canonical(a)==canonical(b)


def stamp(value):
    need(type(value) is str)
    result = datetime.fromisoformat(value.replace('Z','+00:00'))
    need(result.utcoffset() is not None)
    return result.astimezone(timezone.utc)


def check_sources():
    """Read-only checks only; never import/execute any retired live wrapper."""
    capsule = json.loads(CAPSULE.read_text(encoding='utf-8'))
    need(capsule['kind']=='NOURA_D1_READONLY_FIX_OFFLINE_V01_CAPSULE')
    need(capsule['live_allowed'] is False and capsule['Flutter_write_gate'] is False)
    need(len(capsule['protected_source_sha256'])==853)
    need(set(capsule['source_sha256']).isdisjoint(capsule['protected_source_sha256']))
    for name,h in {**capsule['protected_source_sha256'],**capsule['source_sha256']}.items():
        path = (ROOT/name).resolve(strict=True)
        need(path.is_relative_to(ROOT.resolve()))
        need(hashlib.sha256(path.read_bytes()).hexdigest()==h)
    for name,h in capsule['protected_external_sha256'].items():
        need(hashlib.sha256(Path(name).read_bytes()).hexdigest()==h)
    for repo,branch in [(ROOT,'feat/m3-completion-20261207'),
                        (Path(capsule['original_repo']),'feat/ai-workflow-v2')]:
        for args,expected in [(['branch','--show-current'],branch),
            (['rev-parse','HEAD'],'baa327057527ba9c3648e0a270e02e3f05b132f7'),
            (['diff','--cached','--name-only'],'')]:
            result = subprocess.check_output(['git',*args],cwd=repo,stderr=subprocess.DEVNULL)
            need(result.decode().strip()==expected)
    return capsule


def namespace_sql():
    original = (ROOT/'tools/progress_runtime/sr2_v2_metadata.READONLY.sql').read_text(encoding='utf-8')
    for old,new in [('noura_progress_api.phase_json(p)',PHASE_PROJECTION),
                    ('noura_progress_api.metric_json(p)',METRIC_PROJECTION)]:
        need(original.count(old)==1)
        original = original.replace(old,new)
    return ('-- OFFLINE proposal; SELECT-only, exact retained namespace; no privileged helper calls.\n'
        'WITH namespace_snapshot AS MATERIALIZED (\n'+original.rstrip().removesuffix(';')+
        '\n) SELECT pg_catalog.jsonb_build_object(\n'
        " 'kind','D1_READONLY_NAMESPACE_V01','observer',"+OBSERVER_SQL+
        ",\n 'snapshot',pg_catalog.to_jsonb(n)) AS d1_readonly_namespace FROM namespace_snapshot n;\n")


def audit_sql():
    original = (ROOT/'tools/progress_runtime/d1_audit_capability_v03.READONLY.sql').read_text(encoding='utf-8')
    return ('-- OFFLINE proposal: observer identity is not a migration-executor claim.\n'
        'WITH read_audit AS MATERIALIZED (\n'+original.rstrip().removesuffix(';')+
        "\n) SELECT pg_catalog.jsonb_build_object('kind','D1_READONLY_AUDIT_V01',\n"
        " 'observer',"+OBSERVER_SQL+",\n 'audit',a.d1_preflight_observation,\n"
        " 'catalog_executor',pg_catalog.jsonb_build_object('identity_source','PG_CATALOG_NOT_SESSION',\n"
        " 'name','postgres','role',(SELECT pg_catalog.jsonb_build_object('name',rolname,\n"
        " 'super',rolsuper,'bypass',rolbypassrls,'inherit',rolinherit)\n"
        " FROM pg_catalog.pg_roles WHERE rolname='postgres'),\n"
        " 'targets',(SELECT coalesce(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(\n"
        " 'schema',n.nspname,'name',c.relname,'owner',pg_catalog.pg_get_userbyid(c.relowner),\n"
        " 'rls',c.relrowsecurity,'owner_usage',pg_catalog.pg_has_role('postgres',c.relowner,'USAGE'),\n"
        " 'owner_member',pg_catalog.pg_has_role('postgres',c.relowner,'MEMBER')) ORDER BY c.relname),'[]'::jsonb)\n"
        " FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace\n"
        " WHERE n.nspname='storage' AND c.relname IN ('objects','buckets') AND c.relkind='r')),\n"
        " 'execution_proof',false) AS d1_readonly_audit FROM read_audit a;\n")


def observer(value):
    need(type(value) is dict and set(value)=={'current_user','session_user','transaction_read_only',
        'read_all_data_member','role'})
    need(value['current_user']==value['session_user']==ROLE)
    role = value['role']
    need(type(role) is dict and set(role)=={'name','super','bypass','inherit'})
    need(role['name']==ROLE and role['super'] is False and role['bypass'] is True
         and role['inherit'] is True)
    need(value['transaction_read_only'] is True and value['read_all_data_member'] is True)
    return deepcopy(value)


def baseline():
    # Immutable business baseline is separate from observer identity and authority.
    path = ROOT/'docs/m3/PROGRESS_M3_W1_RECOVERY_MANIFEST_20261207.json'
    return json.loads(path.read_text(encoding='utf-8'))


def namespace_observation(value,*,stage=0,at=None):
    need(type(value) is dict and set(value)=={'kind','observer','snapshot'})
    need(value['kind']=='D1_READONLY_NAMESPACE_V01')
    who = observer(value['observer'])
    row = value['snapshot']
    need(type(row) is dict and set(row)=={'sdk_read_metadata','aliases_match','media_absent'})
    need(row['aliases_match'] is True and type(stage) is int and 0<=stage<=3)
    need(row['media_absent'] is (stage==0))
    db = deepcopy(row['sdk_read_metadata'])
    need(set(db)=={'phase','observed_at','base','namespace'} and db['phase']=='post')
    base = db['base']
    need(set(base)=={'observed_at','current_user','server_version','schema','migrations',
                     'storage_bucket_count','accounts'})
    need(base['current_user']==who['current_user'] and base['server_version']=='17.11')
    m = baseline()
    need(type(base['migrations']) is list and type(base['storage_bucket_count']) is int)
    # Only the exact known D1 infrastructure delta may be removed for comparison.
    infrastructure = [x for x in base['migrations'] if x['name'] in MIGRATIONS]
    need(len(infrastructure)==min(stage,2) and {x['name'] for x in infrastructure}==set(MIGRATIONS[:min(stage,2)]))
    need(base['storage_bucket_count']==int(stage==3))
    unchanged_migrations = [x for x in base['migrations'] if x['name'] not in MIGRATIONS]
    schema = {k:v for k,v in base['schema'].items() if k not in {'observed_at','postgres_version'}}
    need(same(schema,m['baseline']['expected_schema']) and same(unchanged_migrations,m['baseline']['expected_migrations']))
    need(type(base['accounts']) is list and len(base['accounts'])==2)
    # Manifest owner identities are deliberately read, not taken from a caller.
    need(set(m['accounts'])=={'A','B'})
    owner_map = {actor:item['owner_id'] for actor,item in m['accounts'].items()}
    need(same({a['role']:a['owner_id'] for a in base['accounts']},owner_map))
    for account in base['accounts']:
        need(set(account)=={'role','owner_id','user_exists','email_confirmed','user_flags_eligible',
                           'profile_guard_eligible','progress_counts'})
        need(all(account[k] is True for k in ('user_exists','email_confirmed','user_flags_eligible','profile_guard_eligible')))
        need(same(account['progress_counts'],m['postflight']['owner_counts'][account['role']]))
    observed = stamp(db['observed_at'])
    now = datetime.now(timezone.utc) if at is None else stamp(at)
    need(abs((observed-stamp(base['observed_at'])).total_seconds())<=30)
    need(-timedelta(seconds=30)<=now-observed<=timedelta(minutes=5))
    ns,expected = db['namespace'],m['postflight']['expected_namespace']
    need(type(ns) is dict and set(ns)==set(expected))
    need(same(ns['global_entity_hits'],expected['global_entity_hits']))
    for name in ('preferences','phases','metrics','receipts'):
        need(Counter(canonical(x) for x in ns[name])==Counter(canonical(x) for x in expected[name]))
    need(all(type(x.get('expired')) is bool for x in ns['previews']))
    strip = lambda items:[{k:v for k,v in x.items() if k!='expired'} for x in items]
    need(Counter(canonical(x) for x in strip(ns['previews']))==Counter(canonical(x) for x in strip(expected['previews'])))
    old_keys = {(x['actor'],x['key']) for x in m['baseline']['namespace']['previews']}
    need(all(x['expired'] is True for x in ns['previews'] if (x['actor'],x['key']) in old_keys))
    stable = deepcopy(ns)
    for x in stable['previews']:
        x.pop('expired',None)
    frozen = json.loads((ROOT/'docs/m3/PROGRESS_M3_D1_V06_PREPARED_PACKAGE_20261208.json').read_text(encoding='utf-8'))
    need(digest(stable)==frozen['SR2_namespace_stable_sha256'])
    return {'kind':'READONLY_NAMESPACE_OBSERVATION_V01','observed_at':db['observed_at'],
            'observer':who,'namespace_sha256':digest(stable),'rows':34,'stage':stage,
            'identity_normalized':False,'mutation_permitted':False,'deployment_pass':False}


def audit_observation(value,blueprint,*,at=None):
    need(type(value) is dict and set(value)=={'kind','observer','audit','catalog_executor','execution_proof'})
    need(value['kind']=='D1_READONLY_AUDIT_V01' and value['execution_proof'] is False)
    who = observer(value['observer'])
    raw = value['audit']
    need(type(raw) is dict and set(raw)=={'d1_audit','d1_owner_capability'})
    audit,cap = raw['d1_audit'],raw['d1_owner_capability']
    need(audit['current_user']==cap['current_user']==cap['session_user']==who['current_user'])
    need(same(cap['role'],who['role']) and cap['database']=='postgres')
    for t in (audit['observed_at'],cap['observed_at']):
        now = datetime.now(timezone.utc) if at is None else stamp(at)
        need(-timedelta(seconds=30)<=now-stamp(t)<=timedelta(minutes=5))
    structure = audit_structure(audit,blueprint)
    executor = value['catalog_executor']
    need(type(executor) is dict and set(executor)=={'identity_source','name','role','targets'})
    need(executor['identity_source']=='PG_CATALOG_NOT_SESSION' and executor['name']=='postgres')
    need(executor['role'] is None or executor['role']['name']=='postgres')
    # Policy declarations are about the named catalog role, not the observer.
    declared = False
    try:
        settings = {x['name']:x for x in cap['settings']}
        need(len(settings)==len(cap['settings']) and cap['database']=='postgres')
        setting = settings['supautils.policy_grants']
        need(setting['setting']==cap['policy_grants'] and setting['pending_restart'] is False)
        grants = json.loads(setting['setting'])
        need(type(grants) is dict and type(grants.get('postgres')) is list)
        tables = grants['postgres'];need(len(tables)==len(set(tables)) and all(type(x) is str and '*' not in x for x in tables))
        need({'storage.objects','storage.buckets'}<=set(tables))
        need(len(executor['targets'])==2 and {x['schema']+'.'+x['name'] for x in executor['targets']}=={'storage.objects','storage.buckets'})
        need(all(x['owner']=='supabase_storage_admin' and x['rls'] is True for x in executor['targets']))
        declared = True
    except (Rejected,KeyError,TypeError,ValueError):
        pass
    return {**structure,'kind':'READONLY_AUDIT_OBSERVATION_V01','observer':who,
            'observed_current_user':who['current_user'],'catalog_executor_name':'postgres',
            'executor_identity_source':'PG_CATALOG_NOT_SESSION',
            'catalog_executor_sha256':digest(executor),'declaration_observed':declared,
            'declaration_status':'OBSERVED_EXECUTION_UNPROVEN' if declared else 'UNVERIFIED',
            'actual_DDL_tested':False,
            'executor_permission_proven':False,'identity_normalized':False,
            'blockers':['NEW_REVIEWED_EXECUTION_BINDING_REQUIRED','EXECUTOR_DDL_UNPROVEN',
                        'OFFLINE_ONLY_NO_OWNER_START'],
            'mutation_permitted':False,'deployment_pass':False}


def audit_structure(raw,blueprint):
    """Same structural predicates as frozen observer; identity checked honestly."""
    need(type(raw) is dict and raw['current_user']==ROLE)
    stamp(raw['observed_at'])
    defs=raw['d1'];policies=defs['deny'];media=defs['media']
    preconditions={k:defs[k] for k in ('storage_rls','policy_owner_ok','client_role_graph_safe')}
    need(all(type(v) is bool for v in preconditions.values()))
    has_deny=bool(policies);has_media=bool(media['schemas'])
    if not has_deny:need(raw['buckets']==[] and raw['object_counts']=={})
    # Frozen definition fingerprint strips PostgreSQL formatting only.
    from d1_postflight_offline_v03 import definition_fp
    if has_deny:need(definition_fp(policies)==blueprint['deny_catalog_sha256'])
    if has_media:need(has_deny and definition_fp(media)==blueprint['media_catalog_sha256'])
    else:need(media=={'schemas':[],'relations':[],'functions':[]})
    state=[raw[k] for k in ('runtime_rows','enabled_rows','build_rows','artifact_rows','grant_rows')]
    need(all(x is None or type(x) is int for x in state))
    need(state==([1,0,0,0,0] if has_media else [None]*5))
    need(raw['api_relations']==[])
    from d1_https_v06 import BUCKET,schemas
    target=[b for b in raw['buckets'] if b['id']=='progress-private' or b['name']=='progress-private']
    need(len(target)<=1)
    if target:
        need(has_media and all(target[0].get(k)==v for k,v in BUCKET.items()) and target[0]['public'] is False)
        need('lifecycle_configuration' in target[0] and target[0]['lifecycle_configuration'] is None)
        need(type(raw['object_counts'].get('progress-private',0)) is int and raw['object_counts'].get('progress-private',0)==0)
    need({'type','versioning_status','lifecycle_configuration'}<=set(raw['bucket_columns']))
    for override in raw['api_overrides']:
        k,value=override['setting'].split('=',1)
        if k=='pgrst.db_pre_config':need(not value)
        elif value:schemas(value)
    functions=[f for f in raw['functions'] if f['schema'] not in ('noura_media_private','noura_media_api')]
    views=raw['views'];triggers=raw['triggers'];events=raw['event_triggers']
    need(len(functions)<=512 and len(views)<=128 and len(triggers)<=512 and len(events)<=128)
    inventory=[{'kind':'function','identity':f['signature'],'sha256':digest(f)} for f in functions]
    inventory += [{'kind':'view','identity':v['schema']+'.'+v['name'],'sha256':digest(v)} for v in views]
    inventory += [{'kind':'trigger','identity':t['schema']+'.'+t['table']+'.'+t['name'],'sha256':digest(t)} for t in triggers]
    inventory += [{'kind':'event_trigger','identity':t['name'],'sha256':digest(t)} for t in events]
    invariant={k:raw[k] for k in ('role_graph','roles','default_acl','api_overrides')}
    invariant.update(functions=functions,views=views,triggers=triggers,event_triggers=events)
    invariant['policies']=[x for x in raw['policies'] if x['name'] not in ('noura_media_objects_deny_v01','noura_media_bucket_deny_v01')]
    invariant['buckets']=[x for x in raw['buckets'] if x['id']!='progress-private']
    invariant['objects']={k:v for k,v in raw['object_counts'].items() if k!='progress-private'}
    return {'observed_at':raw['observed_at'],'stage':int(has_deny)+int(has_media)+int(bool(target)),
            'inventory':inventory,'inventory_sha256':digest(inventory),'invariant_sha256':digest(invariant),
            'bucket_present':bool(target),'media_enabled':False,'preconditions':preconditions,
            'full_catalog_sha256':digest({k:v for k,v in raw.items() if k!='observed_at'}),
            'failed_preconditions':[k for k,v in preconditions.items() if not v]}


if __name__=='__main__':
    check_sources()
    print('{"status":"OFFLINE_SOURCE_CHECK_ONLY","DEV_calls":0,"mutation_permitted":false}')
