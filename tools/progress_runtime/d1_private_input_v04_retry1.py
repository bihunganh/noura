"""Prepared hidden-input/D1v07 RETRY1 bridge. No shipped grant; default performs no I/O.

Real prompts require an explicit new owner grant. Tests inject fake readers only.
Control capabilities may be DPAPI sealed; provider keys never leave worker RAM.
"""
from dataclasses import asdict
from datetime import timedelta
import getpass
import hmac
import os
from pathlib import Path
import socket
import sys
import threading
import time
import warnings
import tempfile

import d1_channel_phase_offline_v01 as phase

import d1_deployment_v07_retry1 as d
import d1_input_stage_offline_v01 as model
import d1_header_input_offline_v01 as header
from d1_two_phase_launcher_v01 import canonical, signed, verify, decode
from d1_two_phase_worker_v01 import ParentHandle

s = d.s
need = header.need
FALSE = {'provider_verified': False, 'runtime_gate': False}
PROMPTS = ('Existing Management PAT (hidden): ', 'Existing DEV Storage server key (hidden): ')


class HeaderRejected(header.SafeError):
    def __init__(self,verdict):
        header.encode(verdict)
        super().__init__()
        self.verdict=verdict


def input_root(p):
    return Path(os.environ['LOCALAPPDATA']) / 'NouraAI/validation/m3-d1-v07-retry1-input' / p['planned_input_id']


def grant_path(p):
    return Path(os.environ['LOCALAPPDATA']) / 'NouraAI/validation/m3-d1-v07-retry1-authorizations' / ('input-' + p['planned_input_id'] + '.json')


def grant(p, *, expired=False):
    a = d.read(grant_path(p))
    need(set(a) == {'kind','input_id','run_id','package_sha256','target','scope','collection_approved','execution_approved',
                    'timing_policy_approved','timing_policy','m2_idle','owner_statement','issued_at','expires_at',
                    'operations_manifest_sha256','credential_scope_approved','credential_policy','guarded_runtime_permission_attempt_approved'})
    need(a['kind'] == 'NOURA_D1V07R1_EXPLICIT_TWO_PHASE_OWNER_START')
    need(a['input_id'] == p['planned_input_id'] and a['run_id'] == p['planned_run_id'])
    need(a['package_sha256'] == d.digest(d.PACKAGE) and a['target'] == s.PROJECT)
    need(a['scope'] == 'HIDDEN_INPUT_THEN_DISABLED_INFRASTRUCTURE_ONLY')
    for name in ('collection_approved','execution_approved','timing_policy_approved','m2_idle','credential_scope_approved','guarded_runtime_permission_attempt_approved'):need(a[name] is True)
    need(a['timing_policy'] == p['timing_policy'])
    need(a['operations_manifest_sha256']==d.digest(d.MANIFEST)==p['operations_manifest_sha256'])
    need(a['credential_policy']==p['credential_policy'])
    need(type(a['owner_statement']) is str and 0 < len(a['owner_statement']) <= 2048)
    issued, end = d.stamp(a['issued_at']), d.stamp(a['expires_at'])
    need(issued <= d.now() and timedelta(0) < end-issued <= timedelta(seconds=3600))
    need(expired or d.now() < end)
    return a


def binding(p):
    return model.Binding(p['planned_input_id'],p['planned_run_id'],d.digest(d.PACKAGE),d.fp(p['source_sha256']))


