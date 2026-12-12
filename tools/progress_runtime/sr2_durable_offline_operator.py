"""Durable synthetic SR2 operator, NOT an Auth entry point or live permit.

Only OfflineResponseTape is accepted; no HTTP/SDK client or credential input.
Journals are restricted to explicitly named synthetic OS-temp directories.
Consumed/failing journals can be inspected, never reopened for dispatch.
"""
import argparse
from copy import deepcopy
import hashlib
import json
import os
from pathlib import Path
import tempfile
import uuid

import sr2_offline_contract as contract
_FACTORY_TOKEN=object()

class Stopped(Exception):
    def __init__(self): super().__init__('SR2_SYNTHETIC_OPERATOR_STOPPED')

def need(ok):
    if not ok: raise Stopped()

def canonical(value):return json.dumps(value,sort_keys=True,separators=(',',':'),ensure_ascii=True)
def hash_value(value):return hashlib.sha256(canonical(value).encode()).hexdigest()

def temp_parent(path):
    path=Path(path)
    need(path.is_dir() and not path.is_symlink())
    resolved=path.resolve();system_temp=Path(tempfile.gettempdir()).resolve()
    need(resolved.parent==system_temp and resolved.name.startswith('noura-sr2-offline-'))
    return resolved

def write_once(path,value):
    # Never replace an existing file. Partial writes remain consumed evidence.
    with path.open('x',encoding='utf-8',newline='\n') as handle:
        handle.write(canonical(value)+'\n');handle.flush();os.fsync(handle.fileno())

class OfflineResponseTape:
    """Pre-recorded synthetic statuses, never raw responses or credentials."""
    def __init__(self,entries):self._entries=deepcopy(entries);self._cursor=0
    def take(self,action):
        need(self._cursor<len(self._entries))
        reply=self._entries[self._cursor];self._cursor+=1
        need(type(reply) is dict and set(reply)=={'id','status','verified'})
        need(reply['id']==action['id'] and type(reply['verified']) is bool)
        return reply

class DurableOfflineOperator:
    @classmethod
    def create(cls,parent):
        proposal,plan=contract.check()  # Read-only local frozen source validation.
        parent=temp_parent(parent);root=parent/proposal['planned_run_id']
        root.mkdir(exist_ok=False)
        head={'kind':'NOURA_SR2_SYNTHETIC_DURABLE_V1','live_permitted':False,
              'run_id':proposal['planned_run_id'],'plan':plan,'plan_sha256':hash_value(plan)}
        write_once(root/'writer.claim',{'kind':'SYNTHETIC_CONSUMED_DO_NOT_REOPEN','pid':os.getpid()})
        write_once(root/'head.json',head)
        return cls(root,head,_token=_FACTORY_TOKEN)

    def __init__(self,root,head,*,_token=None):
        need(_token is _FACTORY_TOKEN)
        self.root=root;self._plan=deepcopy(head['plan']);self._cursor=0
        self._previous=hash_value(head);self._sequence=0;self._blocked=False
        self._pending=None;self._dispatched=False

    def _record(self,kind,status):
        need(not self._blocked)
        event={'seq':self._sequence,'kind':kind,'slot':self._plan[self._cursor]['id'],
               'status':status,'previous':self._previous}
        try:write_once(self.root/f'{self._sequence:03}.json',event)
        except Exception:
            self._blocked=True;raise Stopped() from None
        self._previous=hash_value(event);self._sequence+=1

    def reserve(self):
        need(not self._blocked and self._pending is None and self._cursor<len(self._plan))
        self._record('RESERVED','NOT_DISPATCHED');self._pending=self._plan[self._cursor]

    def dispatch(self):
        need(not self._blocked and self._pending is not None and not self._dispatched)
        self._record('DISPATCHED','AWAITING_VERIFIED_REPLY');self._dispatched=True

    def accept(self,reply):
        need(not self._blocked and self._pending is not None and self._dispatched)
        expected=self._pending['expected']
        good=(type(reply) is dict and set(reply)=={'id','status','verified'} and
              reply['id']==self._pending['id'] and reply['verified'] is True and
              type(reply['status']) is type(expected) and reply['status']==expected)
        if not good:
            self._record('REJECTED','NO_RETRY');self._blocked=True;raise Stopped()
        self._record('VERIFIED','ACCEPTED');self._pending=None;self._dispatched=False;self._cursor+=1

    def unknown(self):
        need(self._pending is not None and self._dispatched)
        self._record('UNKNOWN','ADMIN_POSTFLIGHT_REQUIRED');self._blocked=True

    def step(self,tape):
        need(type(tape) is OfflineResponseTape)
        self.reserve();self.dispatch()
        try:reply=tape.take(self._pending)
        except Exception:
            self.unknown();return False
        self.accept(reply);return True

    @property
    def complete(self):return not self._blocked and self._pending is None and self._cursor==len(self._plan)

