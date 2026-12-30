"""Injectable hidden-reader port + RAM worker. Offline synthetic integration.

There is no default getpass reader, provider transport or real-key CLI mode.
Callers must inject a reader; tests inject fixed fixture strings only.
"""
from datetime import datetime,timezone,timedelta
import getpass
import math
import os
import re
import threading
import time
import warnings

import d1_integration_offline_v01 as integrated
import d1_header_input_offline_v01 as header

need = integrated.need
TERMINAL = {'CLOSED','REJECTED','CANCELLED','EXPIRED','PARENT_GONE','CLOCK_FAILED'}
FLAGS = {'provider_verified':False,'backend_read_allowed':False,'mutation_permitted':False,
         'live_allowed':False,'runtime_gate':False,'real_key_input':False}
HTTP_SLOTS = {'REST_CONFIG_PRE','STORAGE_CONFIG_PRE','BUCKET_PRE','BUCKET_VERIFY',
              'REST_CONFIG_POST','STORAGE_CONFIG_POST','BUCKET_POST'}
PROMPTS = ('Existing Management PAT (hidden): ','Existing DEV Storage server key (hidden): ')


def utcnow():return datetime.now(timezone.utc)


class KeyWorker:
    def __init__(self,run,capsule_sha256,scope_sha256,*,parent_pid,worker_pid=None,
                 monotonic=time.monotonic,wall=utcnow,parent_alive=lambda:True):
        need(type(run) is str and re.fullmatch(r'SYNTHETIC-[A-Za-z0-9_-]{1,80}',run) is not None)
        need(all(type(x) is str and re.fullmatch('[0-9a-f]{64}',x) for x in (capsule_sha256,scope_sha256)))
        need(type(parent_pid) is int and parent_pid>0)
        self.run=run;self.capsule_sha=capsule_sha256;self.scope_sha=scope_sha256
        self.parent_pid=parent_pid;self.worker_pid=os.getpid() if worker_pid is None else worker_pid
        need(type(self.worker_pid) is int and self.worker_pid>0)
        self._mono=monotonic;self._wall=wall;self._parent_alive=parent_alive;self._lock=threading.RLock()
        at=monotonic();need(type(at) in (int,float) and math.isfinite(at) and at>=0)
        self._last=at;self._deadline=at+3600;self._bound_deadline=None
        self._created=wall();need(self._created.tzinfo is not None)
        self._state='WAITING_INPUT';self._keys={};self._status_seq=0;self._ready=None;self._binding=None
        self._used=set();self._input_code='NOT_COLLECTED'

    def __repr__(self):return '<NOURA KeyWorker OFFLINE credentials redacted>'

    def _clear(self,state):
        self._keys.clear();self._ready=None;self._binding=None;self._state=state

    def poll(self):
        with self._lock:
            if self._state in TERMINAL:return self._state
            try:
                at=self._mono();need(type(at) in (int,float) and math.isfinite(at) and at>=self._last)
                self._last=at
                if not self._parent_alive():self._clear('PARENT_GONE')
                elif at>=self._deadline or (self._bound_deadline is not None and at>=self._bound_deadline):self._clear('EXPIRED')
            except Exception:self._clear('CLOCK_FAILED')
            return self._state

    def collect_hidden(self,reader,*,tty):
        """Reader adapter; fake callbacks exercise this path without a real prompt.

        Fail closed on no-TTY and echo-fallback warnings. No normalization of keys.
        Cancellation/expiry while an injected reader blocks cannot resurrect state.
        """
        keys={}
        with self._lock:
            need(self.poll()=='WAITING_INPUT')
            if tty is not True:self._input_code='NO_TTY';self._clear('REJECTED');return self.status('0'*32)
            need(callable(reader));self._state='COLLECTING'
        try:
            with warnings.catch_warnings():
                warnings.simplefilter('error',getpass.GetPassWarning)
                for name,prompt in zip(('management','storage'),PROMPTS,strict=True):
                    keys[name]=reader(prompt)
                    with self._lock:need(self.poll()=='COLLECTING')
            verdict=header.check_keys(keys)
            with self._lock:
                need(self.poll()=='COLLECTING')
                self._input_code=verdict['code']
                if verdict['accepted']:
                    self._keys=dict(keys);self._state='READY'
                else:self._clear('REJECTED')
        except (Exception,KeyboardInterrupt):
            with self._lock:
                if self.poll() not in TERMINAL:self._input_code='READER_REJECTED';self._clear('REJECTED')
        finally:keys.clear()
        return self.status('0'*32)

    def collect_synthetic(self):
        values=iter(('sbp_FAKE_daf093','sb_secret_FAKE_daf093'))
        return self.collect_hidden(lambda _:next(values),tty=True)

    def status(self,challenge):
        need(type(challenge) is str and re.fullmatch('[0-9a-f]{32}',challenge) is not None)
        with self._lock:
            self.poll();self._status_seq+=1
            body={'kind':'NOURA_KEY_WORKER_STATUS_OFFLINE_V01','run':self.run,
                'capsule_sha256':self.capsule_sha,'scope_sha256':self.scope_sha,
                'parent_pid':self.parent_pid,'worker_pid':self.worker_pid,'challenge':challenge,
                'sequence':self._status_seq,'state':self._state,'input_code':self._input_code,
                'input_expires_at':(self._created+timedelta(seconds=3600)).isoformat(),**FLAGS}
            if self._state=='READY':self._ready=(integrated.observer.digest(body),challenge,self._last,self._wall())
            return body

    def bind(self,admission):
        with self._lock:
            need(self.poll()=='READY' and self._ready is not None)
            need(type(admission) is dict and set(admission)=={'kind','run','capsule_sha256','scope_sha256',
                'parent_pid','worker_pid','challenge','ready_sha256','metadata_sha256','metadata_observed_at',
                'issued_at','expires_at','live_allowed'})
            need(admission['kind']=='SYNTHETIC_WORKER_ADMISSION_ONLY' and admission['live_allowed'] is False)
            for key,value in [('run',self.run),('capsule_sha256',self.capsule_sha),('scope_sha256',self.scope_sha),
                              ('parent_pid',self.parent_pid),('worker_pid',self.worker_pid)]:
                need(integrated.observer.same(admission[key],value))
            digest,challenge,at,ready_wall=self._ready
            need(admission['challenge']==challenge and admission['ready_sha256']==digest and 0<=self._last-at<=30)
            need(type(admission['metadata_sha256']) is str and re.fullmatch('[0-9a-f]{64}',admission['metadata_sha256']))
            observed=integrated.observer.stamp(admission['metadata_observed_at']);now=self._wall()
            issued=integrated.observer.stamp(admission['issued_at']);end=integrated.observer.stamp(admission['expires_at'])
            need(-timedelta(seconds=30)<=now-observed<=timedelta(seconds=300))
            need(self._created<=ready_wall<=issued<=now<end and timedelta(0)<end-issued<=timedelta(seconds=1800))
            need(end<=self._created+timedelta(seconds=3600))
            self._bound_deadline=min(self._deadline,self._last+(end-now).total_seconds())
            self._binding=dict(admission);self._ready=None;self._state='BOUND'
            return {'kind':'NOURA_WORKER_BOUND_OFFLINE_V01','bound':True,'metadata_sha256':admission['metadata_sha256'],**FLAGS}

    def http_observation(self,slot,request_sha256,metadata_sha256):
        """In-process synthetic response; keys are never returned or sent anywhere."""
        with self._lock:
            need(self.poll()=='BOUND' and slot in HTTP_SLOTS and slot not in self._used)
            need(type(request_sha256) is str and re.fullmatch('[0-9a-f]{64}',request_sha256))
            need(metadata_sha256==self._binding['metadata_sha256'])
            if not slot.endswith('POST'):
                age=self._wall()-integrated.observer.stamp(self._binding['metadata_observed_at'])
                need(-timedelta(seconds=30)<=age<=timedelta(seconds=300))
            need(header.check_keys(self._keys)['accepted'])
            self._used.add(slot)  # Failure after this point never renews the slot.
            from d1_readonly_test_fixtures_v01 import http
            result=http(slot)
            need(self.poll()=='BOUND')
            return {'kind':'NOURA_WORKER_HTTP_OBSERVATION_OFFLINE_V01','run':self.run,'slot':slot,
                'request_sha256':request_sha256,'metadata_sha256':metadata_sha256,'result':result,**FLAGS}

    def close(self):
        with self._lock:self._clear('CLOSED')
        return {'kind':'NOURA_WORKER_CLOSED_OFFLINE_V01',**FLAGS}