class Context:
    def __init__(self,p,*,expired=False):
        require_current_paths(p)
        self.p=p;self.root=input_root(p);self.claim=d.read(self.root/'input-claim.json')
        need(set(self.claim)=={'kind','binding','grant_sha256','caps_sha256','issued_at','expires_at','nonce'})
        a=grant(p,expired=expired)
        need(self.claim=={'kind':'NOURA_D1V07R1_INPUT_ONE_SHOT','binding':asdict(binding(p)),
            'grant_sha256':d.digest(grant_path(p)),'caps_sha256':self.claim['caps_sha256'],
            'issued_at':a['issued_at'],'expires_at':a['expires_at'],'nonce':self.claim['nonce']})
        need(model.nonce32(self.claim['nonce']) and model.hex64(self.claim['caps_sha256']))
        need(d.digest(self.root/'control-caps.dpapi')==self.claim['caps_sha256'])
        raw=s.dpapi((self.root/'control-caps.dpapi').read_bytes(),False)
        caps=decode(raw)
        need(type(caps) is dict and set(caps)=={'input','controller'})
        need(all(model.hex64(v) for v in caps.values()) and caps['input']!=caps['controller'])
        self.input_seal=bytes.fromhex(caps['input']);self.controller_seal=bytes.fromhex(caps['controller'])
        self.claim_sha=d.digest(self.root/'input-claim.json')

    def recheck(self,*,expired=False):
        grant(self.p,expired=expired)
        need(d.digest(grant_path(self.p))==self.claim['grant_sha256'])
        need(d.digest(self.root/'input-claim.json')==self.claim_sha)
        need(d.digest(self.root/'control-caps.dpapi')==self.claim['caps_sha256'])


def prepare(p):
    require_current_paths(p)
    d.check_package();a=grant(p)
    root=input_root(p);root.mkdir(parents=True,exist_ok=False)
    caps=canonical({'input':s.secrets.token_hex(32),'controller':s.secrets.token_hex(32)})
    with (root/'control-caps.dpapi').open('xb') as out:
        out.write(s.dpapi(caps,True));out.flush();os.fsync(out.fileno())
    d.write(root/'input-claim.json',{'kind':'NOURA_D1V07R1_INPUT_ONE_SHOT','binding':asdict(binding(p)),
        'grant_sha256':d.digest(grant_path(p)),'caps_sha256':d.digest(root/'control-caps.dpapi'),
        'issued_at':a['issued_at'],'expires_at':a['expires_at'],'nonce':s.secrets.token_hex(16)})
    return {'status':'INPUT_ONLY_CLAIMED_NO_BACKEND_REQUESTS','input_id':p['planned_input_id'],'DEV_calls':0,**FALSE}


def private_keys(reader, interactive, admission):
    """Fail closed before each read, including GetPassWarning/interrupt/expiry."""
    keys={}
    try:
        need(interactive is True)
        with warnings.catch_warnings():
            warnings.simplefilter('error',getpass.GetPassWarning)
            for index,name in enumerate(('management','storage')):
                admission()
                value=reader(PROMPTS[index])
                admission()
                probe={'management':'sbp_LOCAL_FORMAT_PROBE','storage':'sb_secret_LOCAL_FORMAT_PROBE',**keys,name:value}
                verdict=header.check_keys(probe)
                if not verdict['accepted']:raise HeaderRejected(verdict)
                keys[name]=value
        return keys
    except HeaderRejected:
        keys.clear()
        raise
    except BaseException:
        keys.clear()
        raise header.SafeError() from None


def attestation(context,packet,*,challenge=None,controller_pid=None,fresh=False):
    body=verify(packet,context.input_seal)
    need(set(body)=={'kind','binding','input_claim_sha256','worker_pid','controller_pid','challenge','sequence',
                     'state','observed_at','input_expires_at',*FALSE})
    need(body['kind']=='D1V07R1_PRIVATE_INPUT_STATUS' and body['binding']==asdict(binding(context.p)))
    need(body['input_claim_sha256']==context.claim_sha and body['input_expires_at']==context.claim['expires_at'])
    for name in ('worker_pid','controller_pid','sequence'):need(type(body[name]) is int and body[name]>0)
    need(model.nonce32(body['challenge']) and body['state'] in {'WAITING_INPUT','READY','BOUND'}|model.TERMINAL)
    need(all(body[k] is False for k in FALSE))
    if challenge is not None:need(body['challenge']==challenge)
    if controller_pid is not None:need(body['controller_pid']==controller_pid)
    observed=d.stamp(body['observed_at'])
    need(d.stamp(context.claim['issued_at']) <= observed < d.stamp(body['input_expires_at']))
    if fresh:need(timedelta(0)<=d.now()-observed<=timedelta(seconds=30))
    return body


