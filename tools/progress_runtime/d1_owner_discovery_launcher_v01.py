"""Prepared 3-request MCP operator. Default is local source check only.
No remote client, Auth, keys, SQL execution or privilege-changing path exists.
Codex dispatches the exact reserved MCP envelope after separate owner start.
"""
import argparse
from datetime import timedelta
import hmac
import os
from pathlib import Path
import subprocess
import sys

import d1_postflight_offline_v03 as observer

old=observer.old;s=old.s
ROOT=old.ROOT
PACKAGE=ROOT/'docs/m3/PROGRESS_M3_D1_OWNER_DISCOVERY_ACTIVATION_PACKAGE_20261208.json'
PROPOSAL=ROOT/'docs/m3/PROGRESS_M3_D1_OWNER_DISCOVERY_PROPOSAL_20261208.json'
QUERY=ROOT/'tools/progress_runtime/d1_owner_capability_v03.READONLY.sql'
SLOTS=('OWNER_PROJECT_PRE','OWNER_CAPABILITY','OWNER_PROJECT_POST')
INPUTS={'tools/progress_runtime/d1_owner_discovery_launcher_v01.py',
 'tools/progress_runtime/test_d1_owner_discovery_launcher_v01.py',
 'docs/m3/PROGRESS_M3_D1_OWNER_DISCOVERY_ACTIVATION_REVIEW_PACKET_20261208.txt'}
BUDGET={'total':3,'readonly':3,'Auth':0,'SQL_apply':0,'Storage_HTTP':0,'fixtures':0,'retry':0}
need=old.need;read=old.read;write=old.write;fp=old.fp;digest=old.digest;canonical=old.canonical
now=s.now;stamp=s.stamp


def check_package():
    observer.check_sources();p=read(PACKAGE);proposal=read(PROPOSAL)
    need(p['kind']=='NOURA_D1_OWNER_DISCOVERY_PREPARED_V1' and p['status']=='PREPARED_PENDING_OWNER_START')
    need(p['owner_start_approved'] is False and p['Flutter_write_gate'] is False)
    need(p['planned_run_id']==proposal['planned_run_id'] and str(s.uuid.UUID(p['planned_run_id']))==p['planned_run_id'])
    need(p['target']==s.PROJECT and p['slots']==list(SLOTS) and p['request_budget']==BUDGET)
    need(set(p['source_sha256'])==INPUTS and len(p['protected_source_sha256'])==684)
    need(INPUTS.isdisjoint(p['protected_source_sha256']))
    for rel,h in {**p['protected_source_sha256'],**p['source_sha256']}.items():
        path=(ROOT/rel).resolve();need(path.is_relative_to(ROOT.resolve()) and digest(path)==h)
    for path,h in p['protected_external_sha256'].items():need(digest(path)==h)
    need(p['query_sha256']==proposal['query_sha256']==digest(QUERY) and p['proposal_sha256']==digest(PROPOSAL))
    need(subprocess.check_output(['git','branch','--show-current'],cwd=s.frozen.ORIGIN).strip()==b'feat/ai-workflow-v2')
    need(subprocess.check_output(['git','rev-parse','HEAD'],cwd=s.frozen.ORIGIN).strip()==b'baa327057527ba9c3648e0a270e02e3f05b132f7')
    need(not subprocess.check_output(['git','diff','--cached','--name-only'],cwd=s.frozen.ORIGIN).strip())
    return p


def root_for(p):return Path(os.environ['LOCALAPPDATA'])/'NouraAI/validation/m3-owner-discovery-v1'/p['planned_run_id']


def permit_path(p):return Path(os.environ['LOCALAPPDATA'])/'NouraAI/validation/m3-owner-discovery-v1-authorizations'/(p['planned_run_id']+'.json')


def permit(p,postflight=False):
    a=read(permit_path(p))
    need(set(a)=={'kind','run_id','package_sha256','owner_start_approved','owner_statement','scope','issued_at','expires_at'})
    need(a['kind']=='NOURA_OWNER_DISCOVERY_FRESH_START_V1' and a['scope']=='READONLY_POLICY_CAPABILITY_DISCOVERY_ONLY'
         and a['owner_start_approved'] is True and a['run_id']==p['planned_run_id']
         and a['package_sha256']==digest(PACKAGE) and type(a['owner_statement']) is str and bool(a['owner_statement'].strip()))
    start,end=stamp(a['issued_at']),stamp(a['expires_at'])
    need(start<=now() and timedelta(0)<end-start<=timedelta(minutes=30) and (postflight or now()<end))
    return a


