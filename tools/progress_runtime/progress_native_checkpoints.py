"""Offline, independent oracle for the pinned native harness checkpoints.

No adb/process/device/Auth/DB transport. A validated model is NEVER native PASS.
Actual execution/capture/finalization still needs its own authorized target manifest.
"""
from __future__ import annotations
import argparse
import hashlib
import json
import re
import uuid

import r0_runner as c

RUN='3092047e-527b-4338-b2dc-ac8a92c6a55e'
BACKEND='https://synthetic-progress.invalid'

def uid(n):return f'00000000-0000-0000-0000-{n:012d}'

def row_digest(slot,backend=BACKEND):
    envelope=c.canonical({'contract':'noura-progress-server-v1','operation':'metric_create','expected_version':0,
      'context':{'timezone':'UTC','preference_version':1},
      'data':{'id':uid(200+slot),'date':'2026-12-06','weight_kg':'70.00'}})
    value={'backend':backend,'owner':uid(slot),'key':uid(100+slot),'envelope':envelope,
      'target':{'id':uid(200+slot),'owner_id':uid(slot),'date':'2026-12-06','timezone_snapshot':'UTC',
        'version':1,'deleted':False,'weight_kg':'70.00','waist_cm':None}}
    return hashlib.sha256(c.canonical(value).encode('utf-8')).hexdigest()

def sequence():
    """Expected events, independently derived from source contract, not input logs."""
    events=[]
    def checkpoint(action,name,executes=None,lookups=None,slot=None,**extra):
        events.append({'type':'checkpoint','action':action,'checkpoint':name,
          **({'executes':executes,'lookups':lookups} if executes is not None else {}),
          **({'row_sha256':row_digest(slot)} if slot is not None else {}),**extra})
    def lifecycle(action,reboot=False):
        events.append({'type':'ORDERLY_REBOOT' if reboot else 'PROCESS_ENDED','after_action':action})
    checkpoint('NP01.stage','DEFAULT_ANDROID_SQLITE_VERIFIED',schema_version=1,synchronous_full=True,engine='SQLITE_VERSION')
    checkpoint('NP01.stage','COMMITTED',0,0,1)
    checkpoint('NP01.inspect','SURVIVED',0,0,1)
    checkpoint('NP02.begin','BEFORE_SYNTHETIC_EXECUTE',0,0,2)
    lifecycle('NP02.begin')
    checkpoint('NP02.resume','RECOVERED_EXACT',0,0,2)
    checkpoint('NP02.resume','RETAINED_NO_RESEND',0,1,2)
    checkpoint('NP03.begin','SYNTHETIC_APPLIED_RESPONSE_WITHHELD',1,1,3)
    lifecycle('NP03.begin')
    checkpoint('NP03.resume','RECOVERED_EXACT',0,0,3)
    checkpoint('NP03.resume','RETIRED_APPLIED_SYNTHETIC',0,1)
    for slot,mode in enumerate(('notFound','unknown','rejected','error'),10):
        checkpoint(f'NP04.{mode}.begin','AMBIGUOUS_SYNTHETIC_RESPONSE_WITHHELD',0,1,slot)
        lifecycle(f'NP04.{mode}.begin')
        checkpoint(f'NP04.{mode}.resume','RECOVERED_EXACT',0,0,slot)
        checkpoint(f'NP04.{mode}.resume','RETAINED_NO_RESEND',0,1,slot)
    for slot,backend in ((15,BACKEND),(16,BACKEND),(15,'https://other-synthetic.invalid')):
        checkpoint('NP05.probe','PARTITION_AND_ROLLBACK_VERIFIED',0,1,row_sha256=row_digest(slot,backend))
    checkpoint('NP06.probe','INJECTED_ANDROID_PATH_FAILURES_BLOCKED',real_disk_full='NOT_RUN')
    checkpoint('NP07.stage','COMMITTED',0,1,7)
    lifecycle('NP07.stage',reboot=True)
    checkpoint('NP07.inspect','SURVIVED',0,0,7)
    checkpoint('NP08.probe','ORDINARY_GATE_BLOCKED',auth_requests=0)
    return events

def _uuid(value):
    c.require(isinstance(value,str) and str(uuid.UUID(value))==value,'NATIVE_UUID')

