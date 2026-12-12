"""D1 prepared operator. No authorization, credentials or DEV calls on --check.
MCP envelopes are explicitly dispatched by the trusted operator; no tool text
is executed. Storage/control-plane HTTPS is served by a private local worker.
"""
from copy import deepcopy
from datetime import timedelta
import argparse
import getpass
import hmac
import os
from pathlib import Path
import socket
import sys
import warnings
from functools import lru_cache

import sr2_activation_v2 as s
import d1_https_v02 as wire

ROOT=Path(__file__).resolve().parents[2]
PACKAGE=ROOT/'docs/m3/PROGRESS_M3_D1_ACTIVATION_PACKAGE_20261208.json'
AUDIT_SQL=ROOT/'tools/progress_runtime/d1_audit_v02.READONLY.sql'
NS_SQL=ROOT/'tools/progress_runtime/sr2_v2_metadata.READONLY.sql'
BLUEPRINT=ROOT/'docs/m3/PROGRESS_M3_D1_CATALOG_BLUEPRINT_20261208.json'
SLOTS=('PROJECT_PRE','NAMESPACE_PRE','AUDIT_PRE','REST_CONFIG_PRE','STORAGE_CONFIG_PRE',
 'BUCKET_PRE','NAMESPACE_READY','AUDIT_READY','APPLY_DENY','AUDIT_DENY','APPLY_RPC',
 'AUDIT_RPC','BUCKET_CREATE','BUCKET_VERIFY','AUDIT_POST','NAMESPACE_POST',
 'REST_CONFIG_POST','STORAGE_CONFIG_POST','BUCKET_POST','PROJECT_POST')
POST=set(SLOTS[14:])
MUTATIONS={'APPLY_DENY','APPLY_RPC','BUCKET_CREATE'}
SQL_FILES=('supabase/proposals/progress_media_storage_deny_v01.sql','supabase/proposals/progress_media_grants_v01.sql')
MIGRATIONS=('noura_m3_d1_storage_deny_v01_20261208','noura_m3_d1_media_grants_v01_20261208')
NEW_SOURCES={
 'tools/progress_runtime/d1_deployment_v02.py','tools/progress_runtime/d1_https_v02.py',
 'tools/progress_runtime/test_d1_deployment_v02.py','tools/progress_runtime/test_d1_audit_v02_postgres.py',
 'tools/progress_runtime/d1_audit_v02.READONLY.sql',
 'docs/m3/PROGRESS_M3_D1_CATALOG_BLUEPRINT_20261208.json',
 'docs/m3/PROGRESS_M3_D1_ACTIVATION_REVIEW_PACKET_20261208.txt',
}
need=s.need;read=s.read;write=s.write_new;digest=s.digest;canonical=s.canonical
now=s.now;stamp=s.stamp


def fp(value): return s.sha(canonical(value))


@lru_cache(maxsize=1)
def frozen_reader():
    # Resolve the original oracle BEFORE importing synthetic test fixtures.
    # Every production CLI/socket also checks the pinned original source map.
    _,_,_,reader=s.frozen.frozen_inputs()
    for module,name in ((reader,'sdk_read_runner.py'),(reader.c,'r0_runner.py'),(reader.oracle,'w1_recovery_metadata.py')):
        need(Path(module.__file__).resolve()==(s.frozen.ORIGIN/'tools/progress_runtime'/name).resolve())
    return reader


def definition_fp(value):
    """Normalize only SQL definition CRLF, never namespace/data strings."""
    item=deepcopy(value)
    if isinstance(item,list):
        for row in item:
            if type(row) is dict and type(row.get('definition')) is str:
                row['definition']=row['definition'].replace('\r\n','\n')
    elif type(item) is dict and 'functions' in item:
        for row in item['functions']:
            row['definition']=row['definition'].replace('\r\n','\n')
    return fp(item)