def fresh(value):need(-timedelta(seconds=30)<=now()-stamp(value)<=timedelta(minutes=5))


def bounded_string(value,limit=256):need(type(value) is str and 0<len(value)<=limit)


def capability_summary(raw):
    need(type(raw) is dict and set(raw)=={'observed_at','current_user','session_user','database','server_version','role','settings','policy_grants','supautils_version','targets'})
    fresh(raw['observed_at']);need(raw['current_user']=='postgres')
    for key in ('session_user','database','server_version'):bounded_string(raw[key])
    role=raw['role'];need(type(role) is dict and set(role)=={'name','super','bypass','inherit'} and role['name']=='postgres')
    need(all(type(role[k]) is bool for k in ('super','bypass','inherit')))
    for key in ('policy_grants','supautils_version'):need(raw[key] is None or type(raw[key]) is str)
    need(type(raw['settings']) is list and len(raw['settings'])<=5)
    allow={'shared_preload_libraries','session_preload_libraries','local_preload_libraries','supautils.version','supautils.policy_grants'}
    seen=set()
    for setting in raw['settings']:
        need(type(setting) is dict and set(setting)=={'name','setting','context','source','pending_restart'})
        name=setting['name'];need(name in allow and name not in seen);seen.add(name)
        need(type(setting['setting']) is str and type(setting['pending_restart']) is bool)
        bounded_string(setting['context']);bounded_string(setting['source'])
    need(type(raw['targets']) is list and len(raw['targets'])<=2);names=set();targets=[]
    for target in raw['targets']:
        need(type(target) is dict and set(target)=={'schema','name','owner','rls','force_rls','owner_usage','owner_member','client_owner_membership'})
        name=target['name'];need(target['schema']=='storage' and name in ('objects','buckets') and name not in names);names.add(name)
        bounded_string(target['owner'])
        need(all(type(target[k]) is bool for k in ('rls','force_rls','owner_usage','owner_member')))
        clients=target['client_owner_membership'];need(type(clients) is list and len(clients)==len(set(clients)) and set(clients)<={'anon','authenticated'})
        targets.append(dict(target))
    classified=observer.policy_capability_observation(raw)
    return {'observed_at':raw['observed_at'],'current_user':'postgres','session_user':raw['session_user'],
      'database':raw['database'],'server_version':raw['server_version'],'role':role,'targets':targets,
      'settings_metadata':[{'name':x['name'],'context':x['context'],'source':x['source'],'pending_restart':x['pending_restart']} for x in raw['settings']],
      'settings_sha256':fp(raw['settings']),'capability':classified,
      'mutation_permitted':False,'deployment_pass':False,'Flutter_write_gate':False}


