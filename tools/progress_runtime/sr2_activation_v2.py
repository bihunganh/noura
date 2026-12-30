"""Prepared SR2 operator. Default check only; no authorization is shipped.

MCP is driven by Codex/operator using reserved envelopes, not by this module.
Only local IPC sockets exist here. SDK child alone can reach the fixed DEV host
after a separate owner start and validated fresh admin receipts.
"""
from datetime import datetime, timezone, timedelta
import argparse
import ctypes as ct
from ctypes import wintypes as wt
import getpass
import hashlib
import hmac
import json
import os
from pathlib import Path
import secrets
import socket
import struct
import subprocess
import sys
import uuid
import warnings

import sr2_offline_contract as frozen

ROOT = Path(__file__).resolve().parents[2]
PACKAGE = ROOT/'docs/m3/PROGRESS_M3_SR2_ACTIVATION_PACKAGE_20261207.json'
SQL = ROOT/'tools/progress_runtime/sr2_v2_metadata.READONLY.sql'
ADMIN = ('PROJECT_PRE','EXACT34_PRE','EXACT34_POST','PROJECT_POST')
PROJECT = {'id':'wuhxwgbhioooibquvbrt','name':'noura-dev','region':'ap-southeast-1','status':'ACTIVE_HEALTHY'}
ALIASES = {'A':'hunganh@example.com','B':'dev-b@example.test'}
TARGET = 'https://wuhxwgbhioooibquvbrt.supabase.co'
REQUIRED = {
 'tools/progress_runtime/sr2_activation_v2.py','tools/progress_runtime/test_sr2_activation_v2.py',
 'tools/progress_runtime/sr2_v2_metadata.READONLY.sql',
 'test/runtime/support/progress_sdk_sr2_runner_v02.dart','test/runtime/support/progress_sr2_journal_v02.dart',
 'test/runtime/support/progress_sr2_admission_v02.dart','test/runtime/progress_sdk_sr2_prepared_v02_test.dart',
 'test/features/progress/progress_sdk_sr2_runner_v02_test.dart',
 'lib/features/progress/application/progress_controller.dart','lib/features/progress/application/progress_protocol.dart',
 'lib/features/progress/data/supabase_progress_gateway.dart','lib/features/workout/data/supabase_workout_session_source.dart',
 'pubspec.yaml','pubspec.lock','docs/m3/PROGRESS_M3_SDK_READ_SCOPE_20261207.json',
 'tools/progress_runtime/sr2_offline_contract.py','docs/m3/PROGRESS_M3_SR2_PREPARED_SDK_PACKAGE_20261207.json',
 'docs/m3/PROGRESS_M3_SR2_ACTIVATION_REVIEW_PACKET_20261207.txt',
}


class Stop(Exception):
    def __init__(self): super().__init__('SR2V2_STOP_REDACTED_NO_RETRY')


def need(ok):
    if not ok: raise Stop()


def canonical(x): return json.dumps(x,sort_keys=True,separators=(',',':'),ensure_ascii=True,allow_nan=False).encode()
def sha(x): return hashlib.sha256(x).hexdigest()
def digest(p): return sha(Path(p).read_bytes())
def stamp(s):
    value=datetime.fromisoformat(s.replace('Z','+00:00'));need(value.tzinfo is not None)
    return value.astimezone(timezone.utc)
def now(): return datetime.now(timezone.utc)


def decode(data):
    def pairs(items):
        result={}
        for k,v in items: need(k not in result);result[k]=v
        return result
    def bad(_): raise Stop()
    try: return json.loads(data.decode('utf-8-sig'),object_pairs_hook=pairs,parse_constant=bad)
    except Exception: raise Stop() from None


def read(p): return decode(Path(p).read_bytes())
def write_new(p,value):
    with Path(p).open('xb') as f:
        f.write(canonical(value));f.flush();os.fsync(f.fileno())


