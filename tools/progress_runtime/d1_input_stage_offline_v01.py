"""RAM-only two-phase input MODEL. No prompt, key export, live permits or sockets.

Ready metadata never grants network/mutation. Real D1 integration is separate.
"""
from dataclasses import dataclass,asdict
from datetime import datetime,timezone,timedelta
import hmac
import math
import re
import threading
import time
import uuid

import d1_header_input_offline_v01 as header

s=header.s;need=header.need
INPUT_HOLD_SECONDS=3600  # Proposed input-only maximum, NOT backend TTL.
EXECUTION_MAX_SECONDS=1800
PREFLIGHT_MAX_SECONDS=300
LOCAL_READY_MAX_SECONDS=30
TERMINAL={'REJECTED','EXPIRED','CANCELLED','CONSUMED','CLOCK_FAILED'}
CONSUMED_IDS={'740a7399-bb61-4f8c-b933-1d105b7d6d1f','21603107-62ab-4459-9e20-cc7f8b44e33f',
 '18206215-56cf-432c-9321-ce6354a69d1e','dcf4b7b2-9a2f-436c-b079-e3c29281a02c','25f2b6b2-6bef-4e90-a0a9-358fed76bf05'}


def hex64(value):return type(value) is str and re.fullmatch('[0-9a-f]{64}',value) is not None
def nonce32(value):return type(value) is str and re.fullmatch('[0-9a-f]{32}',value) is not None
def utc(value):need(type(value) is datetime and value.tzinfo is not None);return value.astimezone(timezone.utc)


@dataclass(frozen=True)
class Binding:
    input_id:str
    planned_run_id:str
    package_sha256:str
    source_sha256:str
    target:str='wuhxwgbhioooibquvbrt'

    def __post_init__(self):
        for value in (self.input_id,self.planned_run_id):need(type(value) is str and str(uuid.UUID(value))==value)
        need(self.planned_run_id not in CONSUMED_IDS and self.input_id!=self.planned_run_id)
        need(hex64(self.package_sha256) and hex64(self.source_sha256) and self.target==header.frozen.s.PROJECT['id'])


def verify_status(packet,binding,challenge,*,worker_pid,controller_pid,input_seal,now):
    """Controller-side verification model; still grants no execution/network."""
    try:
        need(type(binding) is Binding and nonce32(challenge) and type(input_seal) is bytes and len(input_seal)==32)
        need(type(worker_pid) is int and worker_pid>0 and type(controller_pid) is int and controller_pid>0)
        need(type(packet) is dict and set(packet)=={'body','seal'} and type(packet['body']) is dict)
        body=packet['body'];keys={'kind','binding','worker_pid','controller_pid','challenge','sequence','state','input_expires_at',
            'ready','provider_verified','backend_read_allowed','live_allowed','mutation_permitted','runtime_gate'}
        need(set(body)==keys and len(s.canonical(body))<=4096)
        need(type(packet['seal']) is str and hmac.compare_digest(packet['seal'],hmac.new(input_seal,s.canonical(body),'sha256').hexdigest()))
        need(body['kind']=='D1_INPUT_STATUS_OFFLINE_MODEL_V01' and body['binding']==asdict(binding) and body['challenge']==challenge)
        need(type(body['worker_pid']) is int and type(body['controller_pid']) is int)
        need(body['worker_pid']==worker_pid and body['controller_pid']==controller_pid)
        need(type(body['sequence']) is int and 0<body['sequence']<=2147483647)
        need(body['state'] in {'WAITING_INPUT','READY','BOUND'}|TERMINAL and type(body['ready']) is bool)
        need(body['ready'] is (body['state']=='READY'))
        for field in ('provider_verified','backend_read_allowed','live_allowed','mutation_permitted','runtime_gate'):need(body[field] is False)
        need(utc(now)<s.stamp(body['input_expires_at']))
        return {'kind':'D1_VERIFIED_READY_MODEL_V01','ready':body['ready'],
            'ready_status_sha256':s.sha(s.canonical(body)),'input_expires_at':body['input_expires_at'],
            'live_allowed':False,'backend_read_allowed':False,'mutation_permitted':False,'runtime_gate':False}
    except Exception:raise header.SafeError() from None


