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
import d1_https_v06 as wire
import d1_https_diagnostic_offline_v01 as diagnostic_baseline
import d1_https_diagnostic_v03 as diagnostic
import d1_deployment_v03_retry1 as predecessor
import d1_replan_source_v03 as baseline

old=policy.old;s=old.s;ROOT=old.ROOT
PACKAGE=ROOT/'docs/m3/PROGRESS_M3_D1_V06_PREPARED_PACKAGE_20261208.json'
AUDIT_SQL=ROOT/'tools/progress_runtime/d1_audit_capability_v03.READONLY.sql'
NS_SQL=old.NS_SQL;BLUEPRINT=old.BLUEPRINT
SLOTS=old.SLOTS;POST=old.POST;MUTATIONS=old.MUTATIONS;SQL_FILES=old.SQL_FILES
MIGRATIONS=('noura_m3_d1_v03_storage_deny_20261208','noura_m3_d1_v03_media_grants_20261208')
MANIFEST=ROOT/'docs/m3/PROGRESS_M3_D1_V06_OPERATIONS_MANIFEST_20261208.json'
INPUTS={'tools/progress_runtime/'+x for x in ('d1_deployment_v06.py','d1_private_input_v03.py','d1_https_v06.py','d1_launcher_v06.py','d1_console_host_v06.ps1','test_d1_v06_operating_adapter.py','test_d1_v06_launcher.py')}|{'docs/m3/'+x for x in ('PROGRESS_M3_D1_V06_CONTRACT_20261208.txt','PROGRESS_M3_D1_V06_OPERATIONS_MANIFEST_20261208.json','PROGRESS_M3_D1_V06_OWNER_GRANT_TEMPLATE_20261208.json')}
INPUTS |= {'tools/progress_runtime/d1_controller_v06.py','tools/progress_runtime/test_d1_v06_controller.py'}
INPUTS.add('docs/m3/PROGRESS_M3_D1_V06_RUNBOOK_20261208.txt')
FROZEN_EXTRA={'docs/m3/PROGRESS_M3_D1_HTTPS_DIAGNOSTIC_V01_OFFLINE_20261208.receipt.json', 'docs/m3/CODEX_PROGRESS_M3_D1_HTTPS_DIAGNOSTIC_V01_OFFLINE_REVIEW_20261208.txt', 'docs/m3/PROGRESS_M3_D1_HTTPS_DIAGNOSTIC_V01_SOURCE_CAPSULE_20261208.json'}
need=old.need;read=old.read;write=old.write;fp=old.fp;digest=old.digest;canonical=old.canonical
now=s.now;stamp=s.stamp;fresh=old.fresh
private_keys=old.private_keys;validate_http=old.validate_http


_sources = None
_prepared_package = None