def check_package():
    frozen.check()  # Source-only checks of consumed B2/SR evidence, never Auth.
    p=read(PACKAGE)
    need(p['kind']=='NOURA_SR2_ACTIVATION_PREPARED_V2' and p['target']==TARGET)
    need(p['budget']==frozen.BUDGET and p['owners']=={
        'A':'618d36e7-fbef-4ae2-91f4-48f05e3e9a1e','B':'5effae06-c2c7-4d3a-b9fe-bec8f25ee050'})
    need(p['status']=='PREPARED_PENDING_OWNER_REVIEW' and p['owner_start_approved'] is False
         and p['Flutter_write_gate'] is False and p['Storage_allowed'] is False)
    need(str(uuid.UUID(p['planned_run_id']))==p['planned_run_id'])
    need(set(p['source_sha256'])==set(p['required_sources'])==REQUIRED)
    need(len(p['protected_source_sha256'])==644)
    need(all(p['source_sha256'].get(rel,old)==old for rel,old in p['protected_source_sha256'].items()))
    for rel,d in {**p['protected_source_sha256'],**p['source_sha256']}.items():
        path=(ROOT/rel).resolve();need(path.is_relative_to(ROOT.resolve()) and digest(path)==d)
    for rel,d in p['original_runtime_sha256'].items():
        path=(frozen.ORIGIN/rel).resolve();need(path.is_relative_to(frozen.ORIGIN.resolve()) and digest(path)==d)
    for path,d in {**p['original_evidence_sha256'],**p['toolchain_sha256']}.items():need(digest(path)==d)
    need(p['metadata_query_sha256']==digest(SQL))
    need(subprocess.check_output(['git','branch','--show-current'],cwd=ROOT).strip()==b'feat/m3-completion-20261207')
    need(subprocess.check_output(['git','rev-parse','HEAD'],cwd=ROOT).strip()==b'baa327057527ba9c3648e0a270e02e3f05b132f7')
    need(not subprocess.check_output(['git','diff','--cached','--name-only'],cwd=ROOT).strip())
    return p


def run_root(p):
    return Path(os.environ['LOCALAPPDATA'])/'NouraAI/validation/m3-sdk-sr2-v2'/p['planned_run_id']


def permit(p,postflight=False):
    """No flag, credentials or old approval can substitute for a fresh start."""
    path=Path(os.environ['LOCALAPPDATA'])/'NouraAI/validation/m3-sdk-sr2-v2-authorizations'/(p['planned_run_id']+'.json')
    a=read(path)
    need(set(a)=={'kind','run_id','package_sha256','owner_start_approved','owner_statement','m2_idle','issued_at','expires_at'})
    need(a['kind']=='NOURA_SR2V2_FRESH_OWNER_START' and a['run_id']==p['planned_run_id']
         and a['package_sha256']==digest(PACKAGE) and a['owner_start_approved'] is True
         and a['m2_idle'] is True and type(a['owner_statement']) is str and bool(a['owner_statement'].strip()))
    issued,expires=stamp(a['issued_at']),stamp(a['expires_at'])
    need(issued<=now() and (postflight or now()<expires) and timedelta(0)<expires-issued<=timedelta(minutes=30))
    return a


def dpapi(data,protect):
    need(os.name=='nt' and len(data)<=4096)
    class Blob(ct.Structure): _fields_=[('length',wt.DWORD),('data',ct.POINTER(ct.c_ubyte))]
    buf=(ct.c_ubyte*len(data)).from_buffer_copy(data);source=Blob(len(data),buf);out=Blob()
    dll=ct.WinDLL('crypt32',use_last_error=True)
    fn=dll.CryptProtectData if protect else dll.CryptUnprotectData
    fn.argtypes=[ct.POINTER(Blob),ct.c_void_p,ct.c_void_p,ct.c_void_p,ct.c_void_p,wt.DWORD,ct.POINTER(Blob)]
    fn.restype=wt.BOOL
    need(fn(ct.byref(source),None,None,None,None,1,ct.byref(out)))
    try:return ct.string_at(out.data,out.length)
    finally:
        kernel=ct.WinDLL('kernel32');kernel.LocalFree.argtypes=[ct.c_void_p];kernel.LocalFree(out.data)