def inspect_synthetic(root):
    """Read-only audit. No re-open/resume/retry/lock deletion operation exists."""
    root=Path(root);temp_parent(root.parent);need(not root.is_symlink())
    need(not (root/'head.json').is_symlink())
    head=contract.read(root/'head.json');need(set(head)=={'kind','live_permitted','run_id','plan','plan_sha256'} and head['kind']=='NOURA_SR2_SYNTHETIC_DURABLE_V1' and head['live_permitted'] is False)
    proposal,expected_plan=contract.check()
    need(head['plan']==expected_plan and head['run_id']==proposal['planned_run_id'])
    need(str(uuid.UUID(root.name))==root.name==head['run_id'] and head['plan_sha256']==hash_value(head['plan']))
    need((root/'writer.claim').is_file() and not (root/'writer.claim').is_symlink())
    plan=head['plan'];need(len(plan)==22)
    files=sorted(root.glob('[0-9][0-9][0-9].json'));need(len(files)<=66)
    allowed={'head.json','writer.claim'}|{p.name for p in files}
    need({p.name for p in root.iterdir()}==allowed)
    cursor=0;phase='IDLE';previous=hash_value(head)
    for seq,path in enumerate(files):
        need(path.name==f'{seq:03}.json' and not path.is_symlink() and cursor<len(plan))
        event=contract.read(path)
        need(set(event)=={'seq','kind','slot','status','previous'} and type(event['seq']) is int and event['seq']==seq and event['previous']==previous and event['slot']==plan[cursor]['id'])
        kind=event['kind'];need(phase not in {'UNKNOWN','REJECTED'})
        if kind=='RESERVED':need(phase=='IDLE' and event['status']=='NOT_DISPATCHED');phase='RESERVED'
        elif kind=='DISPATCHED':need(phase=='RESERVED' and event['status']=='AWAITING_VERIFIED_REPLY');phase='DISPATCHED'
        elif kind=='VERIFIED':need(phase=='DISPATCHED' and event['status']=='ACCEPTED');cursor+=1;phase='IDLE'
        elif kind=='UNKNOWN':need(phase=='DISPATCHED' and event['status']=='ADMIN_POSTFLIGHT_REQUIRED');phase='UNKNOWN'
        elif kind=='REJECTED':need(phase=='DISPATCHED' and event['status']=='NO_RETRY');phase='REJECTED'
        else:raise Stopped()
        previous=hash_value(event)
    return {'kind':'SYNTHETIC_DURABLE_AUDIT_ONLY','completed_slots':cursor,
            'status':'COMPLETE_SYNTHETIC_NOT_LIVE' if cursor==22 else
                     ('CONSUMED_ADMIN_POSTFLIGHT_REQUIRED' if phase!='IDLE' else 'CONSUMED_NOT_RESUMABLE'),
            'live_permitted':False,'resume_permitted':False}

def main(argv=None):
    class Quiet(argparse.ArgumentParser):
        def error(self,_):self.exit(2,'SR2_SYNTHETIC_ONLY_NO_AUTH_ENTRY\n')
    parser=Quiet();parser.add_argument('--check',action='store_true');args=parser.parse_args(argv)
    # No directory creation from CLI, no activation switch or credential mode.
    try:
        contract.check();print('SR2_DURABLE_SYNTHETIC_SOURCE_CHECK_PASS_NO_LIVE_ENTRY');return 0
    except Exception:
        print('SR2_DURABLE_SYNTHETIC_CHECK_STOPPED');return 2

if __name__=='__main__':raise SystemExit(main())