def check_package():
    p=read(PACKAGE)
    need(p['kind']=='NOURA_D1_DEPLOYMENT_PREPARED_V2' and p['status']=='PENDING_OWNER_REVIEW')
    need(p['owner_start_approved'] is False and p['Flutter_write_gate'] is False)
    need(p['target']==s.TARGET and str(s.uuid.UUID(p['planned_run_id']))==p['planned_run_id'])
    need(p['slots']==list(SLOTS) and p['request_budget']=={'total':20,'readonly':17,'SQL_apply':2,'bucket_create':1,'Auth':0,'objects':0,'retry':0})
    need(set(p['source_sha256'])==NEW_SOURCES and len(p['protected_source_sha256'])==660)
    need(NEW_SOURCES.isdisjoint(p['protected_source_sha256']))
    for rel,h in {**p['protected_source_sha256'],**p['source_sha256']}.items():
        path=(ROOT/rel).resolve();need(path.is_relative_to(ROOT.resolve()) and digest(path)==h)
    for rel,h in p['original_runtime_sha256'].items():need(digest(s.frozen.ORIGIN/rel)==h)
    for path,h in {**p['original_evidence_sha256'],**p['toolchain_sha256']}.items():need(digest(path)==h)
    sr=read(ROOT/'docs/m3/PROGRESS_M3_SR2_V2_RESULTS_20261208.json')
    need(sr['status']=='PASS_SDK8_EXACT34' and digest(Path(sr['evidence_root'])/'finalized.json')==sr['finalized_sha256'])
    need(len(p['SR2_run_files_sha256'])==102 and len(p['original_runtime_sha256'])==341
         and len(p['original_evidence_sha256'])==126 and len(p['toolchain_sha256'])==4)
    need(p['SR2_namespace_stable_sha256']==sr['namespace_stable_sha256'])
    for rel,h in p['SR2_run_files_sha256'].items():need(digest(Path(sr['evidence_root'])/rel)==h)
    need(p['migration_names']==list(MIGRATIONS))
    need(set(p['SQL_sha256'])==set(SQL_FILES))
    for rel,h in p['SQL_sha256'].items():need(rel in SQL_FILES and digest(ROOT/rel)==h)
    blueprint=read(BLUEPRINT)
    need(blueprint['catalog_query_sha256']==digest(AUDIT_SQL)
         and blueprint['deny_source_sha256']==p['SQL_sha256'][SQL_FILES[0]]
         and blueprint['media_source_sha256']==p['SQL_sha256'][SQL_FILES[1]])
    need(definition_fp(blueprint['deny_catalog'])==blueprint['deny_catalog_sha256']
         and definition_fp(blueprint['media_catalog'])==blueprint['media_catalog_sha256'])
    need(p['old_D1_manifest_sha256']==digest(ROOT/'docs/m3/PROGRESS_M3_DEV_RPC_STORAGE_MANIFEST_20261207.json'))
    import subprocess
    need(subprocess.check_output(['git','branch','--show-current'],cwd=ROOT).strip()==b'feat/m3-completion-20261207')
    need(subprocess.check_output(['git','rev-parse','HEAD'],cwd=ROOT).strip()==b'baa327057527ba9c3648e0a270e02e3f05b132f7')
    need(not subprocess.check_output(['git','diff','--cached','--name-only'],cwd=ROOT).strip())
    return p


def root_for(p): return Path(os.environ['LOCALAPPDATA'])/'NouraAI/validation/m3-d1-v2'/p['planned_run_id']


def permit(p,postflight=False):
    path=Path(os.environ['LOCALAPPDATA'])/'NouraAI/validation/m3-d1-v2-authorizations'/(p['planned_run_id']+'.json')
    a=read(path)
    need(set(a)=={'kind','run_id','package_sha256','owner_start_approved','owner_statement','scope','issued_at','expires_at'})
    need(a['kind']=='NOURA_D1V2_OWNER_START' and a['scope']=='DISABLED_INFRASTRUCTURE_ONLY'
         and a['run_id']==p['planned_run_id'] and a['package_sha256']==digest(PACKAGE)
         and a['owner_start_approved'] is True and type(a['owner_statement']) is str and bool(a['owner_statement']))
    start,end=stamp(a['issued_at']),stamp(a['expires_at'])
    need(start<=now() and (postflight or now()<end) and timedelta(0)<end-start<=timedelta(minutes=30))
    return a


def fresh(value):need(-timedelta(seconds=30)<=now()-stamp(value)<=timedelta(minutes=5))


def audit_summary(raw,blueprint):
    need(type(raw) is dict and raw['current_user']=='postgres')
    fresh(raw['observed_at'])
    defs=raw['d1'];policies=defs['deny'];media=defs['media']
    need(defs['storage_rls'] is True and defs['policy_owner_ok'] is True and defs['client_role_graph_safe'] is True)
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
            'bucket_present':bool(target),'media_enabled':False}