def check_package():
    global _sources,_prepared_package
    import d1_deployment_channel_fix_offline_v01 as reviewed
    from d1_source_pass_offline_v01 import VerifiedSources
    if _sources is None:
        base=reviewed.check_package()
        # Extend the already verified proof only by adding required hashes. No
        # frozen callable or prior hash is replaced; avoid nested audit capture.
        guard=reviewed._sources
        need(isinstance(guard,VerifiedSources))
        p=read(PACKAGE)
        rel='docs/m3/PROGRESS_M3_D1_CHANNEL_FIX_OFFLINE_V01_20261208.receipt.json'
        receipt=read(ROOT/rel)
        expected={**base['protected_source_sha256'],**receipt['outputs_sha256'],rel:digest(ROOT/rel)}
        need(len(expected)==832 and p['protected_source_sha256']==expected)
        need(p['kind']=='NOURA_D1V06_PREPARED_PACKAGE' and p['mode']=='PREPARED_DISABLED_INFRASTRUCTURE')
        for field in ('owner_start_approved','input_collection_approved','execution_started','Flutter_write_gate',
                      'Auth_allowed','fixture_allowed','privilege_change_allowed','runtime_enabled','new_timing_live_approved'):
            need(p[field] is False)
        for field in ('target','slots','SQL_sha256','request_budget','timing_policy','migration_names','bucket_body','protected_external_sha256'):
            need(p[field]==base[field])
        need(set(p['source_sha256'])==INPUTS and INPUTS.isdisjoint(expected))
        import d1_input_stage_offline_v01 as model
        model.Binding(p['planned_input_id'],p['planned_run_id'],digest(PACKAGE),fp(p['source_sha256']))
        need(p['planned_input_id']!=base['planned_input_id'] and p['planned_run_id']!=base['planned_run_id'])
        entries={str(ROOT/name):h for name,h in {**expected,**p['source_sha256']}.items()}
        entries.update(p['protected_external_sha256']);entries.update(p['launcher_toolchain_sha256'])
        entries[str(PACKAGE)]=digest(PACKAGE)
        guard.add_expected(entries)
        m=read(MANIFEST)
        need(m['kind']=='NOURA_D1V06_OPERATIONS_MANIFEST' and m['owner_start_approved'] is False)
        need(m['input_id']==p['planned_input_id'] and m['run_id']==p['planned_run_id'] and m['target']==s.PROJECT)
        need(digest(MANIFEST)==p['operations_manifest_sha256'] and m['request_budget']==p['request_budget'])
        need(m['credential_policy']==p['credential_policy'] and m['timing_policy']==p['timing_policy'])
        need(m['normal_controller']=='PERSISTENT_KEY_FREE_PROCESS_BINARY_FRAMES_V06')
        need(m['transient_cli_policy']=='POSTFLIGHT_RECOVERY_ONLY_NO_NORMAL_BEGIN_REQUEST_ACCEPT_HTTP')
        broker=Broker(Path('C:/NOURA_SYNTHETIC_ARGUMENTS_ONLY'),p,b'SYNTHETIC_D1V03_LOCAL_SEAL_ONLY___',_test_source='SIMULATED')
        need(len(m['slots'])==20)
        for row,slot in zip(m['slots'],SLOTS):
            tool,args=broker.arguments(slot)
            need(row['slot']==slot and row['operation']==tool and row['arguments_sha256']==fp(args))
            need(row['mutating'] is (slot in MUTATIONS) and row['postflight'] is (slot in POST))
            need(row['order']==SLOTS.index(slot)+1)
        _prepared_package=deepcopy(p);_sources=guard
    _sources.verify()
    return deepcopy(_prepared_package)


def root_for(p):return Path(os.environ['LOCALAPPDATA'])/'NouraAI/validation/m3-d1-v06'/p['planned_run_id']


def permit_path(p):return Path(os.environ['LOCALAPPDATA'])/'NouraAI/validation/m3-d1-v06-authorizations'/(p['planned_run_id']+'.json')


def permit(p,postflight=False):
    import d1_private_input_v03 as bridge
    return bridge.execution_permit(p,postflight=postflight)


def require_input_binding(b):
    if b._http_source!='FIXED_TLS':
        need(b.key==b'SYNTHETIC_D1V03_LOCAL_SEAL_ONLY___' and b.root.resolve()!=root_for(b.p).resolve())
        return
    import d1_private_input_v03 as bridge
    bridge.require_binding(b)


def audit_observation(value):
    need(type(value) is dict and set(value)=={'d1_audit','d1_owner_capability'})
    audit=value['d1_audit'];raw=value['d1_owner_capability']
    observation=policy.discovery.observer.audit_observation(audit,read(BLUEPRINT))
    classification=policy.classify_raw(raw)
    component=policy.guard_component(audit,classification,read(BLUEPRINT))
    return {**observation,'classification':classification,'guard_component':component,
      'capability_stable_sha256':fp({k:v for k,v in raw.items() if k!='observed_at'}),
      'capability_metadata_sha256':fp(raw),'mutation_permitted':False,'deployment_pass':False}