class Broker:
    def __init__(self,root,p,key):self.root,self.p,self.key=Path(root),p,key

    @classmethod
    def create(cls,p):
        permit(p);root=root_for(p);root.mkdir(parents=True,exist_ok=False)
        key=s.secrets.token_bytes(32)
        write(root/'claim.json',{'kind':'OWNER_DISCOVERY_ONE_SHOT','run_id':p['planned_run_id'],'package_sha256':digest(PACKAGE),
          'authorization_sha256':digest(permit_path(p)),'nonce':s.secrets.token_hex(32)})
        with (root/'seal.dpapi').open('xb') as out:out.write(s.dpapi(key,True));out.flush();os.fsync(out.fileno())
        return cls(root,p,key)

    @classmethod
    def open(cls,p,postflight=False):
        permit(p,postflight);root=root_for(p);claim=read(root/'claim.json')
        need(claim['kind']=='OWNER_DISCOVERY_ONE_SHOT' and claim['run_id']==p['planned_run_id'] and claim['package_sha256']==digest(PACKAGE)
             and claim['authorization_sha256']==digest(permit_path(p)))
        return cls(root,p,s.dpapi((root/'seal.dpapi').read_bytes(),False))

    def seal(self,body):return {'body':body,'seal':hmac.new(self.key,canonical(body),'sha256').hexdigest()}

    def request_hash(self,slot):
        req=read(self.root/(slot+'.reserved.json'));dispatched=read(self.root/(slot+'.dispatched.json'))
        need(req['slot']==slot and req['run_id']==self.p['planned_run_id'] and req['package_sha256']==digest(PACKAGE))
        expected={'project_id':s.PROJECT['id'],'query':QUERY.read_bytes().decode('utf8')} if slot=='OWNER_CAPABILITY' else {'id':s.PROJECT['id']}
        need(req['tool']==('execute_sql' if slot=='OWNER_CAPABILITY' else 'get_project') and req['arguments']==expected)
        value=fp(req);need(dispatched=={'slot':slot,'request_sha256':value})
        return value

    def reply(self,slot):
        obj=read(self.root/(slot+'.reply.json'));body=obj['body']
        need(hmac.compare_digest(obj['seal'],hmac.new(self.key,canonical(body),'sha256').hexdigest()))
        need(body['slot']==slot and body['run_id']==self.p['planned_run_id'] and body['package_sha256']==digest(PACKAGE)
             and body['claim_sha256']==digest(self.root/'claim.json') and body['request_sha256']==self.request_hash(slot))
        return body

    def request(self,slot):
        need(slot in SLOTS and not (self.root/'assessment.json').exists() and not (self.root/(slot+'.reserved.json')).exists())
        if slot=='OWNER_PROJECT_POST':need((self.root/'OWNER_PROJECT_PRE.dispatched.json').exists())
        else:
            need(not (self.root/'unknown.json').exists())
            need(not (self.root/'OWNER_PROJECT_POST.dispatched.json').exists())
            for earlier in SLOTS[:SLOTS.index(slot)]:self.reply(earlier)
        req={'slot':slot,'run_id':self.p['planned_run_id'],'package_sha256':digest(PACKAGE),'reserved_at':now().isoformat()}
        if slot=='OWNER_CAPABILITY':req.update(tool='execute_sql',arguments={'project_id':s.PROJECT['id'],'query':QUERY.read_bytes().decode('utf8')})
        else:req.update(tool='get_project',arguments={'id':s.PROJECT['id']})
        write(self.root/(slot+'.reserved.json'),req)
        write(self.root/(slot+'.dispatched.json'),{'slot':slot,'request_sha256':fp(req)})
        return req

    def reject(self,slot,raw_hash=None,*,input_sha256=None,input_truncated=False):
        need(not (self.root/'assessment.json').exists())
        need(slot in SLOTS and (self.root/(slot+'.dispatched.json')).exists())
        body={'slot':slot,'run_id':self.p['planned_run_id'],'package_sha256':digest(PACKAGE),
          'request_sha256':self.request_hash(slot),'raw_reply_sha256':raw_hash,
          'input_sha256':input_sha256,'input_hash_basis':('FIRST_65537_BYTES' if input_truncated else 'COMPLETE_INVALID_JSON_BYTES') if input_sha256 else None,
          'status':'UNKNOWN_OR_REJECTED_NO_RETRY','recorded_at':now().isoformat()}
        try:write(self.root/(slot+'.rejected.json'),self.seal(body))
        except FileExistsError:pass
        try:write(self.root/'unknown.json',{'slot':slot,'status':'UNKNOWN_OR_REJECTED_NO_RETRY'})
        except FileExistsError:pass

    def accept(self,slot,raw):
        raw_hash=fp(raw)
        try:
            need(slot in SLOTS and not (self.root/'assessment.json').exists())
            self.request_hash(slot)
            need(not (self.root/(slot+'.reply.json')).exists() and not (self.root/(slot+'.rejected.json')).exists())
            need(len(canonical(raw))<=65536 and not (type(raw) is dict and raw.get('isError') is True))
            value=old.frozen_reader().c.unwrap(raw)
            if slot=='OWNER_CAPABILITY':
                need(type(value) is list and len(value)==1 and set(value[0])=={'d1_owner_capability'})
                summary=capability_summary(value[0]['d1_owner_capability'])
            else:
                need(type(value) is dict and {k:value[k] for k in s.PROJECT}==s.PROJECT)
                summary={'project':s.PROJECT,'mutation_permitted':False,'deployment_pass':False}
            body={'slot':slot,'run_id':self.p['planned_run_id'],'package_sha256':digest(PACKAGE),
              'claim_sha256':digest(self.root/'claim.json'),'request_sha256':self.request_hash(slot),
              'raw_reply_sha256':raw_hash,'accepted_at':now().isoformat(),'summary':summary}
            write(self.root/(slot+'.reply.json'),self.seal(body));return summary
        except Exception:
            try:self.reject(slot,raw_hash)
            except Exception:pass
            raise s.Stop() from None

    def finalize(self):
        need(not (self.root/'assessment.json').exists())
        need((self.root/'OWNER_PROJECT_POST.dispatched.json').exists())
        need(any((self.root/('OWNER_PROJECT_POST.'+suffix+'.json')).exists() for suffix in ('reply','rejected')))
        dispatched=[slot for slot in SLOTS if (self.root/(slot+'.dispatched.json')).exists()]
        for slot in dispatched:self.request_hash(slot)
        replies={};rejected=[]
        for slot in dispatched:
            if (self.root/(slot+'.reply.json')).exists():replies[slot]=self.reply(slot)
            if (self.root/(slot+'.rejected.json')).exists():
                obj=read(self.root/(slot+'.rejected.json'));body=obj['body']
                need(hmac.compare_digest(obj['seal'],hmac.new(self.key,canonical(body),'sha256').hexdigest()))
                need(body['slot']==slot and body['run_id']==self.p['planned_run_id'] and body['package_sha256']==digest(PACKAGE) and body['request_sha256']==self.request_hash(slot))
                rejected.append(slot)
        complete=len(replies)==3 and not rejected and not (self.root/'unknown.json').exists()
        if complete:
            need(stamp(replies[SLOTS[0]]['accepted_at'])<=stamp(replies[SLOTS[1]]['accepted_at'])<=stamp(replies[SLOTS[2]]['accepted_at']))
        result={'kind':'NOURA_OWNER_DISCOVERY_ASSESSMENT_V1','status':'DISCOVERY_COMPLETE_DECLARATIONS_ONLY' if complete else 'DISCOVERY_STOPPED_OR_UNRESOLVED',
          'run_id':self.p['planned_run_id'],'package_sha256':digest(PACKAGE),'claim_sha256':digest(self.root/'claim.json'),
          'requests':len(dispatched),'request_slots':dispatched,'rejected_slots':rejected,
          'accepted_reply_sha256':{slot:digest(self.root/(slot+'.reply.json')) for slot in replies},
          'capability':replies.get('OWNER_CAPABILITY',{}).get('summary',{}).get('capability'),
          'Auth':0,'SQL_apply':0,'Storage_HTTP':0,'fixture':0,'retry':0,
          'mutation_permitted':False,'deployment_pass':False,'Flutter_write_gate':False,'M3':'PARTIAL'}
        write(self.root/'assessment.json',result);write(self.root/'assessment.sealed.json',self.seal(result));return result