class Broker:
    def __init__(self,root,p,key): self.root,self.p,self.key=Path(root),p,key

    @classmethod
    def create(cls,p):
        permit(p);check_package()
        root=run_root(p);root.mkdir(parents=True,exist_ok=False)
        key=secrets.token_bytes(32)
        write_new(root/'claim.json',{'kind':'SR2V2_ADMIN_ONESHOT','run_id':p['planned_run_id'],
                 'package_sha256':digest(PACKAGE),'nonce':secrets.token_hex(32)})
        with (root/'seal.dpapi').open('xb') as f:
            f.write(dpapi(key,True));f.flush();os.fsync(f.fileno())
        return cls(root,p,key)

    @classmethod
    def open(cls,p,postflight=False):
        permit(p,postflight);check_package();root=run_root(p);c=read(root/'claim.json')
        need(c['run_id']==p['planned_run_id'] and c['package_sha256']==digest(PACKAGE))
        return cls(root,p,dpapi((root/'seal.dpapi').read_bytes(),False))

    def sealed(self,slot):
        obj=read(self.root/(slot+'.reply.json'));body=obj['body']
        need(hmac.compare_digest(obj['seal'],hmac.new(self.key,canonical(body),'sha256').hexdigest()))
        need(body['slot']==slot and body['run_id']==self.p['planned_run_id'] and body['package_sha256']==digest(PACKAGE))
        need(body['claim_sha256']==digest(self.root/'claim.json'))
        request_sha=sha(canonical(read(self.root/(slot+'.reserved.json'))))
        need(body['request_sha256']==request_sha==read(self.root/(slot+'.dispatched.json'))['request_sha256'])
        return body

    def request(self,slot):
        need(slot in ADMIN and not (self.root/(slot+'.reserved.json')).exists())
        i=ADMIN.index(slot)
        if i and slot!='PROJECT_POST': self.sealed(ADMIN[i-1])
        if slot=='PROJECT_POST': need((self.root/'EXACT34_POST.dispatched.json').exists())
        if i>=2: need((self.root/'launcher-status.json').exists())
        else: need(not (self.root/'unknown.json').exists())
        request={'slot':slot,'tool':'get_project' if slot.startswith('PROJECT') else 'execute_sql',
                 'arguments':{'project_id':PROJECT['id']},'run_id':self.p['planned_run_id']}
        if request['tool']=='execute_sql': request['arguments']['query']=SQL.read_bytes().decode('utf-8')
        write_new(self.root/(slot+'.reserved.json'),request)
        # Must be acknowledged BEFORE the external MCP call. Reserving is also
        # conservatively consuming the slot; there is no retry API.
        write_new(self.root/(slot+'.dispatched.json'),{'slot':slot,'request_sha256':sha(canonical(request))})
        return request

    def accept(self,slot,raw):
        try:
            need(slot in ADMIN and (self.root/(slot+'.dispatched.json')).exists()
                 and not (self.root/(slot+'.reply.json')).exists())
            body={'slot':slot,'run_id':self.p['planned_run_id'],'package_sha256':digest(PACKAGE),
                  'claim_sha256':digest(self.root/'claim.json'),
                  'request_sha256':sha(canonical(read(self.root/(slot+'.reserved.json')))),
                  'raw_reply_sha256':sha(canonical(raw))}
            need(len(canonical(raw))<=2097152 and not (type(raw) is dict and raw.get('isError') is True))
            _,_,_,sr=frozen.frozen_inputs()
            value=sr.c.unwrap(raw)
            if slot.startswith('PROJECT'):
                need(type(value) is dict and {k:value[k] for k in PROJECT}==PROJECT)
                body['project']=PROJECT
                if slot=='PROJECT_POST':
                    after=self.sealed('EXACT34_POST');before=self.sealed('EXACT34_PRE')
                    need(after['stable_sha256']==before['stable_sha256'] and stamp(after['observed_at'])>stamp(before['observed_at']))
            else:
                need(type(value) is list and len(value)==1 and set(value[0])=={'sdk_read_metadata','aliases_match','media_absent'})
                row=value[0];need(row['aliases_match'] is True and row['media_absent'] is True)
                meta={'evidence_kind':'MCP_READONLY_M3_SDK_READ_METADATA','stage':'pre' if slot.endswith('PRE') else 'post',
                      'project':PROJECT,'database':row['sdk_read_metadata']}
                # Frozen exact34 schema/migration/owner/namespace oracle, not count-only.
                sr.metadata(meta,meta['stage'])
                body.update(observed_at=meta['database']['observed_at'],stable_sha256=sha(sr.stable(meta).encode()),
                            aliases_match=True,media_absent=True)
                if slot=='EXACT34_POST':
                    before=self.sealed('EXACT34_PRE')
                    need(body['stable_sha256']==before['stable_sha256'] and stamp(body['observed_at'])>stamp(before['observed_at']))
            write_new(self.root/(slot+'.reply.json'),{'body':body,'seal':hmac.new(self.key,canonical(body),'sha256').hexdigest()})
            return body
        except Exception:
            try:write_new(self.root/'unknown.json',{'status':'ADMIN_UNKNOWN_OR_INVALID_NO_RETRY','slot':slot})
            except Exception:pass
            raise Stop() from None

    def preflight(self):
        self.sealed('PROJECT_PRE');proof=self.sealed('EXACT34_PRE')
        need(not (self.root/'unknown.json').exists())
        need(-timedelta(seconds=30)<=now()-stamp(proof['observed_at'])<=timedelta(minutes=5))
        return proof