class Broker:
    def __init__(self,root,p,key):self.root,self.p,self.key=Path(root),p,key

    @classmethod
    def create(cls,p):
        permit(p);root=root_for(p);root.mkdir(parents=True,exist_ok=False)
        key=s.secrets.token_bytes(32);write(root/'claim.json',{'run_id':p['planned_run_id'],'package_sha256':digest(PACKAGE)})
        with (root/'seal.dpapi').open('xb') as out:out.write(s.dpapi(key,True));out.flush();os.fsync(out.fileno())
        return cls(root,p,key)

    @classmethod
    def open(cls,p,postflight=False):
        permit(p,postflight);root=root_for(p);claim=read(root/'claim.json')
        need(claim=={'run_id':p['planned_run_id'],'package_sha256':digest(PACKAGE)})
        return cls(root,p,s.dpapi((root/'seal.dpapi').read_bytes(),False))

    def reply(self,slot):
        obj=read(self.root/(slot+'.reply.json'));body=obj['body']
        need(hmac.compare_digest(obj['seal'],hmac.new(self.key,canonical(body),'sha256').hexdigest()))
        need(body['slot']==slot and body['run_id']==self.p['planned_run_id'] and body['claim_sha256']==digest(self.root/'claim.json'))
        req=read(self.root/(slot+'.reserved.json'));need(body['request_sha256']==fp(req)==read(self.root/(slot+'.dispatched.json'))['request_sha256'])
        return body['summary']

    def review(self,value):
        inventory=self.reply('AUDIT_PRE')
        need(set(value)=={'kind','audit_reply_sha256','inventory_sha256','reviewed','finding'})
        need(value['kind']=='D1_MANUAL_PRIVILEGED_PATH_REVIEW' and value['finding']=='NO_STORAGE_BYPASS_AFTER_SOURCE_REVIEW')
        need(value['audit_reply_sha256']==digest(self.root/'AUDIT_PRE.reply.json') and value['inventory_sha256']==inventory['inventory_sha256'])
        need(value['reviewed']==inventory['inventory'])
        write(self.root/'audit-review.json',{'body':value,'seal':hmac.new(self.key,canonical(value),'sha256').hexdigest()})

    def reviewed(self):
        obj=read(self.root/'audit-review.json');need(hmac.compare_digest(obj['seal'],hmac.new(self.key,canonical(obj['body']),'sha256').hexdigest()))
        need(obj['body']['inventory_sha256']==self.reply('AUDIT_PRE')['inventory_sha256'])
        need(obj['body']['audit_reply_sha256']==digest(self.root/'AUDIT_PRE.reply.json'))

    def mutation_gate(self,slot):
        self.reviewed()
        ready=self.reply('AUDIT_READY');fresh(ready['observed_at']);fresh(self.reply('NAMESPACE_READY')['observed_at'])
        for s0 in ('REST_CONFIG_PRE','STORAGE_CONFIG_PRE'):fresh(self.reply(s0)['accepted_at'])
        expected={'APPLY_DENY':('AUDIT_READY',0),'APPLY_RPC':('AUDIT_DENY',1),'BUCKET_CREATE':('AUDIT_RPC',2)}[slot]
        current=self.reply(expected[0]);need(current['stage']==expected[1]);fresh(current['observed_at'])

    def request(self,slot):
        need(slot in SLOTS and not (self.root/(slot+'.reserved.json')).exists())
        if slot not in POST:
            need(not (self.root/'unknown.json').exists())
            for previous in SLOTS[:SLOTS.index(slot)]:self.reply(previous)
        if slot=='REST_CONFIG_PRE':self.reviewed()
        if slot in MUTATIONS:self.mutation_gate(slot)
        req={'slot':slot,'run_id':self.p['planned_run_id']}
        if slot.startswith('PROJECT'):req.update(tool='get_project',arguments={'id':s.PROJECT['id']})
        elif slot.startswith('NAMESPACE'):req.update(tool='execute_sql',arguments={'project_id':s.PROJECT['id'],'query':NS_SQL.read_bytes().decode('utf-8')})
        elif slot.startswith('AUDIT'):req.update(tool='execute_sql',arguments={'project_id':s.PROJECT['id'],'query':AUDIT_SQL.read_bytes().decode('utf-8')})
        elif slot.startswith('APPLY'):
            i=0 if slot=='APPLY_DENY' else 1
            req.update(tool='apply_migration',arguments={'project_id':s.PROJECT['id'],'name':MIGRATIONS[i],'query':(ROOT/SQL_FILES[i]).read_bytes().decode('utf-8')})
        else:
            method,host,path=wire.ROUTES[slot]
            req.update(tool='private_https_worker',arguments={'method':method,'host':host,'path':path,'body':wire.BUCKET if slot=='BUCKET_CREATE' else None})
        write(self.root/(slot+'.reserved.json'),req)
        write(self.root/(slot+'.dispatched.json'),{'slot':slot,'request_sha256':fp(req)})
        return req

    def namespace(self,row,slot):
        need(type(row) is dict and set(row)=={'sdk_read_metadata','aliases_match','media_absent'} and row['aliases_match'] is True)
        meta={'evidence_kind':'MCP_READONLY_M3_SDK_READ_METADATA','stage':'post' if slot=='NAMESPACE_POST' else 'pre',
              'project':s.PROJECT,'database':deepcopy(row['sdk_read_metadata'])}
        if slot=='NAMESPACE_POST':
            audit=self.reply('AUDIT_POST');n=min(audit['stage'],2)
            need(row['media_absent'] is (n==0))
            migrations=meta['database']['base']['migrations'];removed=[x for x in migrations if x['name'] in MIGRATIONS]
            need(len(removed)==n and {x['name'] for x in removed}==set(MIGRATIONS[:n]))
            need(meta['database']['base']['storage_bucket_count']==int(audit['bucket_present']))
            meta['database']['base']['migrations']=[x for x in migrations if x['name'] not in MIGRATIONS]
            meta['database']['base']['storage_bucket_count']=0
        else:need(row['media_absent'] is True)
        old=frozen_reader();old.metadata(meta,meta['stage'])
        stable=s.sha(old.stable(meta).encode())
        need(stable==self.p['SR2_namespace_stable_sha256'])
        return {'observed_at':meta['database']['observed_at'],'namespace_sha256':stable,'rows':34}

    def accept(self,slot,raw):
        try:
            need(slot in SLOTS and (self.root/(slot+'.dispatched.json')).exists() and not (self.root/(slot+'.reply.json')).exists())
            need(len(canonical(raw))<=2097152 and not (type(raw) is dict and raw.get('isError') is True))
            # Same supported MCP JSON wrappers as the frozen operator; never eval.
            old=frozen_reader();value=old.c.unwrap(raw)
            if slot.startswith('PROJECT'):
                need(type(value) is dict and {k:value[k] for k in s.PROJECT}==s.PROJECT);summary={'project':s.PROJECT}
            elif slot.startswith('NAMESPACE'):
                need(type(value) is list and len(value)==1);summary=self.namespace(value[0],slot)
            elif slot.startswith('AUDIT'):
                need(type(value) is list and len(value)==1 and set(value[0])=={'d1_audit'})
                summary=audit_summary(value[0]['d1_audit'],read(BLUEPRINT))
                expected={'AUDIT_PRE':0,'AUDIT_READY':0,'AUDIT_DENY':1,'AUDIT_RPC':2}.get(slot)
                if expected is not None:need(summary['stage']==expected)
                if slot!='AUDIT_PRE':
                    baseline=self.reply('AUDIT_PRE')
                    need(summary['inventory_sha256']==baseline['inventory_sha256'] and summary['invariant_sha256']==baseline['invariant_sha256'])
            elif slot.startswith('APPLY'):
                need(type(value) is dict and value.get('success') is True)
                i=0 if slot=='APPLY_DENY' else 1;summary={'success':True,'source_sha256':digest(ROOT/SQL_FILES[i]),'migration_name':MIGRATIONS[i]}
            else:
                # HTTP worker already strips credentials and unknown config fields.
                summary=value;validate_http(slot,summary)
                if slot=='BUCKET_PRE':need(summary=={'status':404,'bucket':None})
                if slot.endswith('POST') and slot.startswith(('REST_','STORAGE_')):
                    need({k:v for k,v in summary.items() if k!='accepted_at'}=={k:v for k,v in self.reply(slot.replace('_POST','_PRE')).items() if k!='accepted_at'})
            summary={**summary,'accepted_at':now().isoformat()}
            body={'slot':slot,'run_id':self.p['planned_run_id'],'claim_sha256':digest(self.root/'claim.json'),
                  'request_sha256':fp(read(self.root/(slot+'.reserved.json'))),'raw_reply_sha256':fp(raw),'summary':summary}
            write(self.root/(slot+'.reply.json'),{'body':body,'seal':hmac.new(self.key,canonical(body),'sha256').hexdigest()})
            return summary
        except Exception:
            try:write(self.root/'unknown.json',{'slot':slot,'status':'UNKNOWN_OR_REJECTED_NO_RETRY'})
            except Exception:pass
            raise s.Stop() from None

    def finalize(self):
        need(not (self.root/'unknown.json').exists())
        replies={slot:self.reply(slot) for slot in SLOTS}
        need(replies['AUDIT_POST']['stage']==3 and replies['NAMESPACE_POST']['rows']==34)
        need(stamp(replies['AUDIT_POST']['observed_at'])>stamp(replies['AUDIT_READY']['observed_at']))
        need(stamp(replies['NAMESPACE_POST']['observed_at'])>stamp(replies['NAMESPACE_READY']['observed_at']))
        need(replies['BUCKET_POST']['bucket']=={k:v for k,v in wire.BUCKET.items() if k!='type'})
        result={'kind':'NOURA_D1V2_SETTLED_RESULT','status':'PASS_DISABLED_INFRA_EMPTY_BUCKET',
                'run_id':self.p['planned_run_id'],'requests':20,'mutations':3,'Flutter_write_gate':False,'M3':'PARTIAL'}
        write(self.root/'finalized.json',result);return result


