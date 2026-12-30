"""M3 SDK reader operator. Default is offline; live requires pinned owner start.

No SDK writer, SQL execution, device operation, credential discovery or automatic retry.
"""
from __future__ import annotations
import argparse
from copy import deepcopy
from datetime import timedelta
import getpass
import os
from pathlib import Path
import re
import subprocess
import sys
import uuid

import r0_runner as c
import w1_recovery_metadata as oracle

REPO = c.REPO
WRAPPER = REPO / 'docs/m3/PROGRESS_M3_SDK_READ_RUNNER_20261207.json'
SCOPE = REPO / 'docs/m3/PROGRESS_M3_SDK_READ_SCOPE_20261207.json'
APPROVAL = REPO / 'docs/m3/PROGRESS_M3_SDK_NATIVE_BUILD_APPROVAL_20261207.json'
CASES = [f'SR{i:02}' for i in range(1, 9)]
require = c.require

def package(wrapper=WRAPPER):
    w,s,a = c.read(wrapper),c.read(SCOPE),c.read(APPROVAL)
    require(w['purpose']=='M3_SDK_READ_ONLY_RUNNER' and w['run_id']==s['run_id'], 'SCOPE')
    require(w['scope_sha256']==c.sha(SCOPE) and w['flutter_write_gate'] is False and w['storage_allowed'] is False,'SCOPE')
    require(a['offline_runner_and_harness_build'] is True and a['offline_APK_build_inspect'] is True,'APPROVAL')
    for rel,digest in w['source_sha256'].items():
        path=(REPO/rel).resolve()
        require(path.is_relative_to(REPO) and c.sha(path)==digest,'SOURCE_PIN')
    required={'tools/progress_runtime/sdk_read_runner.py','tools/progress_runtime/sdk_read.READONLY.sql',
      'test/runtime/progress_sdk_read_live_test.dart','test/runtime/support/progress_sdk_read_runner.dart',
      SCOPE.relative_to(REPO).as_posix(),APPROVAL.relative_to(REPO).as_posix()}
    required.update({'lib/features/progress/application/progress_controller.dart',
      'lib/features/progress/application/progress_protocol.dart','lib/features/progress/data/supabase_progress_gateway.dart',
      'lib/features/workout/data/supabase_workout_session_source.dart','pubspec.yaml','pubspec.lock'})
    require(required <= set(w['source_sha256']),'SOURCE_SET')
    require(subprocess.check_output(['git','branch','--show-current'],cwd=REPO).strip()==b'feat/ai-workflow-v2','BRANCH')
    require(subprocess.check_output(['git','rev-parse','HEAD'],cwd=REPO).strip()==b'baa327057527ba9c3648e0a270e02e3f05b132f7','HEAD')
    require(not subprocess.check_output(['git','diff','--cached','--name-only'],cwd=REPO).strip(),'INDEX')
    require(s['owners']==c.OWNERS and len(s['schedule'])==18 and s['case_ids']==CASES,'SCOPE')
    require((REPO/'tools/progress_runtime/sdk_read.READONLY.sql').read_text(encoding='utf-8')==sql(),'SQL_PIN')
    return w,s

def permit(w):
    require(w['live_permitted'] is True and w['auth_start_approved'] is True,'AUTH_START_NOT_APPROVED')
    rel=w.get('start_authorization_file','')
    require(re.fullmatch(r'docs/m3/PROGRESS_M3_SDK_READ_START_\d{8}\.json',rel) is not None and rel in w['source_sha256'],'START_PIN')
    a=c.read(REPO/rel)
    require(a['run_id']==w['run_id'] and a['scope_sha256']==w['scope_sha256'] and a['auth_start_approved'] is True
      and isinstance(a['owner_statement'],str) and bool(a['owner_statement'].strip()),'START_SCOPE')

def root(run):
    c.require(str(uuid.UUID(run))==run,'RUN')
    base=(Path(os.environ['LOCALAPPDATA'])/'NouraAI/validation/m3-sdk-read-live').resolve()
    value=(base/run).resolve()
    require(value.is_relative_to(base) and not value.is_relative_to(REPO),'ROOT')
    return value

def sql():
    return oracle.sql('post').replace('-- READ-ONLY RECOVERY post;','-- READ-ONLY SDK READER exact34;').replace('AS recovery_runtime_metadata;','AS sdk_read_metadata;')

