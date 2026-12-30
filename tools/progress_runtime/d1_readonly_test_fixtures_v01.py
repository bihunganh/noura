"""Synthetic vectors only; pure fixture functions from already pinned test code."""
from copy import deepcopy
from datetime import datetime, timezone
from types import SimpleNamespace
import json

import d1_readonly_preflight_offline_v01 as p


def observer():
    return {'current_user':p.ROLE,'session_user':p.ROLE,'transaction_read_only':True,
            'read_all_data_member':True,'role':{'name':p.ROLE,'super':False,'bypass':True,'inherit':True}}


def namespace(stage=0):
    from test_sdk_read_runner import synthetic_metadata
    meta=synthetic_metadata('post')['database']
    # Manifest expectations use multisets; actual SELECT has these ORDER BYs.
    # Preserve the frozen SR2 wire hash without replacing its approved value.
    for name in ('preferences','phases','metrics','previews','receipts'):
        meta['namespace'][name].sort(key=lambda x:(x['actor'],x.get('key',x.get('row',{}).get('id',''))))
    meta['base']['current_user']=p.ROLE
    for i,name in enumerate(p.MIGRATIONS[:min(stage,2)]):
        meta['base']['migrations'].append({'name':name,'version':'2026120801234'+str(i)})
    meta['base']['storage_bucket_count']=int(stage==3)
    return {'kind':'D1_READONLY_NAMESPACE_V01','observer':observer(),
            'snapshot':{'sdk_read_metadata':meta,'aliases_match':True,'media_absent':stage==0}}


def audit(stage=0):
    from test_d1_deployment_v05 import Model
    from test_d1_policy_guard_offline_v04 import synthetic
    from d1_deployment_v06 import BLUEPRINT
    blueprint=json.loads(BLUEPRINT.read_text(encoding='utf-8'))
    model=SimpleNamespace(stage=stage,blue=blueprint,audit_edit=lambda x:x)
    raw=Model.audit(model);raw['current_user']=p.ROLE
    cap=synthetic()
    executor={'identity_source':'PG_CATALOG_NOT_SESSION','name':'postgres','role':deepcopy(cap['role']),
        'targets':[{k:x[k] for k in ('schema','name','owner','rls','owner_usage','owner_member')} for x in cap['targets']]}
    cap.update(current_user=p.ROLE,session_user=p.ROLE,role=observer()['role'])
    for target in cap['targets']:
        target['owner_usage']=False;target['owner_member']=False
    value={'kind':'D1_READONLY_AUDIT_V01','observer':observer(),
           'audit':{'d1_audit':raw,'d1_owner_capability':cap},'catalog_executor':executor,'execution_proof':False}
    return value,blueprint


def http(slot,status=None):
    from d1_https_diagnostic_v03 import FakeCase,simulate
    if slot.startswith('REST_CONFIG'):
        raw={'db_schema':'public,noura_progress_api','db_extra_search_path':'public,extensions',
             'jwt_secret':'SYNTHETIC_CANARY_NEVER_PERSIST'}
    elif slot.startswith('STORAGE_CONFIG'):
        raw={'fileSizeLimit':10485760,'capabilities':{'object_versioning':True},'migrationVersion':'synthetic-current'}
    else:
        from d1_https_v06 import BUCKET
        raw={k:v for k,v in BUCKET.items() if k!='type'}
    return simulate(slot,FakeCase(status=(404 if slot=='BUCKET_PRE' else 200) if status is None else status,
                                  body=p.canonical(raw)))