def credentials(reader,interactive):
    need(interactive)  # checked before any prompt; getpass fallback is an error
    result={}
    with warnings.catch_warnings():
        warnings.simplefilter('error',getpass.GetPassWarning)
        key=reader('DEV publishable key (hidden): ')
        need(type(key) is str and key.startswith('sb_publishable_') and len(key)>15 and not any(c.isspace() for c in key))
        result['public_key']=key
        for role,email in ALIASES.items():
            supplied=reader(role+' '+email+' email (hidden): ').strip().casefold()
            password=reader(role+' password (hidden, not trimmed): ')
            need(supplied==email and type(password) is str and 0<len(password)<=4096)
            result[role]={'email':email,'password':password}
    need(len(canonical(result))<=16384)
    return result


def send_frame(sock,value):
    data=canonical(value);need(len(data)<=16384);sock.sendall(struct.pack('!I',len(data))+data)
def receive_frame(sock):
    def receive(n):
        out=bytearray()
        while len(out)<n:
            part=sock.recv(n-len(out));need(bool(part));out.extend(part)
        return bytes(out)
    size=struct.unpack('!I',receive(4))[0];need(0<size<=16384)
    return decode(receive(size))


def process_parents():
    need(os.name=='nt')
    class Entry(ct.Structure):
        _fields_=[('size',wt.DWORD),('usage',wt.DWORD),('pid',wt.DWORD),('heap',ct.c_size_t),
                  ('module',wt.DWORD),('threads',wt.DWORD),('parent',wt.DWORD),
                  ('priority',wt.LONG),('flags',wt.DWORD),('exe',wt.WCHAR*260)]
    k=ct.WinDLL('kernel32',use_last_error=True)
    k.CreateToolhelp32Snapshot.argtypes=[wt.DWORD,wt.DWORD];k.CreateToolhelp32Snapshot.restype=wt.HANDLE
    for name in ('Process32FirstW','Process32NextW'):
        getattr(k,name).argtypes=[wt.HANDLE,ct.POINTER(Entry)];getattr(k,name).restype=wt.BOOL
    k.CloseHandle.argtypes=[wt.HANDLE]
    handle=k.CreateToolhelp32Snapshot(2,0);need(handle!=ct.c_void_p(-1).value)
    result={};entry=Entry();entry.size=ct.sizeof(entry)
    try:
        ok=k.Process32FirstW(handle,ct.byref(entry))
        while ok:
            result[entry.pid]=entry.parent;ok=k.Process32NextW(handle,ct.byref(entry))
        return result
    finally:k.CloseHandle(handle)


def descendant(child,parent,parents):
    seen=set()
    while child not in seen and child in parents and len(seen)<64:
        seen.add(child);child=parents[child]
        if child==parent:return True
    return False


def peer_pid(peer_port,server_port):
    """Map local TCP client port to actual Windows PID, not self-reported PID."""
    need(os.name=='nt')
    class Row(ct.Structure):
        _fields_=[(s,wt.DWORD) for s in ('state','local_address','local_port','remote_address','remote_port','pid')]
    dll=ct.WinDLL('iphlpapi');fn=dll.GetExtendedTcpTable
    fn.argtypes=[ct.c_void_p,ct.POINTER(wt.DWORD),wt.BOOL,wt.ULONG,ct.c_int,wt.ULONG];fn.restype=wt.DWORD
    size=wt.DWORD();need(fn(None,ct.byref(size),False,2,5,0)==122)
    buffer=ct.create_string_buffer(size.value);need(fn(buffer,ct.byref(size),False,2,5,0)==0)
    count=wt.DWORD.from_buffer(buffer).value
    for i in range(count):
        row=Row.from_buffer(buffer,4+i*ct.sizeof(Row))
        if socket.ntohs(row.local_port&65535)==peer_port and socket.ntohs(row.remote_port&65535)==server_port:
            return row.pid
    raise Stop()