def execution_permit(p,postflight=False):
    context=Context(p,expired=postflight)
    a=d.read(d.permit_path(p))
    need(set(a)=={'kind','run_id','package_sha256','owner_start_approved','scope','issued_at','expires_at',
                  'input_claim_sha256','owner_grant_sha256','ready_attestation_sha256'})
    need(a['kind']=='NOURA_D1V07R1_READY_DERIVED_EXECUTION_START' and a['scope']=='DISABLED_INFRASTRUCTURE_ONLY')
    need(a['run_id']==p['planned_run_id'] and a['package_sha256']==d.digest(d.PACKAGE) and a['owner_start_approved'] is True)
    need(a['input_claim_sha256']==context.claim_sha and a['owner_grant_sha256']==context.claim['grant_sha256'])
    path=context.root/'ready-attestation.json';need(a['ready_attestation_sha256']==d.digest(path))
    ready=attestation(context,d.read(path));need(ready['state']=='READY')
    start,end=d.stamp(a['issued_at']),d.stamp(a['expires_at'])
    need(d.stamp(ready['observed_at'])<=start<=d.stamp(ready['observed_at'])+timedelta(seconds=30))
    need(start<=d.now() and timedelta(0)<end-start<=timedelta(minutes=30))
    need(end<=d.stamp(context.claim['expires_at']) and (postflight or d.now()<end))
    return a


def validate_bind(context,b,packet):
    a=execution_permit(context.p)
    body=verify(packet,context.controller_seal)
    ready=attestation(context,d.read(context.root/'ready-attestation.json'))
    expected={'kind':'D1V07R1_EXECUTION_BIND','binding':asdict(binding(context.p)),'input_claim_sha256':context.claim_sha,
        'claim_sha256':d.digest(b.root/'claim.json'),'execution_permit_sha256':d.digest(d.permit_path(context.p)),
        'ready_attestation_sha256':a['ready_attestation_sha256'],'worker_pid':ready['worker_pid'],
        'controller_pid':ready['controller_pid'],'challenge':ready['challenge']}
    need(body==expected)
    return body


def require_current_paths(p):
    roots=(input_root(p),grant_path(p),d.root_for(p),d.permit_path(p))
    base=Path(os.environ['LOCALAPPDATA'])/'NouraAI/validation'
    expected=(base/'m3-d1-v07-retry1-input'/p['planned_input_id'],
              base/'m3-d1-v07-retry1-authorizations'/('input-'+p['planned_input_id']+'.json'),
              base/'m3-d1-v07-retry1'/p['planned_run_id'],base/'m3-d1-v07-retry1-authorizations'/(p['planned_run_id']+'.json'))
    if all(a.resolve()==b.resolve() for a,b in zip(roots,expected)):return
    root=roots[0].resolve().parent
    need(root.parent==Path(tempfile.gettempdir()).resolve() and root.name.startswith('noura-d1v07-SYNTHETIC-'))
    need(all(x.resolve().parent==root for x in roots[1:]))


def emit_phase(context,stage,code,started):
    value=phase.record(stage,code,started)
    d.write(context.root/('phase-'+s.secrets.token_hex(16)+'.json'),signed(value,context.input_seal))
    return value


def require_dynamic_binding(b):
    # Fresh authority checks. This function alone never authorizes transport.
    try:
        context=Context(b.p)
        body=validate_bind(context,b,d.read(b.root/'input-binding.json'))
        ack=verify(d.read(b.root/'input-bound-ack.json'),context.input_seal)
        need(ack=={'kind':'D1V07R1_INPUT_BOUND_ACK','binding_sha256':d.fp(body),'claim_sha256':d.digest(b.root/'claim.json'),
            'worker_pid':body['worker_pid'],**FALSE})
        return context
    except Exception:raise phase.ChannelRejected('BINDING','BINDING_REJECTED') from None


def require_binding(b):
    started=time.monotonic()
    try:d.check_package()
    except Exception:raise phase.ChannelRejected('SOURCE','SOURCE_REJECTED') from None
    context=require_dynamic_binding(b)
    emit_phase(context,'SOURCE','OK',started)