class PreparedInputFlow:
    def __init__(self,binding,input_seal,controller_seal,*,worker_pid,monotonic=time.monotonic,wall=lambda:datetime.now(timezone.utc)):
        need(type(binding) is Binding and type(input_seal) is bytes and len(input_seal)==32)
        need(type(controller_seal) is bytes and len(controller_seal)==32 and input_seal!=controller_seal)
        need(type(worker_pid) is int and worker_pid>0)
        self._binding=binding;self._input_seal=input_seal;self._controller_seal=controller_seal;self._pid=worker_pid
        self._mono=monotonic;self._wall=wall;self._lock=threading.RLock();self.done=threading.Event()
        start=monotonic();need(type(start) in (int,float) and math.isfinite(start) and start>=0)
        self._last=start;self._deadline=start+INPUT_HOLD_SECONDS;self._created_wall=utc(wall())
        self._state='WAITING_INPUT';self._keys={};self._latest=None;self._seq=0;self._bound=None;self._bound_deadline=None

    def __repr__(self):return '<PreparedInputFlow OFFLINE_MODEL credentials redacted>'

    def _terminal(self,state):
        self._keys.clear();self._latest=None;self._state=state;self.done.set()

    def _tick(self):
        if self._state in TERMINAL:return self._last
        try:
            at=self._mono();need(type(at) in (int,float) and math.isfinite(at) and at>=self._last)
            self._last=at
        except Exception:self._terminal('CLOCK_FAILED');return None
        if self._state not in TERMINAL and (at>=self._deadline or (self._bound_deadline is not None and at>=self._bound_deadline)):
            self._terminal('EXPIRED')
        return at

    def poll(self):
        with self._lock:self._tick();return self._state

    def submit(self,keys):
        with self._lock:
            self._tick();need(self._state=='WAITING_INPUT')
            result=header.check_keys(keys)
            if not result['accepted']:self._terminal('REJECTED');return result
            try:ready_wall=utc(self._wall())
            except Exception:self._terminal('CLOCK_FAILED');raise header.SafeError() from None
            self._keys=dict(keys);self._ready_wall=ready_wall;self._state='READY'
            return result

    def _sign(self,body,key):return {'body':body,'seal':hmac.new(key,s.canonical(body),'sha256').hexdigest()}

    def status(self,challenge,controller_pid):
        with self._lock:
            at=self._tick();need(nonce32(challenge) and type(controller_pid) is int and controller_pid>0)
            need(self._seq<2147483647)
            self._seq+=1
            body={'kind':'D1_INPUT_STATUS_OFFLINE_MODEL_V01','binding':asdict(self._binding),'worker_pid':self._pid,
              'controller_pid':controller_pid,'challenge':challenge,'sequence':self._seq,'state':self._state,
              'input_expires_at':(self._created_wall+timedelta(seconds=INPUT_HOLD_SECONDS)).isoformat(),
              'ready':self._state=='READY','provider_verified':False,'backend_read_allowed':False,
              'live_allowed':False,'mutation_permitted':False,'runtime_gate':False}
            packet=self._sign(body,self._input_seal)
            if self._state=='READY':
                try:status_wall=utc(self._wall())
                except Exception:self._terminal('CLOCK_FAILED');raise header.SafeError() from None
                self._latest=(s.sha(s.canonical(body)),challenge,controller_pid,at,status_wall)
            return packet

    def bind_execution(self,packet):
        """Models binding only: no real permit verification, secret export or D1."""
        try:return self._bind_execution(packet)
        except Exception:raise header.SafeError() from None

    def _bind_execution(self,packet):
        with self._lock:
            at=self._tick();need(self._state=='READY' and self._latest is not None)
            expected={'kind','binding','worker_pid','controller_pid','challenge','ready_status_sha256',
              'claim_sha256','owner_permit_sha256','issued_at','expires_at','source','live_allowed','runtime_gate'}
            need(type(packet) is dict and set(packet)=={'body','seal'} and type(packet['body']) is dict)
            body=packet['body'];need(set(body)==expected and len(s.canonical(body))<=4096)
            need(type(packet['seal']) is str and hmac.compare_digest(packet['seal'],hmac.new(self._controller_seal,s.canonical(body),'sha256').hexdigest()))
            need(body['kind']=='D1_EXECUTION_BINDING_OFFLINE_MODEL_V01' and body['source']=='SYNTHETIC_OFFLINE')
            need(body['live_allowed'] is False and body['runtime_gate'] is False)
            need(body['binding']==asdict(self._binding) and body['worker_pid']==self._pid)
            need(type(body['worker_pid']) is int and type(body['controller_pid']) is int)
            metadata_hash,challenge,controller_pid,status_at,status_wall=self._latest
            need(body['challenge']==challenge and body['controller_pid']==controller_pid and body['ready_status_sha256']==metadata_hash)
            need(0<=at-status_at<=LOCAL_READY_MAX_SECONDS)
            need(hex64(body['claim_sha256']) and hex64(body['owner_permit_sha256']))
            now=utc(self._wall());issued=s.stamp(body['issued_at']);expires=s.stamp(body['expires_at'])
            need(now>=self._ready_wall and self._ready_wall<=status_wall<=issued<=now<expires)
            need(timedelta(0)<expires-issued<=timedelta(seconds=EXECUTION_MAX_SECONDS))
            # Input lifetime is never extended by READY, binding or a wall-clock move.
            need(expires<=self._created_wall+timedelta(seconds=INPUT_HOLD_SECONDS))
            self._bound_deadline=min(self._deadline,at+(expires-now).total_seconds())
            self._bound=body['claim_sha256'];self._latest=None;self._state='BOUND'
            return {'kind':'D1_EXECUTION_BINDING_MODEL_RESULT_V01','bound':True,
              'provider_verified':False,'backend_read_allowed':False,'live_allowed':False,
              'mutation_permitted':False,'runtime_gate':False}

    def finish(self,claim_sha256):
        with self._lock:
            self._tick();need(self._state=='BOUND' and hex64(claim_sha256) and claim_sha256==self._bound)
            self._terminal('CONSUMED')  # No key export/transport handoff in this model.

    def cancel(self,input_id):
        with self._lock:
            need(input_id==self._binding.input_id)
            if self._state not in TERMINAL:self._terminal('CANCELLED')


class IdleWatchdog:
    """Clears the model's references on idle expiry, without network traffic."""
    def __init__(self,flow):
        need(type(flow) is PreparedInputFlow);self.flow=flow;self.wake_event=threading.Event()
        self.stopped=threading.Event();self._stop=threading.Event();self._thread=None

    def start(self):
        need(self._thread is None)
        def monitor():
            try:
                while not self._stop.is_set():
                    if self.flow.poll() in TERMINAL:break
                    self.wake_event.wait(0.5);self.wake_event.clear()
            finally:self.stopped.set()
        self._thread=threading.Thread(target=monitor,daemon=True);self._thread.start();return self

    def wake(self):self.wake_event.set()

    def close(self):
        self._stop.set();self.wake();
        if self._thread is not None:self._thread.join(2)
        self.flow.cancel(self.flow._binding.input_id)