def observation_ready(summary,stage):
    """Stage-aware structural component; owner authorization is NOT implied."""
    try:
        need(summary['interpreted'] is True and summary['stage']==stage)
        need(summary['preconditions']['storage_rls'] is True and summary['preconditions']['client_role_graph_safe'] is True)
        component=summary['guard_component'];need(component['policy_declaration_supported'] is True and component['native_flag_overridden'] is False)
        # v04 diagnostics retain these unconditional whole-deployment blockers.
        # The outer mutation gate proves each through actual package/start,
        # namespace/config and full manual source-review records, not a flag flip.
        expected={'NEW_REVIEWED_LIVE_PACKAGE_REQUIRED','FRESH_NAMESPACE_CONFIG_AND_SOURCE_AUDIT_REQUIRED','EXPLICIT_OWNER_START_REQUIRED'}
        if stage:expected.add('NONEMPTY_OR_PARTIAL_D1_PREFIX')
        need(set(component['blockers'])==expected)
        need(summary['classification']['evidence_kind']=='RAW_OBSERVATION')
        fresh(summary['observed_at']);fresh(summary['classification']['observed_at'])
        return True
    except Exception:return False


class Broker:
    def __init__(self,root,p,key,*,_test_source=None):
        self.root,self.p,self.key=Path(root),p,key;self._http_source='FIXED_TLS'
        if _test_source is not None:
            need(key==b'SYNTHETIC_D1V03_LOCAL_SEAL_ONLY___' and self.root.resolve()!=root_for(p).resolve())
            need(_test_source in ('SIMULATED','NUMERIC_LOOPBACK'));self._http_source=_test_source

    @classmethod
    def create(cls,p):
        permit(p);root=root_for(p);root.mkdir(parents=True,exist_ok=False);key=s.secrets.token_bytes(32)
        write(root/'claim.json',{'kind':'NOURA_D1V05_ONE_SHOT','run_id':p['planned_run_id'],'package_sha256':digest(PACKAGE),'authorization_sha256':digest(permit_path(p)),'nonce':s.secrets.token_hex(32)})
        with (root/'seal.dpapi').open('xb') as out:out.write(s.dpapi(key,True));out.flush();os.fsync(out.fileno())
        return cls(root,p,key)

    @classmethod
    def open(cls,p,postflight=False):
        permit(p,postflight);root=root_for(p);claim=read(root/'claim.json')
        need(claim['kind']=='NOURA_D1V05_ONE_SHOT' and claim['run_id']==p['planned_run_id'] and claim['package_sha256']==digest(PACKAGE)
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
        return self.seal({'kind':'D1V05_HTTP_OUTCOME',**self.http_context(slot),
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
        need(body['kind']=='D1V05_HTTP_OUTCOME' and {k:body[k] for k in context}==context)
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
            self._sidecar(slot,'.http-channel-failure.json',{'kind':'D1V05_HTTP_CHANNEL_FAILURE',
                'code':'MISSING_OR_INVALID_OUTCOME_NO_RETRY'})
        self._evaluation(slot,'CHANNEL_MISSING_OR_INVALID')

    def _evaluation(self,slot,code):
        need(code in ('ACCEPTED','TRANSPORT_REJECTED','NO_PRE_BASELINE','PARITY_MISMATCH',
                     'LOCAL_VALIDATION_FAILED','CHANNEL_MISSING_OR_INVALID'))
        path=self.root/(slot+'.http-evaluation.json')
        if not path.exists():self._sidecar(slot,'.http-evaluation.json',{'kind':'D1V05_HTTP_EVALUATION','code':code})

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
        else:need(self._read_sidecar(slot,'.http-channel-failure.json','D1V05_HTTP_CHANNEL_FAILURE')=='MISSING_OR_INVALID_OUTCOME_NO_RETRY')
        evaluation=None
        if (self.root/(slot+'.http-evaluation.json')).exists():
            evaluation=self._read_sidecar(slot,'.http-evaluation.json','D1V05_HTTP_EVALUATION')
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
                    self._evaluation(slot,'NO_PRE_BASELINE');self.reject(slot);raise s.Stop() from None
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
            return 'apply_migration',{'project_id':s.PROJECT['id'],'name':MIGRATIONS[i],'query':(ROOT/SQL_FILES[i]).read_bytes().decode('utf8')}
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
        permit(self.p);need(not self.stopped() and not (self.root/'assessment.json').exists());self.reviewed()
        fresh(self.reply('NAMESPACE_READY')['observed_at']);self.usable('AUDIT_READY',0)
        for x in ('REST_CONFIG_PRE','STORAGE_CONFIG_PRE'):fresh(self.reply(x)['accepted_at'])
        source,stage={'APPLY_DENY':('AUDIT_READY',0),'APPLY_RPC':('AUDIT_DENY',1),'BUCKET_CREATE':('AUDIT_RPC',2)}[slot]
        self.usable(source,stage)

    def request(self,slot):
        if self._http_source=='FIXED_TLS':permit(self.p,postflight=slot in POST)
        if slot not in POST:require_input_binding(self)
        need(slot in SLOTS and not (self.root/'assessment.json').exists() and not (self.root/(slot+'.reserved.json')).exists())
        if slot in POST:need((self.root/'PROJECT_PRE.dispatched.json').exists())
        else:
            need(not self.stopped() and not any((self.root/(x+'.dispatched.json')).exists() for x in POST))
            for earlier in SLOTS[:SLOTS.index(slot)]:self.reply(earlier)
        if slot=='REST_CONFIG_PRE':self.reviewed();self.usable('AUDIT_PRE',0)
        if slot in MUTATIONS:self.mutation_gate(slot)
        tool,args=self.arguments(slot);req={'slot':slot,'run_id':self.p['planned_run_id'],'package_sha256':digest(PACKAGE),'tool':tool,'arguments':args,'nonce':s.secrets.token_hex(16)}
        write(self.root/(slot+'.reserved.json'),req);write(self.root/(slot+'.dispatched.json'),{'slot':slot,'request_sha256':fp(req)});return req

    def namespace(self,row,slot):
        need(type(row) is dict and set(row)=={'sdk_read_metadata','aliases_match','media_absent'} and row['aliases_match'] is True)
        db=deepcopy(row['sdk_read_metadata']);phase='pre'
        if slot=='NAMESPACE_POST':
            phase='post';audit=self.reply('AUDIT_POST')
            if not audit.get('interpreted'):
                return {'interpreted':False,'code':'AUDIT_PREFIX_UNAVAILABLE','raw_namespace_sha256':fp(row)}
            stage=audit['stage'];n=min(stage,2);need(row['media_absent'] is (stage==0))
            migrations=db['base']['migrations'];removed=[x for x in migrations if x['name'] in MIGRATIONS]
            need(len(removed)==n and {x['name'] for x in removed}==set(MIGRATIONS[:n]))
            need(db['base']['storage_bucket_count']==int(audit['bucket_present']))
            db['base']['migrations']=[x for x in migrations if x['name'] not in MIGRATIONS];db['base']['storage_bucket_count']=0
        else:need(row['media_absent'] is True)
        meta={'evidence_kind':'MCP_READONLY_M3_SDK_READ_METADATA','stage':phase,'project':s.PROJECT,'database':db}
        reader=baseline.reader();reader.metadata(meta,phase,fresh=False)
        stable=s.sha(reader.stable(meta).encode());need(stable==self.p['SR2_namespace_stable_sha256'])
        return {'interpreted':True,'observed_at':db['observed_at'],'namespace_sha256':stable,'rows':34}

    def accept(self,slot,raw,*,_trusted_http=False):
        if slot in wire.ROUTES:
            need(_trusted_http and self.http_record(slot)['packet']['body']['result']['summary']==raw)
        raw_hash=fp(raw)
        try:
            need(slot in SLOTS and not (self.root/'assessment.json').exists());self.request_hash(slot)
            need(not (self.root/(slot+'.reply.json')).exists() and not (self.root/(slot+'.rejected.json')).exists())
            need(len(canonical(raw))<=2097152 and not (type(raw) is dict and raw.get('isError') is True))
            value=baseline.reader().unwrap(raw);blocked=False
            if slot.startswith('PROJECT'):
                need(type(value) is dict and {k:value[k] for k in s.PROJECT}==s.PROJECT);summary={'project':s.PROJECT}
            elif slot.startswith('AUDIT'):
                need(type(value) is list and len(value)==1 and set(value[0])=={'d1_preflight_observation'})
                summary=audit_observation(value[0]['d1_preflight_observation'])
                expected={'AUDIT_PRE':0,'AUDIT_READY':0,'AUDIT_DENY':1,'AUDIT_RPC':2,'AUDIT_POST':3}.get(slot)
                summary['ready_for_planned_phase']=observation_ready(summary,expected)
                if slot!='AUDIT_PRE':
                    prior=self.reply('AUDIT_PRE')
                    summary['baseline_invariants_match']=(summary.get('inventory_sha256')==prior.get('inventory_sha256') and summary.get('invariant_sha256')==prior.get('invariant_sha256')
                      and summary['capability_stable_sha256']==prior['capability_stable_sha256'])
                else:summary['baseline_invariants_match']=True
                blocked=not (summary['ready_for_planned_phase'] and summary['baseline_invariants_match'])
            elif slot.startswith('NAMESPACE'):
                need(type(value) is list and len(value)==1);summary=self.namespace(value[0],slot)
                if slot not in POST:
                    try:fresh(summary['observed_at'])
                    except Exception:blocked=True
                blocked=blocked or summary.get('interpreted') is not True
            elif slot in ('APPLY_DENY','APPLY_RPC'):
                need(type(value) is dict and value.get('success') is True)
                i=0 if slot=='APPLY_DENY' else 1;summary={'success':True,'migration_name':MIGRATIONS[i],'source_sha256':digest(ROOT/SQL_FILES[i])}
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
        result={'kind':'NOURA_D1V05_ASSESSMENT','status':'D1_DISABLED_INFRASTRUCTURE_VERIFIED' if complete else 'D1_STOPPED_OR_UNRESOLVED',
          'run_id':self.p['planned_run_id'],'package_sha256':digest(PACKAGE),'claim_sha256':digest(self.root/'claim.json'),
          'requests':len(dispatched),'request_slots':dispatched,'accepted_reply_sha256':{x:digest(self.root/(x+'.reply.json')) for x in replies},
          'mutations_dispatched':len(set(dispatched)&MUTATIONS),'deployment_pass':complete,'Flutter_write_gate':False,'M3':'PARTIAL','Auth':0,'objects':0,'retry':0,
          'policy_version_known':replies.get('AUDIT_POST',{}).get('classification',{}).get('version_known'),
          'classified_declaration_is_not_execution_proof':True,'actual_success_requires_all20_receipts':True}
        result.update(http_outcome_sha256={x:digest(self.root/(x+'.http-outcome.json')) for x,v in http_records.items() if v['packet'] is not None},
          http_channel_failure_sha256={x:digest(self.root/(x+'.http-channel-failure.json')) for x,v in http_records.items() if v['packet'] is None},
          http_evaluations={x:v['evaluation'] for x,v in http_records.items()},diagnostic_grants_authority=False)
        write(self.root/'assessment.json',result);write(self.root/'assessment.sealed.json',self.seal(result));return result


def worker(p):
    import d1_private_input_v03 as bridge
    return bridge.worker(p)


def http_slot(p,slot):
    import d1_private_input_v03 as bridge
    return bridge.http_slot(p,slot)


def main(argv=None):
    class Quiet(argparse.ArgumentParser):
        def error(self,_):self.exit(2,'D1V05_INPUT_REJECTED_REDACTED\n')
    parser=Quiet();mode=parser.add_mutually_exclusive_group()
    for flag in ('check','plan','input-prepare','ready','begin','secret-worker','close-worker','review-audit','finalize'):mode.add_argument('--'+flag,action='store_true')
    mode.add_argument('--request',choices=[x for x in SLOTS if x not in wire.ROUTES]);mode.add_argument('--accept',choices=[x for x in SLOTS if x not in wire.ROUTES])
    mode.add_argument('--http',choices=list(wire.ROUTES));mode.add_argument('--record-unknown',choices=SLOTS);a=parser.parse_args(argv)
    try:
        p=check_package()
        import d1_private_input_v03 as bridge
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
        else:result={'status':'D1V05_SOURCE_CHECK_PASS','requests_max':20,'mutations_max':3,'owner_start_approved':False,'Flutter_write_gate':False,'DEV_calls':0}
        print(canonical(result).decode());return 0
    except Exception:
        print('D1V06_STOP_REDACTED_PRESERVE_NO_RETRY',file=sys.stderr);return 2


if __name__=='__main__':raise SystemExit(main())