def private_keys(reader,interactive):
    need(interactive)
    with warnings.catch_warnings():
        warnings.simplefilter('error',getpass.GetPassWarning)
        keys={'management':reader('Existing Management PAT (hidden, read-only config scopes): '),
              'storage':reader('Existing DEV sb_secret_ Storage server key (hidden): ')}
    need(keys['management'].startswith('sbp_') and keys['storage'].startswith('sb_secret_'))
    need(all(0<len(v)<=4096 and not any(c.isspace() for c in v) for v in keys.values()))
    return keys


def validate_http(slot,value):
    need(slot in wire.ROUTES and type(value) is dict)
    if slot=='BUCKET_PRE':need(value=={'status':404,'bucket':None});return
    need(value.get('status')==200 and type(value['status']) is int)
    if slot.startswith('REST_CONFIG'):
        need(set(value)=={'status','schemas','extra_search_path','config_sha256'})
        need(wire.schemas(','.join(value['schemas']))==value['schemas'])
        if value['extra_search_path']:wire.schemas(','.join(value['extra_search_path']))
    elif slot.startswith('STORAGE_CONFIG'):
        need(set(value)=={'status','object_versioning','file_size_limit','migration_version','config_sha256'})
        need(value['object_versioning'] is True and type(value['file_size_limit']) is int and value['file_size_limit']>=5242880)
        need(type(value['migration_version']) is str and bool(value['migration_version']))
    elif slot=='BUCKET_CREATE':need(value=={'status':200,'name':'progress-private'});return
    else:
        need(value=={'status':200,'bucket':{k:v for k,v in wire.BUCKET.items() if k!='type'}})
        need(value['bucket']['public'] is False);return
    import re
    need(type(value['config_sha256']) is str and re.fullmatch('[0-9a-f]{64}',value['config_sha256']))


