"""Versioned D1 operator integrating v04 declaration + failure observations.
Default local-only. No shipped owner authorization or current DEV execution.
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

import d1_policy_guard_offline_v04 as policy
import d1_https_v07_retry1 as wire
import d1_https_diagnostic_offline_v01 as diagnostic_baseline
import d1_https_diagnostic_v03 as diagnostic
import d1_deployment_v03_retry1 as predecessor
import d1_replan_source_v03 as baseline
import d1_readonly_operating_v07_retry1 as operating

old=policy.old;s=old.s;ROOT=old.ROOT
PACKAGE=ROOT/'docs/m3/PROGRESS_M3_D1_V07_RETRY1_PREPARED_PACKAGE_20261209.json'
AUDIT_SQL=ROOT/'tools/progress_runtime/d1_readonly_audit_v01.READONLY.sql'
NS_SQL=ROOT/'tools/progress_runtime/d1_readonly_namespace_v01.READONLY.sql';BLUEPRINT=old.BLUEPRINT
SLOTS=old.SLOTS;POST=tuple(x for x in SLOTS if x in old.POST);MUTATIONS=old.MUTATIONS;SQL_FILES=old.SQL_FILES
MIGRATIONS=('noura_m3_d1_v03_storage_deny_20261208','noura_m3_d1_v03_media_grants_20261208')
MANIFEST=ROOT/'docs/m3/PROGRESS_M3_D1_V07_RETRY1_OPERATIONS_MANIFEST_20261209.json'
INPUTS=operating.INPUTS
need=old.need;read=old.read;write=old.write;fp=old.fp;digest=old.digest;canonical=old.canonical
now=s.now;stamp=s.stamp;fresh=old.fresh
private_keys=old.private_keys;validate_http=old.validate_http


_sources = None
_prepared_package = None


def check_package():
    global _sources,_prepared_package
    from d1_source_pass_offline_v01 import VerifiedSources
    if _sources is None:
        guard,p=VerifiedSources.compile(lambda:operating.initial_check(sys.modules[__name__]))
        _prepared_package=deepcopy(p);_sources=guard
    else:_sources.verify()
    return deepcopy(_prepared_package)


def root_for(p):return Path(os.environ['LOCALAPPDATA'])/'NouraAI/validation/m3-d1-v07-retry1'/p['planned_run_id']


def permit_path(p):return Path(os.environ['LOCALAPPDATA'])/'NouraAI/validation/m3-d1-v07-retry1-authorizations'/(p['planned_run_id']+'.json')


def permit(p,postflight=False):
    import d1_private_input_v04_retry1 as bridge
    return bridge.execution_permit(p,postflight=postflight)


def require_input_binding(b):
    if b._http_source!='FIXED_TLS':
        need(b.key==b'SYNTHETIC_D1V03_LOCAL_SEAL_ONLY___' and b.root.resolve()!=root_for(b.p).resolve())
        return
    import d1_private_input_v04_retry1 as bridge
    bridge.require_binding(b)


def audit_observation(value):
    return operating.audit(value,read(BLUEPRINT))


def observation_ready(summary,stage):
    return operating.observation_ready(summary,stage,fresh)


class Broker:
    def __init__(self,root,p,key,*,_test_source=None):
        self.root,self.p,self.key=Path(root),p,key;self._http_source='FIXED_TLS'
        if _test_source is not None:
            need(key==b'SYNTHETIC_D1V03_LOCAL_SEAL_ONLY___' and self.root.resolve()!=root_for(p).resolve())
            need(_test_source in ('SIMULATED','NUMERIC_LOOPBACK'));self._http_source=_test_source

    @classmethod
    def create(cls,p):
        permit(p);root=root_for(p);root.mkdir(parents=True,exist_ok=False);key=s.secrets.token_bytes(32)
        write(root/'claim.json',{'kind':'NOURA_D1V07R1_ONE_SHOT','run_id':p['planned_run_id'],'package_sha256':digest(PACKAGE),'authorization_sha256':digest(permit_path(p)),'nonce':s.secrets.token_hex(32)})
        with (root/'seal.dpapi').open('xb') as out:out.write(s.dpapi(key,True));out.flush();os.fsync(out.fileno())
        return cls(root,p,key)

    @classmethod
    def open(cls,p,postflight=False):
        permit(p,postflight);root=root_for(p);claim=read(root/'claim.json')
        need(claim['kind']=='NOURA_D1V07R1_ONE_SHOT' and claim['run_id']==p['planned_run_id'] and claim['package_sha256']==digest(PACKAGE)
          and claim['authorization_sha256']==digest(permit_path(p)))
        return cls(root,p,s.dpapi((root/'seal.dpapi').read_bytes(),False))

    def seal(self,body):return {'body':body,'seal':hmac.new(self.key,canonical(body),'sha256').hexdigest()}

    def http_context(self,slot):
        need(slot in wire.ROUTES)
        request_hash=self.request_hash(slot)
        return {'slot':slot,'run_id':self.p['planned_run_id'],'package_sha256':digest(PACKAGE),
            'claim_sha256':digest(self.root/'claim.json'),'request_sha256':request_hash,
            'request_nonce':read(self.root/(slot+'.reserved.json'))['nonce']}

    def make_http_outcome(self,slot,result):
        diagnostic.validate_result(slot,result,self._http_source)
        return self.seal({'kind':'D1V07R1_HTTP_OUTCOME',**self.http_context(slot),
            'observed_at':now().isoformat(),'result':result})

    def verify_http_request(self,msg,peer_pid):
        need(type(msg) is dict and set(msg)=={'body','seal'} and type(msg['body']) is dict)
        body=msg['body'];need(type(body.get('pid')) is int and body['pid']==peer_pid)
        need(type(msg['seal']) is str and hmac.compare_digest(msg['seal'],hmac.new(self.key,canonical(body),'sha256').hexdigest()))
        slot=body.get('slot');need(type(slot) is str and slot in wire.ROUTES)
        context=self.http_context(slot);need(set(body)==set(context)|{'pid'})
        need({k:body[k] for k in context}==context)
        return slot

    def _packet(self,slot,packet,*,freshness=False):
        need(type(packet) is dict and set(packet)=={'body','seal'})
        need(len(canonical(packet))<=131072)
        body=packet['body'];context=self.http_context(slot)
        need(type(body) is dict and set(body)=={'kind','observed_at','result'}|set(context))
        need(body['kind']=='D1V07R1_HTTP_OUTCOME' and {k:body[k] for k in context}==context)
        need(type(packet['seal']) is str and hmac.compare_digest(packet['seal'],hmac.new(self.key,canonical(body),'sha256').hexdigest()))
        stamp(body['observed_at'])
        if freshness:fresh(body['observed_at'])
        diagnostic.validate_result(slot,body['result'],self._http_source)
        return body

    def _sidecar(self,slot,suffix,body):
        write(self.root/(slot+suffix),self.seal({**self.http_context(slot),**body}))

    def channel_failure(self,slot):
        need(not (self.root/'assessment.json').exists())
        path=self.root/(slot+'.http-channel-failure.json')
        if not path.exists():
            self._sidecar(slot,'.http-channel-failure.json',{'kind':'D1V07R1_HTTP_CHANNEL_FAILURE',
                'code':'MISSING_OR_INVALID_OUTCOME_NO_RETRY'})
        self._evaluation(slot,'CHANNEL_MISSING_OR_INVALID')

    def _evaluation(self,slot,code):
        need(code in ('ACCEPTED','TRANSPORT_REJECTED','NO_PRE_BASELINE','PARITY_MISMATCH',
                     'LOCAL_VALIDATION_FAILED','CHANNEL_MISSING_OR_INVALID'))
        path=self.root/(slot+'.http-evaluation.json')
        if not path.exists():self._sidecar(slot,'.http-evaluation.json',{'kind':'D1V07R1_HTTP_EVALUATION','code':code})

    def _read_sidecar(self,slot,suffix,kind):
        value=read(self.root/(slot+suffix));context=self.http_context(slot)
        need(type(value) is dict and set(value)=={'body','seal'} and type(value['body']) is dict)
        body=value['body'];need(set(body)==set(context)|{'kind','code'})
        need(body['kind']==kind and {k:body[k] for k in context}==context)
        need(type(value['seal']) is str and hmac.compare_digest(value['seal'],hmac.new(self.key,canonical(body),'sha256').hexdigest()))
        return body['code']

    def http_record(self,slot):
        outcome=self.root/(slot+'.http-outcome.json');channel=self.root/(slot+'.http-channel-failure.json')
        need(outcome.exists()!=channel.exists())
        packet=read(outcome) if outcome.exists() else None
        if packet is not None:self._packet(slot,packet)
        else:need(self._read_sidecar(slot,'.http-channel-failure.json','D1V07R1_HTTP_CHANNEL_FAILURE')=='MISSING_OR_INVALID_OUTCOME_NO_RETRY')
        evaluation=None
        if (self.root/(slot+'.http-evaluation.json')).exists():
            evaluation=self._read_sidecar(slot,'.http-evaluation.json','D1V07R1_HTTP_EVALUATION')
            need(evaluation in ('ACCEPTED','TRANSPORT_REJECTED','NO_PRE_BASELINE','PARITY_MISMATCH',
                               'LOCAL_VALIDATION_FAILED','CHANNEL_MISSING_OR_INVALID'))
            if packet is None:need(evaluation=='CHANNEL_MISSING_OR_INVALID')
            elif evaluation=='ACCEPTED':need(packet['body']['result']['diagnostic']['accepted'] is True)
        return {'packet':packet,'evaluation':evaluation}

    def accept_http_outcome(self,slot,packet):
        need(not (self.root/'assessment.json').exists());self.http_context(slot)
        need(not any((self.root/(slot+suffix)).exists() for suffix in
            ('.http-outcome.json','.http-channel-failure.json','.reply.json','.rejected.json')))
        try:
            body=self._packet(slot,packet,freshness=True)
            write(self.root/(slot+'.http-outcome.json'),packet)
            result=body['result']
            if not result['diagnostic']['accepted']:
                self._evaluation(slot,'TRANSPORT_REJECTED');self.reject(slot);raise s.Stop()
            summary=result['summary']
            if slot.endswith('POST') and slot.startswith(('REST_','STORAGE_')):
                try:prior=self.reply(slot.replace('_POST','_PRE'))
                except Exception:
                    self._evaluation(slot,'NO_PRE_BASELINE')
                    self._sidecar(slot,'.observation.json',{'kind':'D1V07R1_HTTP_PARTIAL_OBSERVATION','code':'NO_PRE_BASELINE'})
                    self.stop(slot,'NO_PRE_BASELINE')
                    return {'observation_status':'OBSERVED_NO_PRE_BASELINE','summary':summary,'deployment_pass':False}
                if {k:v for k,v in prior.items() if k!='accepted_at'}!=summary:
                    self._evaluation(slot,'PARITY_MISMATCH');self.reject(slot);raise s.Stop()
            accepted=self.accept(slot,summary,_trusted_http=True)
            self._evaluation(slot,'ACCEPTED')
            return accepted
        except Exception:
            if (self.root/(slot+'.http-outcome.json')).exists():self._evaluation(slot,'LOCAL_VALIDATION_FAILED')
            try:self.reject(slot)
            except Exception:pass
            raise s.Stop() from None

    def reply(self,slot):
        obj=read(self.root/(slot+'.reply.json'));body=obj['body']
        need(hmac.compare_digest(obj['seal'],hmac.new(self.key,canonical(body),'sha256').hexdigest()))
        need(body['slot']==slot and body['run_id']==self.p['planned_run_id'] and body['package_sha256']==digest(PACKAGE)
          and body['claim_sha256']==digest(self.root/'claim.json') and body['request_sha256']==self.request_hash(slot))
        if slot in wire.ROUTES:
            record=self.http_record(slot);need(record['evaluation']=='ACCEPTED')
            need({k:v for k,v in body['summary'].items() if k!='accepted_at'}==record['packet']['body']['result']['summary'])
        return body['summary']

    def arguments(self,slot):
        if slot.startswith('PROJECT'):return 'get_project',{'id':s.PROJECT['id']}
        if slot.startswith('NAMESPACE'):return 'execute_sql',{'project_id':s.PROJECT['id'],'query':NS_SQL.read_bytes().decode('utf8')}
        if slot.startswith('AUDIT'):return 'execute_sql',{'project_id':s.PROJECT['id'],'query':AUDIT_SQL.read_bytes().decode('utf8')}
        if slot.startswith('APPLY'):
            i=0 if slot=='APPLY_DENY' else 1
            return 'apply_migration',operating.migration.migration_proposal(slot)['arguments']
        method,host,path=wire.ROUTES[slot]
        return 'private_https_worker',{'method':method,'host':host,'path':path,'body':wire.BUCKET if slot=='BUCKET_CREATE' else None}

    def request_hash(self,slot):
        need(slot in SLOTS);req=read(self.root/(slot+'.reserved.json'));tool,args=self.arguments(slot)
        need(req['slot']==slot and req['run_id']==self.p['planned_run_id'] and req['package_sha256']==digest(PACKAGE) and req['tool']==tool and req['arguments']==args)
        import re
        need(set(req)=={'slot','run_id','package_sha256','tool','arguments','nonce'} and type(req['nonce']) is str and re.fullmatch('[0-9a-f]{32}',req['nonce']))
        value=fp(req);need(read(self.root/(slot+'.dispatched.json'))=={'slot':slot,'request_sha256':value});return value

    def stopped(self):return (self.root/'stop.json').exists() or (self.root/'unknown.json').exists()

    def stop(self,slot,code):
        try:write(self.root/'stop.json',self.seal({'slot':slot,'code':code,'run_id':self.p['planned_run_id']}))
        except FileExistsError:pass

    def reject(self,slot,raw_hash=None,*,input_sha256=None,truncated=False):
        need(not (self.root/'assessment.json').exists())
        if slot in wire.ROUTES and not (self.root/(slot+'.http-outcome.json')).exists():self.channel_failure(slot)
        body={'slot':slot,'run_id':self.p['planned_run_id'],'request_sha256':self.request_hash(slot),
          'raw_reply_sha256':raw_hash,'input_sha256':input_sha256,'input_hash_basis':('FIRST_2097153_BYTES' if truncated else 'COMPLETE_INVALID_JSON_BYTES') if input_sha256 else None,'code':'UNKNOWN_OR_REJECTED_NO_RETRY'}
        try:write(self.root/(slot+'.rejected.json'),self.seal(body))
        except FileExistsError:pass
        try:write(self.root/'unknown.json',self.seal({'slot':slot,'code':'UNKNOWN_OR_REJECTED_NO_RETRY','run_id':self.p['planned_run_id']}))
        except FileExistsError:pass

    def usable(self,slot,stage):
        summary=self.reply(slot);need(observation_ready(summary,stage) and summary['baseline_invariants_match'] is True);return summary

    def review(self,value):
        need(not self.stopped());self.usable('AUDIT_PRE',0)
        old.Broker.review(self,value)

    def reviewed(self):old.Broker.reviewed(self)

    def mutation_gate(self,slot):
        require_input_binding(self)
        permit(self.p);need(read(__import__('d1_private_input_v04_retry1').grant_path(self.p))['guarded_runtime_permission_attempt_approved'] is True);need(not self.stopped() and not (self.root/'assessment.json').exists());self.reviewed()
        fresh(self.reply('NAMESPACE_READY')['observed_at']);self.usable('AUDIT_READY',0)
        for x in ('REST_CONFIG_PRE','STORAGE_CONFIG_PRE'):fresh(self.reply(x)['accepted_at'])
        source,stage={'APPLY_DENY':('AUDIT_READY',0),'APPLY_RPC':('AUDIT_DENY',1),'BUCKET_CREATE':('AUDIT_RPC',2)}[slot]
        self.usable(source,stage)

    def request(self,slot):
        if self._http_source=='FIXED_TLS':permit(self.p,postflight=slot in POST)
        if slot not in POST:require_input_binding(self)
        need(slot in SLOTS and not (self.root/'assessment.json').exists() and not (self.root/(slot+'.reserved.json')).exists())
        if slot in POST:
            need((self.root/'PROJECT_PRE.dispatched.json').exists())
            for earlier in POST[:POST.index(slot)]:
                need(any((self.root/(earlier+suffix)).exists() for suffix in ('.reply.json','.rejected.json','.observation.json')))
        else:
            need(not self.stopped() and not any((self.root/(x+'.dispatched.json')).exists() for x in POST))
            for earlier in SLOTS[:SLOTS.index(slot)]:self.reply(earlier)
        if slot=='REST_CONFIG_PRE':self.reviewed();self.usable('AUDIT_PRE',0)
        if slot in MUTATIONS:self.mutation_gate(slot)
        tool,args=self.arguments(slot);req={'slot':slot,'run_id':self.p['planned_run_id'],'package_sha256':digest(PACKAGE),'tool':tool,'arguments':args,'nonce':s.secrets.token_hex(16)}
        write(self.root/(slot+'.reserved.json'),req);write(self.root/(slot+'.dispatched.json'),{'slot':slot,'request_sha256':fp(req)});return req

    def namespace(self,row,slot):
        stage=0
        if slot=='NAMESPACE_POST':
            try:audit=self.reply('AUDIT_POST')
            except Exception:return {'interpreted':False,'code':'AUDIT_STAGE_UNAVAILABLE'}
            if not audit.get('interpreted'):
                return {'interpreted':False,'code':'AUDIT_STAGE_UNAVAILABLE'}
            stage=audit['stage']
        return operating.namespace(row,stage)

    def accept(self,slot,raw,*,_trusted_http=False):
        if self._http_source=='FIXED_TLS':permit(self.p,postflight=slot in POST)
        if slot in wire.ROUTES:
            need(_trusted_http and self.http_record(slot)['packet']['body']['result']['summary']==raw)
        raw_hash=fp(raw)
        try:
            need(slot in SLOTS and not (self.root/'assessment.json').exists());self.request_hash(slot)
            need(not (self.root/(slot+'.reply.json')).exists() and not (self.root/(slot+'.rejected.json')).exists())
            need(len(canonical(raw))<=2097152 and not (type(raw) is dict and raw.get('isError') is True))
            value=operating.recording.unwrap(raw);blocked=False
            if slot.startswith('PROJECT'):
                need(type(value) is dict and {k:value[k] for k in s.PROJECT}==s.PROJECT);summary={'project':s.PROJECT}
            elif slot.startswith('AUDIT'):
                need(type(value) is list and len(value)==1 and set(value[0])=={'d1_readonly_audit'})
                summary=audit_observation(value[0]['d1_readonly_audit'])
                expected={'AUDIT_PRE':0,'AUDIT_READY':0,'AUDIT_DENY':1,'AUDIT_RPC':2,'AUDIT_POST':3}.get(slot)
                summary['ready_for_planned_phase']=observation_ready(summary,expected)
                if slot!='AUDIT_PRE':
                    try:
                        prior=self.reply('AUDIT_PRE')
                        summary['baseline_invariants_match']=(summary.get('inventory_sha256')==prior.get('inventory_sha256') and summary.get('invariant_sha256')==prior.get('invariant_sha256')
                          and summary['capability_stable_sha256']==prior['capability_stable_sha256'])
                        summary['observation_status']='OBSERVED'
                    except Exception:
                        need(slot in POST)
                        summary['baseline_invariants_match']=False
                        summary['observation_status']='OBSERVED_NO_PRE_BASELINE'
                else:summary['baseline_invariants_match']=True
                blocked=not (summary['ready_for_planned_phase'] and summary['baseline_invariants_match'])
            elif slot.startswith('NAMESPACE'):
                need(type(value) is list and len(value)==1);need(set(value[0])=={'d1_readonly_namespace'});summary=self.namespace(value[0]['d1_readonly_namespace'],slot)
                if slot not in POST:
                    try:fresh(summary['observed_at'])
                    except Exception:blocked=True
                blocked=blocked or summary.get('interpreted') is not True
                if slot=='NAMESPACE_POST' and not (self.root/'NAMESPACE_PRE.reply.json').exists():
                    summary['observation_status']='OBSERVED_NO_PRE_BASELINE';blocked=True
            elif slot in ('APPLY_DENY','APPLY_RPC'):
                need(type(value) is dict and value.get('success') is True)
                i=0 if slot=='APPLY_DENY' else 1;summary={'success':True,'migration_name':MIGRATIONS[i],'source_sha256':digest(ROOT/SQL_FILES[i]),'guarded_arguments_sha256':fp(self.arguments(slot)[1])}
            else:
                summary=value;validate_http(slot,summary)
                if slot.endswith('POST') and slot.startswith(('REST_','STORAGE_')):
                    prior=self.reply(slot.replace('_POST','_PRE'));need({k:v for k,v in summary.items() if k!='accepted_at'}=={k:v for k,v in prior.items() if k!='accepted_at'})
            summary={**summary,'accepted_at':now().isoformat()}
            body={'slot':slot,'run_id':self.p['planned_run_id'],'package_sha256':digest(PACKAGE),'claim_sha256':digest(self.root/'claim.json'),
              'request_sha256':self.request_hash(slot),'raw_reply_sha256':raw_hash,
              'reply_hash_basis':'SANITIZED_HTTP_SUMMARY_CANONICAL' if slot in wire.ROUTES else 'MCP_ENVELOPE_CANONICAL','summary':summary}
            write(self.root/(slot+'.reply.json'),self.seal(body))
            if blocked:self.stop(slot,'OBSERVED_PRECONDITION_OR_BASELINE_FAILURE')
            return summary
        except Exception:
            try:self.reject(slot,raw_hash)
            except Exception:pass
            raise s.Stop() from None

    def finalize(self):
        need(not (self.root/'assessment.json').exists())
        need((self.root/'PROJECT_POST.dispatched.json').exists() and any((self.root/('PROJECT_POST.'+x+'.json')).exists() for x in ('reply','rejected')))
        http_records={}
        for slot in wire.ROUTES:
            if (self.root/(slot+'.dispatched.json')).exists():
                if not any((self.root/(slot+x)).exists() for x in ('.http-outcome.json','.http-channel-failure.json')):self.reject(slot)
                record=self.http_record(slot);http_records[slot]=record
                if record['evaluation'] is None:self.stop(slot,'HTTP_EVALUATION_INCOMPLETE')
                if (self.root/(slot+'.reply.json')).exists():need(record['evaluation']=='ACCEPTED')
        need((self.root/'PROJECT_POST.dispatched.json').exists() and any((self.root/('PROJECT_POST.'+x+'.json')).exists() for x in ('reply','rejected')))
        dispatched=[x for x in SLOTS if (self.root/(x+'.dispatched.json')).exists()]
        replies={x:self.reply(x) for x in dispatched if (self.root/(x+'.reply.json')).exists()}
        for slot in dispatched:
            self.request_hash(slot)
            if (self.root/(slot+'.rejected.json')).exists():
                obj=read(self.root/(slot+'.rejected.json'));need(hmac.compare_digest(obj['seal'],hmac.new(self.key,canonical(obj['body']),'sha256').hexdigest()))
                need(obj['body']['request_sha256']==self.request_hash(slot))
        complete=len(replies)==20 and not self.stopped()
        if complete:
            self.reviewed()
            for name,stage in [('AUDIT_PRE',0),('AUDIT_READY',0),('AUDIT_DENY',1),('AUDIT_RPC',2),('AUDIT_POST',3)]:
                need(replies[name]['stage']==stage and replies[name]['ready_for_planned_phase'] and replies[name]['baseline_invariants_match'])
            for name in ('NAMESPACE_PRE','NAMESPACE_READY','NAMESPACE_POST'):
                need(replies[name]['interpreted'] and replies[name]['rows']==34 and replies[name]['namespace_sha256']==self.p['SR2_namespace_stable_sha256'])
            need(replies['AUDIT_POST']['stage']==3 and replies['AUDIT_POST']['ready_for_planned_phase'] and replies['AUDIT_POST']['baseline_invariants_match'])
            need(replies['NAMESPACE_POST']['interpreted'] and replies['NAMESPACE_POST']['rows']==34)
            need(stamp(replies['AUDIT_POST']['observed_at'])>stamp(replies['AUDIT_READY']['observed_at']))
            need(stamp(replies['NAMESPACE_POST']['observed_at'])>stamp(replies['NAMESPACE_READY']['observed_at']))
        result={'kind':'NOURA_D1V07R1_ASSESSMENT','status':'D1_DISABLED_INFRASTRUCTURE_VERIFIED' if complete else 'D1_STOPPED_OR_UNRESOLVED',
          'run_id':self.p['planned_run_id'],'package_sha256':digest(PACKAGE),'claim_sha256':digest(self.root/'claim.json'),
          'requests':len(dispatched),'request_slots':dispatched,'accepted_reply_sha256':{x:digest(self.root/(x+'.reply.json')) for x in replies},
          'mutations_dispatched':len(set(dispatched)&MUTATIONS),'deployment_pass':complete,'Flutter_write_gate':False,'M3':'PARTIAL','Auth':0,'objects':0,'retry':0,
          'policy_version_known':None,
          'executor_permission_preproven':False,'guarded_runtime_attempt_owner_approved':True,'classified_declaration_is_not_execution_proof':True,'actual_success_requires_all20_receipts':True}
        result.update(http_outcome_sha256={x:digest(self.root/(x+'.http-outcome.json')) for x,v in http_records.items() if v['packet'] is not None},
          http_channel_failure_sha256={x:digest(self.root/(x+'.http-channel-failure.json')) for x,v in http_records.items() if v['packet'] is None},
          http_evaluations={x:v['evaluation'] for x,v in http_records.items()},diagnostic_grants_authority=False)
        result['partial_observation_sha256']={x:digest(self.root/(x+'.observation.json')) for x in http_records if (self.root/(x+'.observation.json')).exists()}
        write(self.root/'assessment.json',result);write(self.root/'assessment.sealed.json',self.seal(result));return result


def worker(p):
    import d1_private_input_v04_retry1 as bridge
    return bridge.worker(p)


def http_slot(p,slot):
    import d1_private_input_v04_retry1 as bridge
    return bridge.http_slot(p,slot)


def main(argv=None):
    class Quiet(argparse.ArgumentParser):
        def error(self,_):self.exit(2,'D1V07R1_INPUT_REJECTED_REDACTED\n')
    parser=Quiet();mode=parser.add_mutually_exclusive_group()
    for flag in ('check','plan','input-prepare','ready','begin','secret-worker','close-worker','review-audit','finalize'):mode.add_argument('--'+flag,action='store_true')
    mode.add_argument('--request',choices=[x for x in SLOTS if x not in wire.ROUTES]);mode.add_argument('--accept',choices=[x for x in SLOTS if x not in wire.ROUTES])
    mode.add_argument('--http',choices=list(wire.ROUTES));mode.add_argument('--record-unknown',choices=SLOTS);a=parser.parse_args(argv)
    try:
        p=check_package()
        import d1_private_input_v04_retry1 as bridge
        # Normal run commands use the persistent, key-free controller. Cold CLI
        # remains available for input/status and bounded POST-only recovery.
        need(not a.begin and not a.review_audit)
        if a.request:need(a.request in POST)
        if a.accept:need(a.accept in POST)
        if a.http:need(a.http in POST)
        if a.input_prepare:result=bridge.prepare(p)
        elif a.ready:result=bridge.status(p)
        elif a.close_worker:result=bridge.close_worker(p)
        elif a.begin:result=bridge.begin(p)
        elif a.secret_worker:worker(p);result={'status':'WORKER_CLOSED_NO_SECRET_PERSISTED'}
        elif a.http:result=http_slot(p,a.http)
        elif a.request:result=Broker.open(p,postflight=a.request in POST).request(a.request)
        elif a.record_unknown:Broker.open(p,postflight=True).reject(a.record_unknown);result={'status':'UNKNOWN_RECORDED_NO_RETRY'}
        elif a.accept:
            b=Broker.open(p,postflight=True);data=sys.stdin.buffer.read(2097153)
            try:need(len(data)<=2097152);raw=s.decode(data)
            except Exception:b.reject(a.accept,input_sha256=s.sha(data),truncated=len(data)>2097152);raise s.Stop() from None
            result=b.accept(a.accept,raw)
        elif a.review_audit:
            b=Broker.open(p);data=sys.stdin.buffer.read(2097153);need(len(data)<=2097152);b.review(s.decode(data));result={'status':'SOURCE_REVIEW_RECORDED'}
        elif a.finalize:result=bridge.finalize(p)
        else:result={'status':'D1V07R1_SOURCE_CHECK_PASS','requests_max':20,'mutations_max':3,'owner_start_approved':False,'Flutter_write_gate':False,'DEV_calls':0}
        print(canonical(result).decode());return 0
    except Exception:
        print('D1V07R1_STOP_REDACTED_PRESERVE_NO_RETRY',file=sys.stderr);return 2


if __name__=='__main__':raise SystemExit(main())