def rpc(context,command,payload):
    context.recheck(expired=command in ('HTTP','CLOSE'))
    endpoint=d.read(context.root/'worker-endpoint.json')
    need(set(endpoint)=={'port','pid','input_claim_sha256'} and endpoint['input_claim_sha256']==context.claim_sha)
    need(type(endpoint['port']) is int and 0<endpoint['port']<65536 and type(endpoint['pid']) is int and endpoint['pid']>0)
    body={'kind':'D1V07R1_INPUT_CONTROL','binding':asdict(binding(context.p)),'input_claim_sha256':context.claim_sha,
          'pid':os.getpid(),'nonce':s.secrets.token_hex(16),'command':command,'payload':payload}
    started=time.monotonic()
    try:
        conn=socket.create_connection(('127.0.0.1',endpoint['port']),timeout=10)
    except Exception as error:
        code='RPC_CONNECT_TIMEOUT' if isinstance(error,TimeoutError) else 'RPC_CONNECT_FAILED'
        emit_phase(context,'CONNECT',code,started)
        raise phase.ChannelRejected('CONNECT',code) from None
    with conn:
        conn.settimeout(30)
        try:need(s.peer_pid(endpoint['port'],conn.getsockname()[1])==endpoint['pid'])
        except Exception:
            emit_phase(context,'FRAME','PEER_REJECTED',started)
            raise phase.ChannelRejected('FRAME','PEER_REJECTED') from None
        try:
            s.send_frame(conn,signed(body,context.input_seal))
            reply=verify(s.receive_frame(conn),context.input_seal)
        except Exception as error:
            code='RPC_READ_TIMEOUT' if isinstance(error,TimeoutError) else 'FRAME_REJECTED'
            emit_phase(context,'FRAME',code,started)
            raise phase.ChannelRejected('FRAME',code) from None
    try:
        need(set(reply)=={'kind','request_sha256','worker_pid','result'} and reply['kind']=='D1V07R1_INPUT_REPLY')
        need(reply['request_sha256']==d.fp(body) and type(reply['worker_pid']) is int and reply['worker_pid']==endpoint['pid'] and type(reply['result']) is dict)
    except Exception:
        emit_phase(context,'FRAME','FRAME_REJECTED',started)
        raise phase.ChannelRejected('FRAME','FRAME_REJECTED') from None
    result=reply['result']
    if result.get('kind')=='D1_CHANNEL_FAILURE':
        value=phase.validate(result['diagnostic'])
        emit_phase(context,value['phase'],value['code'],started)
        raise phase.ChannelRejected(value['phase'],value['code'])
    if command=='CLOSE':emit_phase(context,'CLOSE','CLOSE_ACK',started)
    return result


def status(p):
    context=Context(p);challenge=s.secrets.token_hex(16)
    packet=rpc(context,'STATUS',{'challenge':challenge})
    value=attestation(context,packet,challenge=challenge,controller_pid=os.getpid(),fresh=True)
    # Return only the signed allowlisted local status; never keys or execution authority.
    return packet


def begin(p):
    d.check_package();context=Context(p);need(not d.root_for(p).exists() and not d.permit_path(p).exists())
    packet=status(p);ready=attestation(context,packet,controller_pid=os.getpid(),fresh=True)
    need(ready['state']=='READY')
    d.write(context.root/'ready-attestation.json',packet)
    start=d.now();end=min(start+timedelta(minutes=30),d.stamp(context.claim['expires_at']))
    need(start<end)
    d.permit_path(p).parent.mkdir(parents=True,exist_ok=True)
    d.write(d.permit_path(p),{'kind':'NOURA_D1V07R1_READY_DERIVED_EXECUTION_START','run_id':p['planned_run_id'],
        'package_sha256':d.digest(d.PACKAGE),'owner_start_approved':True,'scope':'DISABLED_INFRASTRUCTURE_ONLY',
        'issued_at':start.isoformat(),'expires_at':end.isoformat(),'input_claim_sha256':context.claim_sha,
        'owner_grant_sha256':context.claim['grant_sha256'],'ready_attestation_sha256':d.digest(context.root/'ready-attestation.json')})
    b=d.Broker.create(p)
    body={'kind':'D1V07R1_EXECUTION_BIND','binding':asdict(binding(p)),'input_claim_sha256':context.claim_sha,
        'claim_sha256':d.digest(b.root/'claim.json'),'execution_permit_sha256':d.digest(d.permit_path(p)),
        'ready_attestation_sha256':d.digest(context.root/'ready-attestation.json'),'worker_pid':ready['worker_pid'],
        'controller_pid':os.getpid(),'challenge':ready['challenge']}
    bind=signed(body,context.controller_seal);d.write(b.root/'input-binding.json',bind)
    ack=rpc(context,'BIND',bind)
    value=verify(ack,context.input_seal)
    need(value=={'kind':'D1V07R1_INPUT_BOUND_ACK','binding_sha256':d.fp(body),'claim_sha256':d.digest(b.root/'claim.json'),
                 'worker_pid':ready['worker_pid'],**FALSE})
    d.write(b.root/'input-bound-ack.json',ack)
    return {'status':'D1V07R1_BOUND_ONE_SHOT_PRE_NOT_STARTED','run_id':p['planned_run_id'],'DEV_calls':0,**FALSE}