def worker(p):
    permit(p);b=Broker.open(p);b.reviewed()
    write(b.root/'worker-input-intent.json',{'kind':'ONE_USE_HIDDEN_SERVER_KEYS'})
    keys=private_keys(getpass.getpass,sys.stdin.isatty());transport=wire.Wire(keys);keys.clear()
    try:
        with socket.socket() as listener:
            listener.bind(('127.0.0.1',0));listener.listen(1);listener.settimeout(3600)
            write(b.root/'worker-endpoint.json',{'port':listener.getsockname()[1]})
            print('D1 private worker ready. Keys stay in RAM. No automatic requests/retries.',flush=True)
            for _ in range(8):
                conn,peer=listener.accept()
                with conn:
                    conn.settimeout(15);msg=s.receive_frame(conn);body=msg['body']
                    need(peer[0]=='127.0.0.1' and s.peer_pid(peer[1],listener.getsockname()[1])==body['pid'])
                    need(hmac.compare_digest(msg['seal'],hmac.new(b.key,canonical(body),'sha256').hexdigest()))
                    slot=body['slot'];need(slot in wire.ROUTES and body['run_id']==p['planned_run_id'])
                    need(body['request_sha256']==fp(read(b.root/(slot+'.reserved.json'))))
                    need(body['request_sha256']==read(b.root/(slot+'.dispatched.json'))['request_sha256'])
                    permit(p,postflight=slot in POST)
                    if slot=='BUCKET_CREATE':b.mutation_gate(slot)
                    try:summary=transport.dispatch(slot);response={'slot':slot,'summary':summary}
                    except Exception:response={'slot':slot,'error':'HTTPS_UNKNOWN_OR_REJECTED_NO_RETRY'}
                    s.send_frame(conn,{'body':response,'seal':hmac.new(b.key,canonical(response),'sha256').hexdigest()})
    finally:transport.clear()