def metadata(value,phase,*,fresh=True,now=None):
    require(phase in {'pre','post'},'METADATA_PHASE')
    require(value['evidence_kind']=='MCP_READONLY_M3_SDK_READ_METADATA' and value['stage']==phase,'METADATA_KIND')
    converted=deepcopy(value)
    converted['evidence_kind']='MCP_READONLY_W1_RECOVERY_METADATA'
    return oracle.validate(converted,'post',fresh=fresh,now=now)

def pack(project_file,sql_file,output,phase):
    p=c.unwrap(c.read(project_file));rows=c.unwrap(c.read(sql_file))
    require(isinstance(rows,list) and len(rows)==1,'METADATA_SHAPE')
    value={'evidence_kind':'MCP_READONLY_M3_SDK_READ_METADATA','stage':phase,
      'project':{k:p[k] for k in ('id','name','region','status')},'database':rows[0]['sdk_read_metadata'],
      'raw_input_sha256':{'project':c.sha(project_file),'sql':c.sha(sql_file)}}
    metadata(value,phase);c.write_new(output,value)

def child_check(wrapper,preflight,claim,pid):
    w,s=package(wrapper);permit(w);metadata(c.read(preflight),'pre')
    directory=root(w['run_id']);r=c.read(claim);marker=c.read(directory/'started.json')
    require(Path(claim).resolve()==directory/'claim.json','CLAIM_PATH')
    require(r['run_id']==w['run_id'] and r['wrapper_sha256']==c.sha(wrapper) and
      r['preflight_sha256']==c.sha(preflight) and r['scope_sha256']==c.sha(SCOPE),'CLAIM_BINDING')
    require(marker['pid']==int(pid) and marker['run_id']==w['run_id'] and int(pid)>0,'ENTRY_PID')
    require(not (directory/'result.json').exists(),'ALREADY_FINISHED')
    return w,s

def verify_result(result,s):
    require(result['status']=='AWAITING_ADMIN_POSTFLIGHT' and result['evidence_kind']=='LIVE_SDK_READ_HTTP','RESULT_KIND')
    require(result['cases']=={k:'PASS' for k in CASES} and result['stage']=='COMPLETE' and result['reason']=='NONE','CASES')
    require(result['flutter_write_gate'] is False and result['pending_writes']==result['storage_operations']==0
      and result['old_expired_attempt_retired'] is False,'GATES')
    expected=[{'request_id':q['id'],'actor':q['actor'],'channel':q['channel'],'http_status':q['expected_http'],'binding':'VERIFIED'} for q in s['schedule']]
    require(result['request_trace']==expected,'TRACE')
    require(result['cleanup']=={k:'LOCAL_REQUEST_ACCEPTED_NOT_REVOKE_PROOF' for k in c.OWNERS},'CLEANUP')
    start,end=c.stamp(result['started_at']),c.stamp(result['finished_at'])
    require(timedelta(0)<=end-start<=timedelta(minutes=11),'TIMEBOX')
    return start,end

def stable(value):
    ns=deepcopy(value['database']['namespace'])
    for row in ns['previews']:row.pop('expired',None)
    return c.canonical(ns)

def finalize(wrapper,result_file,pre,post,output):
    w,s=package(wrapper);permit(w);directory=root(w['run_id'])
    require(Path(result_file).resolve()==directory/'result.json' and Path(output).resolve()==directory/'finalized.json','PATHS')
    r=c.read(result_file);start,end=verify_result(r,s)
    claim,marker,launch=[c.read(directory/p) for p in ('claim.json','started.json','launcher-status.json')]
    require(claim['run_id']==marker['run_id']==launch['run_id']==w['run_id']==r['run_id'],'RUN_ID')
    require(claim['wrapper_sha256']==r['wrapper_sha256']==c.sha(wrapper) and claim['scope_sha256']==c.sha(SCOPE),'WRAPPER')
    require(claim['preflight_sha256']==c.sha(pre) and marker['pid']>0 and launch['child_exit']==0,'CLAIM')
    before,after=c.read(pre),c.read(post)
    t0=metadata(before,'pre',fresh=False);t1=metadata(after,'post')
    require(-timedelta(seconds=30)<=start-t0<=timedelta(minutes=5) and t1>=end,'OBSERVATION_ORDER')
    require(stable(before)==stable(after),'STATE_DRIFT')
    final={**r,'status':'PASS_SDK_READ_8_CASES_EXACT34','preflight_sha256':c.sha(pre),'postflight_sha256':c.sha(post),
      'raw_result_sha256':c.sha(result_file),'M3':'PARTIAL','limits':['No SDK/native writer E2E','No native install/run','R07-R09 NOT_RUN','Logout accepted is not revocation proof']}
    c.write_new(output,final)