def child_check(p,broker,sdk_pid):
    permit(p);check_package();broker.preflight()
    marker=read(broker.root/'started.json');launch=read(broker.root/'launch-intent.json')
    need(marker=={'kind':'SR2V2_CHILD_STARTED','run_id':p['planned_run_id'],'pid':sdk_pid})
    need(type(sdk_pid) is int and sdk_pid>0 and descendant(sdk_pid,launch['pid'],process_parents()))
    need(not (broker.root/'child-result.json').exists())
    need(stamp(permit(p)['expires_at'])-now()>=timedelta(minutes=12))
    return {'kind':'SR2V2_VALIDATED_BROKER_ADMISSION','run_id':p['planned_run_id'],
            'root':str(broker.root),'endpoint':TARGET,'m2_idle':True,
            'expires_at':read_authorization(p)['expires_at'],'preflight_sha256':digest(broker.root/'EXACT34_PRE.reply.json')}


def read_authorization(p):return permit(p)


class OwnedJob:
    """Kill verified owned SDK processes on timeout, never system-wide taskkill."""
    def __init__(self):
        need(os.name=='nt')
        class Basic(ct.Structure):
            _fields_=[('user',ct.c_longlong),('job',ct.c_longlong),('flags',wt.DWORD),
                      ('minimum',ct.c_size_t),('maximum',ct.c_size_t),('active',wt.DWORD),
                      ('affinity',ct.c_size_t),('priority',wt.DWORD),('scheduling',wt.DWORD)]
        class IO(ct.Structure): _fields_=[(k,ct.c_ulonglong) for k in ('r','w','o','rb','wb','ob')]
        class Extended(ct.Structure): _fields_=[('basic',Basic),('io',IO),('process_memory',ct.c_size_t),
                     ('job_memory',ct.c_size_t),('peak_process',ct.c_size_t),('peak_job',ct.c_size_t)]
        self.k=ct.WinDLL('kernel32',use_last_error=True)
        k=self.k;k.CreateJobObjectW.argtypes=[ct.c_void_p,wt.LPCWSTR];k.CreateJobObjectW.restype=wt.HANDLE
        k.SetInformationJobObject.argtypes=[wt.HANDLE,ct.c_int,ct.c_void_p,wt.DWORD];k.SetInformationJobObject.restype=wt.BOOL
        k.AssignProcessToJobObject.argtypes=[wt.HANDLE,wt.HANDLE];k.AssignProcessToJobObject.restype=wt.BOOL
        k.IsProcessInJob.argtypes=[wt.HANDLE,wt.HANDLE,ct.POINTER(wt.BOOL)];k.IsProcessInJob.restype=wt.BOOL
        k.OpenProcess.argtypes=[wt.DWORD,wt.BOOL,wt.DWORD];k.OpenProcess.restype=wt.HANDLE
        k.TerminateJobObject.argtypes=[wt.HANDLE,wt.UINT];k.CloseHandle.argtypes=[wt.HANDLE]
        self.handle=k.CreateJobObjectW(None,None);need(bool(self.handle))
        limits=Extended();limits.basic.flags=0x2000
        need(k.SetInformationJobObject(self.handle,9,ct.byref(limits),ct.sizeof(limits)))

    def assign(self,pid):
        handle=self.k.OpenProcess(0x0100|0x0001|0x1000,False,pid);need(bool(handle))
        try:need(self.k.AssignProcessToJobObject(self.handle,handle))
        finally:self.k.CloseHandle(handle)

    def contains(self,pid):
        handle=self.k.OpenProcess(0x1000,False,pid);need(bool(handle));value=wt.BOOL()
        try:need(self.k.IsProcessInJob(handle,self.handle,ct.byref(value)));return bool(value.value)
        finally:self.k.CloseHandle(handle)

    def close(self):
        self.k.TerminateJobObject(self.handle,1);self.k.CloseHandle(self.handle)