def close_worker(p):
    context=Context(p,expired=True)
    value=rpc(context,'CLOSE',{})
    need(value=={'status':'PRIVATE_WORKER_CLOSING',**FALSE})
    return value


def finalize(p):
    """Preserve sealed business assessment; separately attest local worker closure."""
    b=d.Broker.open(p,postflight=True)
    assessment=b.finalize()  # Early/incomplete finalize must leave POST worker available.
    assessment_sha=d.digest(b.root/'assessment.json')
    code='WORKER_CLOSE_UNCONFIRMED';handle=context=None
    try:
        context=Context(p,expired=True)
        endpoint=d.read(context.root/'worker-endpoint.json')
        need(type(endpoint['pid']) is int and endpoint['pid']>0)
        handle=ParentHandle(endpoint['pid'])
        try:close_worker(p)
        except Exception:pass
        deadline=time.monotonic()+3
        while handle.alive() and time.monotonic()<deadline:time.sleep(0.05)
        if not handle.alive():code='OWNED_WORKER_EXIT_OBSERVED'
    except Exception:pass
    finally:
        if handle is not None:handle.close()
    if context is not None:
        d.write(context.root/'worker-close-record.json',signed({'kind':'D1V07R1_WORKER_CLOSE_RESULT','code':code,
            'assessment_sha256':assessment_sha,'input_claim_sha256':context.claim_sha,**FALSE},context.controller_seal))
    return {'assessment':assessment,'assessment_sha256':assessment_sha,'worker_close_code':code}


def http_slot(p,slot):
    b=d.Broker.open(p,postflight=slot in d.POST);b.request(slot)
    try:
        context=Context(p,expired=slot in d.POST)
        body={**b.http_context(slot),'pid':os.getpid()}
        outcome=rpc(context,'HTTP',b.seal(body))
        return b.accept_http_outcome(slot,outcome)
    except Exception as error:
        # Local sealed observation recovery only: never reserve or dispatch again.
        durable=b.root/(slot+'.worker-outcome.json')
        if durable.exists() and not any((b.root/(slot+x)).exists() for x in ('.reply.json','.rejected.json','.http-outcome.json')):
            try:
                d.require_input_binding(b)  # No source/authority bypass on readback.
                packet=d.read(durable)
                b._packet(slot,packet,freshness=True)
                result=b.accept_http_outcome(slot,packet)
                emit_phase(Context(p,expired=True),'OUTCOME','OUTCOME_RECOVERED',time.monotonic())
                return result
            except Exception:
                try:b.reject(slot)
                except Exception:pass
                raise phase.ChannelRejected('OUTCOME','OUTCOME_UNAVAILABLE') from None
        try:b.reject(slot)
        except Exception:pass
        if isinstance(error,phase.ChannelRejected):raise
        raise phase.ChannelRejected('OUTCOME','OUTCOME_UNAVAILABLE') from None