def live(args,w,s):
    permit(w)  # Must fail BEFORE prompts/client/claim when not explicitly authorized.
    require(sys.stdin.isatty(),'INTERACTIVE_HIDDEN_INPUT_REQUIRED')
    require(args.m2_idle and args.preflight,'M2_IDLE_PREFLIGHT')
    metadata(c.read(args.preflight),'pre')
    directory=root(w['run_id'])
    require(not directory.exists(),'ONE_SHOT_ALREADY_CLAIMED')
    fields={}
    try:
        fields['NOURA_SR_PUBLIC_KEY']=getpass.getpass('DEV publishable/anon key (hidden): ').strip()
        require(c.client_safe_key(fields['NOURA_SR_PUBLIC_KEY']),'CLIENT_KEY')
        for role in c.OWNERS:
            fields[f'NOURA_SR_{role}_EMAIL']=getpass.getpass(f'{role} email (hidden): ').strip()
            fields[f'NOURA_SR_{role}_PASSWORD']=getpass.getpass(f'{role} password (hidden): ')
            require(0<len(fields[f'NOURA_SR_{role}_EMAIL'])<=320 and 0<len(fields[f'NOURA_SR_{role}_PASSWORD'])<=4096,'INPUT')
        metadata(c.read(args.preflight),'pre');package(args.wrapper);permit(w)
        directory.mkdir(parents=True,exist_ok=False)
        c.write_new(directory/'claim.json',{'run_id':w['run_id'],'wrapper_sha256':c.sha(args.wrapper),
          'scope_sha256':c.sha(SCOPE),'preflight_sha256':c.sha(args.preflight),'status':'CLAIMED_DO_NOT_RERUN'})
        env=c.child_environment({**fields,'NOURA_SDK_READ_LIVE':'approved','NOURA_SR_M2_IDLE':'confirmed',
          'NOURA_SR_OUTPUT':str(directory),'NOURA_SR_WRAPPER':str(Path(args.wrapper).resolve()),'NOURA_SR_PREFLIGHT':str(Path(args.preflight).resolve())})
        cmd=['C:/flutter/bin/flutter.bat','--suppress-analytics','--no-version-check','test','--no-pub','test/runtime/progress_sdk_read_live_test.dart']
        print('SDK READ one-shot started; raw child output discarded. Do NOT rerun.',flush=True)
        try:
            child=subprocess.run(cmd,cwd=REPO,env=env,stdin=subprocess.DEVNULL,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,timeout=720)
            code=child.returncode
        except subprocess.TimeoutExpired:code=124
        c.write_new(directory/'launcher-status.json',{'run_id':w['run_id'],'child_exit':code,'status':'ADMIN_POSTFLIGHT_REQUIRED_DO_NOT_RERUN'})
        print('SDK READ child finished. Preserve result/claim; admin postflight required.',flush=True)
        return code
    finally:fields.clear()

def main(argv=None):
    class QuietParser(argparse.ArgumentParser):
        def error(self,_message):self.exit(2,'SDK_READ_ARGUMENTS_INVALID_REDACTED\n')
    p=QuietParser(description=__doc__)
    p.add_argument('--wrapper',default=str(WRAPPER))
    modes=p.add_mutually_exclusive_group()
    for name in ('check','metadata-sql','pack-metadata','child-check','finalize','live'):modes.add_argument('--'+name,action='store_true')
    for name in ('preflight','postflight','project-result','sql-result','output','phase','claim','child-pid','result'):p.add_argument('--'+name)
    p.add_argument('--m2-idle',action='store_true')
    args=p.parse_args(argv)
    try:
        w,s=package(args.wrapper)
        if args.live:return live(args,w,s)
        if args.child_check:child_check(args.wrapper,args.preflight,args.claim,args.child_pid)
        elif args.metadata_sql:print(sql(),end='')
        elif args.pack_metadata:pack(args.project_result,args.sql_result,args.output,args.phase)
        elif args.finalize:finalize(args.wrapper,args.result,args.preflight,args.postflight,args.output)
        print('SDK_READ_OFFLINE_CHECK_PASS' if not args.metadata_sql else '',end='\n')
        return 0
    except c.ScopeError as error:
        print(str(error),file=sys.stderr);return 2
    except Exception:
        print('SDK_READ_STOP_UNEXPECTED_REDACTED',file=sys.stderr);return 2

if __name__=='__main__':raise SystemExit(main())