def finalize(broker):
    """Does not require an unexpired start to perform local postflight review."""
    pre=broker.sealed('EXACT34_PRE');post=broker.sealed('EXACT34_POST');broker.sealed('PROJECT_POST')
    need(pre['stable_sha256']==post['stable_sha256'] and stamp(post['observed_at'])>stamp(pre['observed_at']))
    result=read(broker.root/'child-result.json');launch=read(broker.root/'launcher-status.json')
    need(launch['child_exit']==0 and result['run_id']==broker.p['planned_run_id'])
    need(result['status']=='AWAITING_ADMIN_POSTFLIGHT' and result['evidence_kind']=='LIVE_SDK_READ_HTTP')
    need(result['cases']=={f'SR{i:02}':'PASS' for i in range(1,9)})
    _,plan=frozen.check();trace=result['request_trace'];need(len(trace)==18)
    for step,entry in zip(plan[2:20],trace):
        need(entry['request_id']==step['id'] and entry['actor']==step['actor']
             and type(entry['http_status']) is int and entry['http_status']==step['expected']
             and entry['binding']=='VERIFIED')
    need(set(result['cleanup'].values())=={'LOCAL_REQUEST_ACCEPTED_NOT_REVOKE_PROOF'})
    states=result['journal']['states']
    need(len(states)==20 and all(states[f'SRQ{i:02}']=='VERIFIED' for i in range(1,19)))
    need(result['flutter_write_gate'] is False and result['pending_writes']==0 and result['storage_operations']==0)
    need(result['old_expired_attempt_retired'] is False)
    # Validate immutable child journal, not only a self-reported summary.
    observed={}
    events=sorted((broker.root/'sdk-journal').glob('[0-9][0-9][0-9].json'))
    need(len(events)==74)
    for i,path in enumerate(events):
        event=read(path);need(event['seq']==i and event['evidence']=='PREPARED_BROKER_BOUND_SDK')
        observed[event['slot']]=event['state']
        if i<2:need(event['slot']==ADMIN[i] and event['state']=='VERIFIED_BROKER_ADMIN')
        else:
            step=plan[2+(i-2)//4];offset=(i-2)%4
            need(event['slot']==step['id'] and event['state']==
                 ('RESERVED_BEFORE_SOCKET','DISPATCHED_ONCE','HTTP_OBSERVED_UNVERIFIED','VERIFIED')[offset])
            if offset==2:need(event['http_status']==step['expected'])
    need(observed==states)
    value={'kind':'SR2V2_FINALIZED_READONLY_RESULT','status':'PASS_SDK8_EXACT34','run_id':broker.p['planned_run_id'],
           'child_result_sha256':digest(broker.root/'child-result.json'),'preflight_sha256':digest(broker.root/'EXACT34_PRE.reply.json'),
           'postflight_sha256':digest(broker.root/'EXACT34_POST.reply.json'),'Flutter_write_gate':False,'M3':'PARTIAL'}
    write_new(broker.root/'finalized.json',value);return value


def credential_feed(p):
    broker=Broker.open(p);sdk_pid=os.getppid();admission=child_check(p,broker,sdk_pid)
    endpoint=read(broker.root/'credential-endpoint.json')
    need(type(endpoint['port']) is int and 0<endpoint['port']<65536)
    with socket.create_connection(('127.0.0.1',endpoint['port']),timeout=15) as sock:
        send_frame(sock,{'run_id':p['planned_run_id'],'sdk_pid':sdk_pid,'helper_pid':os.getpid()})
        payload=receive_frame(sock)
    need(payload['run_id']==p['planned_run_id'])
    return {**payload,'admission':admission}


def _launch_child(p,broker,fields):
    env={k:v for k,v in os.environ.items() if not any(s in k.upper() for s in ('NOURA','SUPABASE','PASSWORD','TOKEN','SECRET'))}
    env.update(NOURA_SR2V2_ENTRY='owner-start-file-required',NOURA_SR2V2_RUN=p['planned_run_id'])
    cmd=['C:/flutter/bin/flutter.bat','--suppress-analytics','--no-version-check','test','--no-pub','test/runtime/progress_sdk_sr2_prepared_v02_test.dart']
    child=None;job=OwnedJob();code=-1
    try:
        with socket.socket() as listener:
            listener.bind(('127.0.0.1',0));listener.listen(1);listener.settimeout(90)
            write_new(broker.root/'credential-endpoint.json',{'port':listener.getsockname()[1]})
            write_new(broker.root/'launch-reserved.json',{'run_id':p['planned_run_id'],'status':'NO_RETRY'})
            try:
                child=subprocess.Popen(cmd,cwd=ROOT,env=env,stdin=subprocess.DEVNULL,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,creationflags=subprocess.CREATE_NO_WINDOW)
                job.assign(child.pid)
                write_new(broker.root/'launch-intent.json',{'run_id':p['planned_run_id'],'pid':child.pid})
                conn,peer=listener.accept()
                with conn:
                    conn.settimeout(15);hello=receive_frame(conn)
                    need(set(hello)=={'run_id','sdk_pid','helper_pid'} and hello['run_id']==p['planned_run_id'])
                    need(peer[0]=='127.0.0.1' and peer_pid(peer[1],listener.getsockname()[1])==hello['helper_pid'])
                    need(descendant(hello['helper_pid'],hello['sdk_pid'],process_parents()))
                    need(job.contains(hello['helper_pid']) and job.contains(hello['sdk_pid']))
                    child_check(p,broker,hello['sdk_pid'])
                    write_new(broker.root/'credentials-consumed.json',{'run_id':p['planned_run_id'],'status':'ONE_USE_DELIVERY_INTENT'})
                    send_frame(conn,{'run_id':p['planned_run_id'],'credentials':fields})
                fields.clear()
                code=child.wait(timeout=720)
            except Exception:
                if child is not None:
                    child.kill()
                    try:child.wait(timeout=10)
                    except Exception:pass
                code=-1
    finally:job.close()
    return code


def launch(p):
    permit(p);broker=Broker.open(p);broker.preflight()
    need(not (broker.root/'credential-input-intent.json').exists())
    write_new(broker.root/'credential-input-intent.json',{'run_id':p['planned_run_id'],'status':'ONE_USE_INPUT_NO_RETRY'})
    fields={};code=-1
    try:
        fields=credentials(getpass.getpass,sys.stdin.isatty())
        permit(p);check_package();broker.preflight()
        code=_launch_child(p,broker,fields)
    except Exception:code=-1
    finally:
        fields.clear()
        # Also record pre-Auth input/job/setup failures, so reserved readonly
        # postflight remains available. A disk failure still requires external
        # reconciliation; never forge a durable launcher status.
        write_new(broker.root/'launcher-status.json',{'run_id':p['planned_run_id'],'child_exit':code,
                  'admin_postflight_required':True,'automatic_retry':False})
    return {'status':'RETURN_FOR_ADMIN_POSTFLIGHT','child_exit':code,'automatic_retry':False}


def main(argv=None):
    class Quiet(argparse.ArgumentParser):
        def error(self,_):self.exit(2,'SR2V2_INPUT_REJECTED_REDACTED\n')
    parser=Quiet();m=parser.add_mutually_exclusive_group()
    m.add_argument('--check',action='store_true');m.add_argument('--plan',action='store_true')
    m.add_argument('--begin',action='store_true');m.add_argument('--launch',action='store_true')
    m.add_argument('--admin-request',choices=ADMIN);m.add_argument('--admin-accept',choices=ADMIN)
    m.add_argument('--credential-feed',action='store_true');m.add_argument('--finalize',action='store_true');a=parser.parse_args(argv)
    try:
        p=check_package()
        if a.begin: result={'status':'ADMIN_CLAIMED_NO_RETRY','run_id':Broker.create(p).p['planned_run_id']}
        elif a.admin_request:result=Broker.open(p,postflight=a.admin_request.endswith('POST')).request(a.admin_request)
        elif a.admin_accept:
            permit(p,postflight=a.admin_accept.endswith('POST'))
            data=sys.stdin.buffer.read(2097153);need(len(data)<=2097152)
            result=Broker.open(p,postflight=a.admin_accept.endswith('POST')).accept(a.admin_accept,decode(data))
        elif a.launch:result=launch(p)
        elif a.credential_feed:result=credential_feed(p)
        elif a.finalize:result=finalize(Broker.open(p,postflight=True))
        else:result={'status':'PREPARED_SOURCE_CHECK_PASS','owner_start_approved':False,
                     'requests':22,'budget':p['budget'],'run_id':p['planned_run_id']}
        print(json.dumps(result));return 0
    except Exception:
        print('SR2V2_STOP_REDACTED_PRESERVE_EVIDENCE_NO_RETRY',file=sys.stderr);return 2


if __name__=='__main__':raise SystemExit(main())