class Session:
    """Real worker core; reader injection is for offline tests, not CLI options."""
    def __init__(self,context):
        self.context=context;self.p=context.p
        context.recheck()
        self.flow=model.PreparedInputFlow(binding(self.p),context.input_seal,context.controller_seal,worker_pid=os.getpid(),
                                          monotonic=time.monotonic,wall=d.now)
        self.flow._created_wall=d.stamp(context.claim['issued_at'])
        self.flow._deadline=time.monotonic()+(d.stamp(context.claim['expires_at'])-d.now()).total_seconds()
        need(self.flow._deadline>time.monotonic())
        self.counter=0;self.nonces=set();self.latest=None;self.bound=None;self.transport=None;self.closing=False
        self.trusted_control=None

    def collect(self,reader,interactive):
        keys={}
        try:
            keys=private_keys(reader,interactive,self.context.recheck)
            need(self.flow.submit(keys)['accepted'])
        except HeaderRejected as error:
            try:d.write(self.context.root/'input-diagnostic.json',error.verdict)
            finally:self.flow.cancel(binding(self.p).input_id)
        except BaseException:
            self.flow.cancel(binding(self.p).input_id)
        finally:keys.clear()

    def handle(self,packet,peer_pid):
        self.trusted_control=None
        body=verify(packet,self.context.input_seal)
        need(set(body)=={'kind','binding','input_claim_sha256','pid','nonce','command','payload'})
        need(body['kind']=='D1V07R1_INPUT_CONTROL' and body['binding']==asdict(binding(self.p)) and body['input_claim_sha256']==self.context.claim_sha)
        need(type(body['pid']) is int and body['pid']==peer_pid and model.nonce32(body['nonce']) and body['nonce'] not in self.nonces)
        need(type(body['command']) is str and body['command'] in ('STATUS','BIND','HTTP','CLOSE') and type(body['payload']) is dict)
        need(self.counter<256 and self.flow.poll() not in model.TERMINAL)
        self.context.recheck(expired=body['command'] in ('HTTP','CLOSE'))
        self.trusted_control=body
        self.counter+=1;self.nonces.add(body['nonce'])
        payload=body['payload']
        if body['command']=='STATUS':
            need(set(payload)=={'challenge'} and model.nonce32(payload['challenge']))
            value={'kind':'D1V07R1_PRIVATE_INPUT_STATUS','binding':asdict(binding(self.p)),'input_claim_sha256':self.context.claim_sha,
                'worker_pid':os.getpid(),'controller_pid':peer_pid,'challenge':payload['challenge'],'sequence':self.counter,
                'state':self.flow.poll(),'observed_at':d.now().isoformat(),'input_expires_at':self.context.claim['expires_at'],**FALSE}
            result=signed(value,self.context.input_seal)
            if value['state']=='READY':self.latest=(result,time.monotonic())
        elif body['command']=='BIND':
            need(self.bound is None and self.flow.poll()=='READY' and self.latest is not None)
            need(time.monotonic()-self.latest[1]<=30)
            b=d.Broker.open(self.p)
            proof=validate_bind(self.context,b,payload)
            need(d.read(self.context.root/'ready-attestation.json')==self.latest[0])
            ready=attestation(self.context,self.latest[0],controller_pid=peer_pid,fresh=True)
            need(proof['controller_pid']==peer_pid and proof['worker_pid']==os.getpid())
            a=execution_permit(self.p)
            need(d.stamp(a['issued_at'])>=d.stamp(ready['observed_at']))
            with self.flow._lock:
                # Expiry/cancellation while reading proof files must never be resurrected.
                need(self.flow.poll()=='READY' and d.now()<d.stamp(a['expires_at']))
                self.flow._bound_deadline=min(self.flow._deadline,time.monotonic()+(d.stamp(a['expires_at'])-d.now()).total_seconds())
                self.flow._bound=proof['claim_sha256'];self.flow._state='BOUND';self.bound=proof;self.latest=None
            result=signed({'kind':'D1V07R1_INPUT_BOUND_ACK','binding_sha256':d.fp(proof),'claim_sha256':proof['claim_sha256'],
                           'worker_pid':os.getpid(),**FALSE},self.context.input_seal)
        elif body['command']=='HTTP':
            need(self.bound is not None and self.flow.poll()=='BOUND')
            slot=verify(payload,s.dpapi((d.root_for(self.p)/'seal.dpapi').read_bytes(),False))['slot']
            need(type(slot) is str and slot in d.wire.ROUTES)
            b=d.Broker.open(self.p,postflight=slot in d.POST)
            require_dynamic_binding(b)
            need(d.digest(b.root/'claim.json')==self.bound['claim_sha256'])
            slot=b.verify_http_request(payload,peer_pid)
            if self.transport is None:
                need(header.check_keys(self.flow._keys)['accepted'])
                self.transport=d.wire.Wire(self.flow._keys)
                self.flow._keys.clear()
            try:
                transport_started=time.monotonic()
                observation=self.transport.dispatch(slot)
                emit_phase(self.context,'TRANSPORT','OK',transport_started)
                need(self.flow.poll()=='BOUND')
                d.require_input_binding(b)
                need(d.digest(b.root/'claim.json')==self.bound['claim_sha256'])
                result=b.make_http_outcome(slot,observation)
                # Sanitize/codec/HMAC verification before durable local write.
                b._packet(slot,result,freshness=True)
                d.write(b.root/(slot+'.worker-outcome.json'),result)
                emit_phase(self.context,'OUTCOME','OUTCOME_RECORDED',time.monotonic())
            except phase.ChannelRejected:raise
            except Exception:
                result=b.seal({'kind':'D1V07R1_CHANNEL_UNAVAILABLE',**b.http_context(slot)})
        else:
            need(not payload);self.closing=True;self.clear()
            result={'status':'PRIVATE_WORKER_CLOSING',**FALSE}
        return signed({'kind':'D1V07R1_INPUT_REPLY','request_sha256':d.fp(body),'worker_pid':os.getpid(),'result':result},self.context.input_seal)

    def clear(self):
        self.flow.cancel(binding(self.p).input_id)
        if self.transport is not None:self.transport.clear()