def http_slot(p,slot):
    b=Broker.open(p,postflight=slot in POST);req=b.request(slot)
    try:
        endpoint=read(b.root/'worker-endpoint.json');body={'slot':slot,'pid':os.getpid(),'run_id':p['planned_run_id'],'request_sha256':fp(req)}
        with socket.create_connection(('127.0.0.1',endpoint['port']),timeout=15) as conn:
            conn.settimeout(45);s.send_frame(conn,{'body':body,'seal':hmac.new(b.key,canonical(body),'sha256').hexdigest()});response=s.receive_frame(conn)
        need(hmac.compare_digest(response['seal'],hmac.new(b.key,canonical(response['body']),'sha256').hexdigest()))
        need(response['body']['slot']==slot and 'summary' in response['body'])
        return b.accept(slot,response['body']['summary'])
    except Exception:
        try:write(b.root/'unknown.json',{'slot':slot,'status':'HTTPS_OUTCOME_UNKNOWN_NO_RETRY'})
        except Exception:pass
        raise s.Stop() from None


def main(argv=None):
    class Quiet(argparse.ArgumentParser):
        def error(self,_):self.exit(2,'D1_INPUT_REJECTED_REDACTED\n')
    parser=Quiet();m=parser.add_mutually_exclusive_group()
    for flag in ('check','plan','begin','secret-worker','review-audit','finalize'):m.add_argument('--'+flag,action='store_true')
    m.add_argument('--request',choices=[x for x in SLOTS if x not in wire.ROUTES]);m.add_argument('--accept',choices=[x for x in SLOTS if x not in wire.ROUTES]);m.add_argument('--http',choices=list(wire.ROUTES));a=parser.parse_args(argv)
    try:
        p=check_package()
        if a.begin:result={'status':'CLAIMED_DO_NOT_RETRY','run_id':Broker.create(p).p['planned_run_id']}
        elif a.secret_worker:worker(p);result={'status':'WORKER_CLOSED_NO_SECRET_PERSISTED'}
        elif a.http:result=http_slot(p,a.http)
        elif a.request:result=Broker.open(p,postflight=a.request in POST).request(a.request)
        elif a.accept:
            permit(p,postflight=a.accept in POST);raw=sys.stdin.buffer.read(2097153);need(len(raw)<=2097152)
            result=Broker.open(p,postflight=a.accept in POST).accept(a.accept,s.decode(raw))
        elif a.review_audit:
            permit(p);raw=sys.stdin.buffer.read(2097153);need(len(raw)<=2097152)
            Broker.open(p).review(s.decode(raw));result={'status':'LOCAL_AUDIT_REVIEW_RECORDED'}
        elif a.finalize:result=Broker.open(p,postflight=True).finalize()
        else:result={'status':'D1_SOURCE_CHECK_PASS','requests_max':20,'mutations_max':3,'owner_start_approved':False,'Auth':0,'Flutter_write_gate':False}
        print(s.canonical(result).decode());return 0
    except Exception:
        print('D1_STOP_REDACTED_PRESERVE_EVIDENCE_NO_RETRY',file=sys.stderr);return 2


if __name__=='__main__':raise SystemExit(main())