def assess_model(value):
    c.require(set(value)=={'evidence_kind','run_id','events'} and
      value['evidence_kind']=='SYNTHETIC_NATIVE_CHECKPOINT_MODEL' and value['run_id']==RUN,'MODEL_KIND_ONLY')
    expected=sequence();events=value['events']
    c.require(isinstance(events,list) and len(events)==len(expected),'EVENT_COUNT')
    current=None;boot=None;seq=0;clock=-1;seen=set();last_pid=None
    for actual,want in zip(events,expected):
        c.require(isinstance(actual,dict),'EVENT_SHAPE')
        c.require(type(actual.get('host_ns')) is int and actual['host_ns']>clock,'HOST_CLOCK')
        clock=actual['host_ns']
        if want['type']!='checkpoint':
            c.require(set(actual)=={'type','after_action','run_id','host_ns','old_pid','old_instance_id',
              'observed_pid_absent','previous_boot_id','next_boot_id'},'LIFECYCLE_SHAPE')
            c.require(actual['type']==want['type'] and actual['after_action']==want['after_action'] and
              actual['run_id']==RUN and actual['observed_pid_absent'] is True,'LIFECYCLE_BINDING')
            c.require(type(actual['old_pid']) is int and actual['old_pid']==last_pid and
              actual['old_instance_id']==current and actual['previous_boot_id']==boot,'OLD_PROCESS')
            _uuid(actual['next_boot_id'])
            c.require((actual['next_boot_id']!=boot)==(want['type']=='ORDERLY_REBOOT'),'BOOT_BOUNDARY')
            current=None;seq=0;boot=actual['next_boot_id']
            continue
        common={'type','run_id','pid','instance_id','sequence','host_ns','boot_id'}
        payload={k:v for k,v in want.items() if k!='type'}
        c.require(set(actual)==common|set(payload),'CHECKPOINT_FIELDS')
        c.require(actual['type']=='checkpoint' and actual['run_id']==RUN,'CHECKPOINT_RUN')
        _uuid(actual['instance_id']);_uuid(actual['boot_id'])
        c.require(type(actual['pid']) is int and actual['pid']>0 and
          type(actual['sequence']) is int and actual['sequence']==seq+1,'PROCESS_SEQUENCE')
        if current is None:
            c.require(actual['instance_id'] not in seen,'REUSED_INSTANCE')
            seen.add(actual['instance_id']);current=actual['instance_id'];last_pid=actual['pid']
            if boot is None:boot=actual['boot_id']
        c.require(actual['instance_id']==current and actual['pid']==last_pid and actual['boot_id']==boot,'UNOBSERVED_RESTART')
        seq+=1
        for key,target in payload.items():
            if key=='engine':
                c.require(isinstance(actual[key],str) and re.fullmatch(r'\d{1,3}\.\d{1,3}\.\d{1,3}',actual[key]) is not None,'ENGINE_VERSION')
            else:
                c.require(type(actual[key]) is type(target) and actual[key]==target,'CHECKPOINT_BINDING')
    return {'status':'MODEL_VALIDATED_NOT_NATIVE_PASS','checkpoints':28,'process_stops':6,'orderly_reboots':1,
      'process_instances':len(seen),'runtime_cases':{f'NP{i:02}':'NOT_RUN' for i in range(1,9)},
      'Auth_requests':0,'DEV_RPC_requests':0,'physical_power_loss_proven':False,
      'limits':['Pure model, not ADB capture','PID absence/boot IDs must come from future authorized capture',
                'No native runtime acceptance from this assessor']}

def synthetic_model():
    """Test/preview only; labeled so it cannot become device execution evidence."""
    events=[];instance_no=1;sequence_no=0;boot=uid(9001);host=0
    for expected in sequence():
        host+=1
        if expected['type']!='checkpoint':
            next_boot=uid(9002) if expected['type']=='ORDERLY_REBOOT' else boot
            events.append({**expected,'run_id':RUN,'host_ns':host,'old_pid':1000+instance_no,
              'old_instance_id':uid(8000+instance_no),'observed_pid_absent':True,
              'previous_boot_id':boot,'next_boot_id':next_boot})
            instance_no+=1;sequence_no=0;boot=next_boot
        else:
            sequence_no+=1
            events.append({**expected,'run_id':RUN,'host_ns':host,'pid':1000+instance_no,
              'instance_id':uid(8000+instance_no),'sequence':sequence_no,'boot_id':boot})
            if events[-1].get('engine')=='SQLITE_VERSION':events[-1]['engine']='3.50.4'
    return {'evidence_kind':'SYNTHETIC_NATIVE_CHECKPOINT_MODEL','run_id':RUN,'events':events}

if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--model');a=p.parse_args()
    try:
        result=assess_model(c.read(a.model) if a.model else synthetic_model())
        print(json.dumps(result,indent=2))
    except Exception:
        print('NATIVE_MODEL_REJECTED_REDACTED');raise SystemExit(2)