def worker(p):
    """Future private-console entrypoint, never invoked by default or offline tests."""
    d.check_package();context=Context(p)
    import d1_launcher_v07_retry1 as launcher
    launcher.require_console_parent(context,os.getppid())
    need(sys.stdin.isatty())
    d.write(context.root/'worker-launch-intent.json',{'pid':os.getpid(),'parent_pid':os.getppid(),'input_claim_sha256':context.claim_sha})
    parent=ParentHandle(os.getppid());session=Session(context);done=threading.Event()
    def monitor():
        while not done.wait(0.1):
            if session.closing:return  # CLOSE must send its ACK before normal exit.
            if not parent.alive() or session.flow.poll() in model.TERMINAL:
                session.clear();os._exit(74)
    threading.Thread(target=monitor,daemon=True).start()
    try:
        with socket.socket() as listener:
            listener.bind(('127.0.0.1',0));listener.listen(2);listener.settimeout(0.2)
            d.write(context.root/'worker-endpoint.json',{'port':listener.getsockname()[1],'pid':os.getpid(),'input_claim_sha256':context.claim_sha})
            print('D1v07 RETRY1 private input worker opened. READY is local only. No automatic backend requests.',flush=True)
            threading.Thread(target=session.collect,args=(getpass.getpass,True),daemon=True).start()
            while not session.closing:
                try:conn,peer=listener.accept()
                except socket.timeout:continue
                with conn:
                    conn.settimeout(15);need(peer[0]=='127.0.0.1')
                    try:
                        response=session.handle(s.receive_frame(conn),s.peer_pid(peer[1],listener.getsockname()[1]))
                    except phase.ChannelRejected as error:
                        # Only a verified caller receives diagnostic control data.
                        if session.trusted_control is None:raise
                        value=emit_phase(context,error.phase,error.code,time.monotonic())
                        body=session.trusted_control
                        response=signed({'kind':'D1V07R1_INPUT_REPLY','request_sha256':d.fp(body),
                            'worker_pid':os.getpid(),'result':{'kind':'D1_CHANNEL_FAILURE','diagnostic':value}},context.input_seal)
                    s.send_frame(conn,response)
    except BaseException:
        # No raw input, keys or exceptions printed, even on interrupted getpass/IPC.
        raise header.SafeError() from None
    finally:
        done.set();session.clear();parent.close()