def main(argv=None):
    class Quiet(argparse.ArgumentParser):
        def error(self,_):self.exit(2,'OWNER_DISCOVERY_INPUT_REJECTED_REDACTED\n')
    parser=Quiet();mode=parser.add_mutually_exclusive_group()
    for flag in ('check','plan','begin','finalize'):mode.add_argument('--'+flag,action='store_true')
    mode.add_argument('--request',choices=SLOTS);mode.add_argument('--accept',choices=SLOTS);mode.add_argument('--record-unknown',choices=SLOTS)
    a=parser.parse_args(argv)
    try:
        p=check_package()
        if a.begin:result={'status':'CLAIMED_DO_NOT_RETRY','run_id':Broker.create(p).p['planned_run_id']}
        elif a.request:result=Broker.open(p,postflight=a.request=='OWNER_PROJECT_POST').request(a.request)
        elif a.accept:
            b=Broker.open(p,postflight=True);data=sys.stdin.buffer.read(65537)
            try:need(len(data)<=65536);raw=s.decode(data)
            except Exception:b.reject(a.accept,input_sha256=s.sha(data),input_truncated=len(data)>65536);raise s.Stop() from None
            result=b.accept(a.accept,raw)
        elif a.record_unknown:
            Broker.open(p,postflight=True).reject(a.record_unknown);result={'status':'RECORDED_UNKNOWN_NO_RETRY'}
        elif a.finalize:result=Broker.open(p,postflight=True).finalize()
        else:result={'status':'OWNER_DISCOVERY_SOURCE_CHECK_PASS','requests_max':3,'owner_start_approved':False,'live_requests':0,'mutation_permitted':False}
        print(canonical(result).decode());return 0
    except Exception:
        print('OWNER_DISCOVERY_STOP_REDACTED_PRESERVE_NO_RETRY',file=sys.stderr);return 2


if __name__=='__main__':raise SystemExit(main())
