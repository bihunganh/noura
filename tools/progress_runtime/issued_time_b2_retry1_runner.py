"""Separate B2 production packet. Prepared only; no approval/DEV I/O by default.

All live/admin/child modes require a separately pinned owner-start record first.
This module never calls Supabase/MCP directly; admin slots return exact actions.
"""
from __future__ import annotations
from copy import deepcopy
import getpass
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import uuid
import warnings

import issued_time_runner as b1
import issued_time_b2_runner as frozen_b2

REPO = b1.REPO
PACKET = REPO/'docs/m3/PROGRESS_M3_ISSUED_TIME_B2_RETRY1_PACKET_20261207.json'
MANIFEST = REPO/'docs/m3/PROGRESS_M3_ISSUED_TIME_B2_RETRY1_MANIFEST_20261207.json'
PREP_APPROVAL = REPO/'docs/m3/PROGRESS_M3_ISSUED_TIME_B2_RETRY1_PREP_APPROVAL_20261207.json'
ENTRY = 'test/runtime/progress_issued_time_b2_retry1_live_test.dart'
OFFLINE = 'test/runtime/progress_issued_time_b2_retry1_offline_test.dart'
SQL = REPO/'tools/progress_runtime/issued_time_b2_metadata.READONLY.sql'
ADMIN = ('PROJECT_PRE', 'EXACT34_PRE', 'EXACT34_POST', 'PROJECT_POST')
ALIAS_A = 'hunganh@example.com'
need, read, sha, write_new = b1.need, b1.read, b1.sha, b1.write_new


def package(path=None):
    b1.package()  # Real B1 remains locked, immutable and independently verified.
    previous_b2, _ = frozen_b2.package()
    w, m = read(path or PACKET), read(MANIFEST)
    need(w['kind']=='NOURA_M3_ISSUED_TIME_B2_PACKET_V1', 'B2_PACKET_KIND')
    need(w['preparation_approved'] is True and w['Flutter_write_gate'] is False, 'B2_PREP_GATE')
    need(w['manifest_sha256']==sha(MANIFEST), 'B2_MANIFEST_PIN')
    prep=read(PREP_APPROVAL)
    need(prep['preparation_approved'] is True and prep['B2_live_approved'] is False and prep['manifest_sha256']==sha(MANIFEST),'B2_PREP_APPROVAL')
    need(str(uuid.UUID(w['run_id']))==w['run_id'] and w['run_id'] not in m['forbidden_run_ids'], 'B2_NEW_ID')
    need(w['run_id']==m['prepared_run_id'] and m['target']['project_id']==b1.common.PROJECT, 'B2_TARGET')
    need(m['aggregate_budget']=={'previous_project_reads':1,'new_attempt_max':8,'aggregate_max':9}, 'B2R1_AGGREGATE_BUDGET')
    need(m['prior_B2']['run_id']==previous_b2['run_id'] and m['prior_B2']['root_locked'] is True and
         w['run_id']!=previous_b2['run_id'], 'B2R1_FRESH_ID')
    previous_root=frozen_b2.root(previous_b2)
    need((previous_root/'admin-unknown.json').is_file() and not (previous_root/'claim.json').exists(), 'B2R1_PRESERVE_OLD_STOP')
    need(previous_b2['source_sha256'].items()<=w['source_sha256'].items() and
         previous_b2['preserved_external_sha256'].items()<=w['preserved_external_sha256'].items(), 'B2R1_OLD_COVERAGE')
    need(m['actors']['A']['email_alias']==ALIAS_A and m['actors']['A']['uid']==b1.common.OWNERS['A'] and m['actors']['B']['uid']==b1.common.OWNERS['B'],'B2_ACTORS')
    need(m['network_budget']=={'total_max':8,'App_Auth_max':3,'SDK_context_RPC_max':1,'admin_metadata_SELECT_max':2,'admin_project_read_max':2,'B_Auth_RPC':0,'extra_clock_SELECT':0,'other_RPC_write_Storage':0,'refresh_retries':0},'B2_BUDGET')
    required={ENTRY,OFFLINE,'test/runtime/support/progress_issued_time_b2_retry1_runner.dart',
              'tools/progress_runtime/issued_time_b2_retry1_runner.py','tools/progress_runtime/test_issued_time_b2_retry1_runner.py',
              'tools/progress_runtime/issued_time_b2_retry1_offline_checks.py','tools/progress_runtime/run_issued_time_b2_retry1.ps1',
              MANIFEST.relative_to(REPO).as_posix(),PREP_APPROVAL.relative_to(REPO).as_posix(),
              'tools/progress_runtime/README_ISSUED_TIME_B2_RETRY1.md',SQL.relative_to(REPO).as_posix(),
              'tools/progress_runtime/b2_retry1_reply_writer.mjs',
              'tools/progress_runtime/b2_retry1_reply_writer.test.mjs'}
    need(required<=set(w['source_sha256']), 'B2_REQUIRED_PINS')
    previous=read(b1.CAPSULE)
    need(previous['source_sha256'].items()<=w['source_sha256'].items(), 'B2_B1_SOURCE_COVERAGE')
    need(previous['preserved_external_sha256'].items()<=w['preserved_external_sha256'].items(), 'B2_B1_EVIDENCE_COVERAGE')
    for name,h in w['source_sha256'].items():
        p=(REPO/name).resolve()
        need(not Path(name).is_absolute() and p.is_relative_to(REPO) and sha(p)==h, 'B2_SOURCE_PIN')
    for name,h in {**w['preserved_external_sha256'],**w['toolchain_sha256']}.items():
        need(sha(name)==h, 'B2_EXTERNAL_PIN')
    need(str(Path('C:/Python314/python.exe')) in w['toolchain_sha256'],'B2_PYTHON_PIN')
    return w,m


def permit(w):
    need(w['live_permitted'] is True and w['auth_start_approved'] is True and w['Auth_allowed'] is True and w['metadata_start_approved'] is True, 'B2_OWNER_START_NOT_APPROVED')
    rel=w.get('start_authorization_file','')
    need(re.fullmatch(r'docs/m3/PROGRESS_M3_ISSUED_TIME_B2_RETRY1_START_\d{8}\.json',rel) is not None and rel in w['source_sha256'], 'B2_START_PIN')
    a=read(REPO/rel)
    need(a['B2_live_approved'] is True and a['M2_idle_confirmed'] is True and
         a['run_id']==w['run_id'] and a['manifest_sha256']==w['manifest_sha256'] and
         a['Auth_max']==3 and a['context_RPC_max']==1 and a['admin_reads_max']==4 and
         a['Flutter_write_gate'] is False and bool(a['owner_statement'].strip()), 'B2_START_SCOPE')


def root(w):
    return Path(os.environ['LOCALAPPDATA'])/'NouraAI/validation/m3-issued-time-b2-retry1-live'/w['run_id']


def admin_path(directory, index, suffix):
    return directory/f'admin-{index+1:02}-{suffix}.json'


def verify_root(w, directory):
    marker=read(directory/'admin-start.json')
    need(marker=={'kind':'LIVE_B2R1_ADMIN_ONE_SHOT','run_id':w['run_id'],'packet_sha256':sha(PACKET)}, 'B2_ROOT_BINDING')
    need(not (directory/'admin-unknown.json').exists(), 'B2_ADMIN_OUTCOME_UNKNOWN')


def admin_reserve(w, step):
    permit(w)  # Before even allocating the live root.
    need(step in ADMIN, 'B2_ADMIN_STEP')
    directory=root(w);index=ADMIN.index(step)
    if index==0:
        directory.mkdir(parents=True,exist_ok=False)
        write_new(directory/'admin-start.json',{'kind':'LIVE_B2R1_ADMIN_ONE_SHOT','run_id':w['run_id'],'packet_sha256':sha(PACKET)})
    verify_root(w,directory)
    for i in range(index): need(admin_path(directory,i,'reply').exists(), 'B2_ADMIN_ORDER')
    if index>=2:
        raw=read(directory/'result.json');verify_result(raw,w,directory)
        need(not raw['payload']['unresolved_call'], 'B2_APP_UNKNOWN_NO_POSTFLIGHT')
        launcher_check(w,directory)
    action={'step':step,'tool':'list_projects'} if step.startswith('PROJECT') else {
        'step':step,'tool':'execute_sql','project_id':b1.common.PROJECT,'query':SQL.read_text(encoding='utf-8')}
    write_new(admin_path(directory,index,'reserved'),action)
    return action


def admin_dispatch(w,step):
    permit(w);directory=root(w);verify_root(w,directory)
    need(step in ADMIN,'B2_ADMIN_STEP');i=ADMIN.index(step)
    need(read(admin_path(directory,i,'reserved'))['step']==step,'B2_ADMIN_RESERVATION')
    write_new(admin_path(directory,i,'dispatched'),{'step':step,'status':'DISPATCH_ACK_NO_RETRY'})


def _admin_accept(w,step,input_path):
    permit(w);directory=root(w);verify_root(w,directory)
    need(step in ADMIN,'B2_ADMIN_STEP');i=ADMIN.index(step)
    need(admin_path(directory,i,'dispatched').exists() and not admin_path(directory,i,'reply').exists(),'B2_ADMIN_DISPATCH')
    payload=read(input_path)
    need(not(type(payload) is dict and payload.get('isError') is True),'B2_TOOL_ERROR_MARK_UNKNOWN')
    if step.startswith('PROJECT'):
        body=b1.common.unwrap(payload);projects=body['projects'] if type(body) is dict else body
        need(type(projects) is list,'B2_PROJECT_FRAME')
        found=[{k:p[k] for k in b1.PROJECT} for p in projects if p.get('id')==b1.common.PROJECT]
        need(found==[b1.PROJECT],'B2_PROJECT')
        value={'project':found[0]}
        if step=='PROJECT_POST':
            after=read(directory/'postflight-sql.json');after['project']=found[0]
            b1.metadata.metadata(after,'post');before=read(directory/'preflight.json')
            need(b1.common.stamp(after['database']['observed_at'])>b1.common.stamp(before['database']['observed_at']),'B2_POST_MUST_BE_NEW_SERVER_OBSERVATION')
            need(b1.metadata.stable(before)==b1.metadata.stable(after),'B2_NAMESPACE_DRIFT')
            write_new(directory/'postflight.json',after)
    else:
        rows=b1.common.unwrap(payload)
        need(type(rows) is list and len(rows)==1,'B2_METADATA_FRAME');b1.exact(rows[0],{'sdk_read_metadata','a_alias_matches_uid'})
        need(rows[0]['a_alias_matches_uid'] is True,'B2_A_ALIAS_UID_MISMATCH')
        project=read(admin_path(directory,0,'reply'))['project']
        phase='pre' if step.endswith('PRE') else 'post'
        value={'evidence_kind':'MCP_READONLY_M3_SDK_READ_METADATA','stage':phase,'project':project,'database':rows[0]['sdk_read_metadata']}
        b1.metadata.metadata(value,phase)  # Frozen exact34 and -30s/+5min freshness.
        write_new(directory/('preflight.json' if phase=='pre' else 'postflight-sql.json'),value)
    write_new(admin_path(directory,i,'reply'),{'metadata':value,'a_alias_matches_uid':True} if step.startswith('EXACT34') else value)


def admin_accept(w,step,input_path):
    permit(w);directory=root(w);verify_root(w,directory)
    try:
        _admin_accept(w,step,input_path)
    except Exception:
        if not (directory/'admin-unknown.json').exists():
            write_new(directory/'admin-unknown.json',{'step':step,'status':'REPLY_REJECTED_STOP_FOR_REVIEW'})
        raise


def admin_unknown(w,step):
    permit(w);directory=root(w);verify_root(w,directory)
    need(step in ADMIN and admin_path(directory,ADMIN.index(step),'dispatched').exists(),'B2_UNKNOWN_DISPATCH')
    write_new(directory/'admin-unknown.json',{'step':step,'status':'UNKNOWN_STOP_ALL_NO_RETRY'})


def claim_check(w,preflight,claim,pid=None):
    permit(w);directory=root(w);verify_root(w,directory)
    need(Path(preflight).resolve()==(directory/'preflight.json').resolve() and
         Path(claim).resolve()==(directory/'claim.json').resolve(),'B2_CLAIM_PATH')
    need(admin_path(directory,1,'reply').exists(),'B2_PREFLIGHT_ORDER')
    alias_proof(w,directory)
    b1.metadata.metadata(read(preflight),'pre')
    expected={'kind':'LIVE_B2R1_AUTH_ONE_SHOT','run_id':w['run_id'],'packet_sha256':sha(PACKET),'manifest_sha256':sha(MANIFEST),'preflight_sha256':sha(preflight)}
    need(read(claim)==expected and not (directory/'result.json').exists(),'B2_CLAIM_BINDING')
    if pid is None: need(not (directory/'started.json').exists(),'B2_ALREADY_STARTED')
    else: need(read(directory/'started.json')=={'run_id':w['run_id'],'pid':int(pid),'status':'B2_ENTRY_STARTED_DO_NOT_REPEAT'} and int(pid)>0,'B2_CHILD_PID')


def verify_payload(payload,*,synthetic=False):
    # Reuse frozen B1 exact schema/math; never allow a synthetic record into live.
    value=deepcopy(payload)
    need(value['evidence_kind']==('SYNTHETIC_ISSUED_TIME_RUN_V1' if synthetic else 'LIVE_ISSUED_TIME_RUN_V1'),'B2_RESULT_KIND')
    need(value['status']==('OFFLINE_REVIEW_REQUIRED' if synthetic else 'LIVE_REVIEW_REQUIRED'),'B2_RESULT_STATUS')
    need(value['timing']['evidence_kind']==('SYNTHETIC_ISSUED_TIME_CONTEXT_V1' if synthetic else 'LIVE_ISSUED_TIME_CONTEXT_V1'),'B2_TIMING_KIND')
    if not synthetic:
        value['evidence_kind']='SYNTHETIC_ISSUED_TIME_RUN_V1';value['status']='OFFLINE_REVIEW_REQUIRED'
        value['timing']['evidence_kind']='SYNTHETIC_ISSUED_TIME_CONTEXT_V1'
    b1.result_schema(value)
    return payload


def verify_result(r,w,directory):
    b1.exact(r,{'run_id','packet_sha256','child_pid','payload'})
    need(r['run_id']==w['run_id'] and r['packet_sha256']==sha(PACKET) and type(r['child_pid']) is int and r['child_pid']>0,'B2_RESULT_BINDING')
    expected_claim={'kind':'LIVE_B2R1_AUTH_ONE_SHOT','run_id':w['run_id'],'packet_sha256':sha(PACKET),'manifest_sha256':sha(MANIFEST),'preflight_sha256':sha(directory/'preflight.json')}
    need(read(directory/'claim.json')==expected_claim and
         read(directory/'started.json')=={'run_id':w['run_id'],'pid':r['child_pid'],'status':'B2_ENTRY_STARTED_DO_NOT_REPEAT'},'B2_MARKER_BINDING')
    verify_payload(r['payload'])


def launcher_check(w,directory):
    value=read(directory/'launcher-status.json')
    b1.exact(value,{'run_id','child_exit','status'})
    need(value['run_id']==w['run_id'] and value['status']=='PRESERVE_RESULT_RETURN_TO_CODEX_NO_RETRY' and type(value['child_exit']) is int and value['child_exit'] in {0,1},'B2_LAUNCHER_UNFINISHED_OR_TIMEOUT_REVIEW')


def bootstrap():
    env=b1.child_environment('unused-synthetic-output');env.pop('NOURA_ISSUED_OFFLINE_OUTPUT',None)
    p=subprocess.run([str(b1.FLUTTER),'--suppress-analytics','--no-version-check','test','--no-pub','--reporter','expanded',ENTRY],cwd=REPO,env=env,stdin=subprocess.DEVNULL,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,timeout=150)
    need(p.returncode==0 and b'All tests skipped' in p.stdout,'B2_BOOTSTRAP_SKIP_REQUIRED')


def offline_child():
    package()
    with tempfile.TemporaryDirectory(prefix='noura-b2-offline-') as tmp:
        out=Path(tmp)/'result.json';env=b1.child_environment('unused-synthetic-output')
        env.pop('NOURA_ISSUED_OFFLINE_OUTPUT',None);env['NOURA_B2R1_OFFLINE_OUTPUT']=str(out)
        child=subprocess.run([str(b1.FLUTTER),'--suppress-analytics','--no-version-check','test','--no-pub',OFFLINE],cwd=REPO,env=env,stdin=subprocess.DEVNULL,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,timeout=150)
        need(child.returncode==0,'B2_OFFLINE_CHILD_FAILED');verify_payload(read(out),synthetic=True)
    package()


def launch_check(w,preflight):
    permit(w);directory=root(w);verify_root(w,directory)
    need(Path(preflight).resolve()==(directory/'preflight.json').resolve(),'B2_PREFLIGHT_PATH')
    need(admin_path(directory,1,'reply').exists() and not (directory/'claim.json').exists(),'B2_PREFLIGHT_ORDER_OR_CLAIMED')
    alias_proof(w,directory)
    b1.metadata.metadata(read(preflight),'pre')
    return directory


def alias_proof(w,directory):
    proof=read(admin_path(directory,1,'reply'))
    b1.exact(proof,{'metadata','a_alias_matches_uid'})
    need(proof['a_alias_matches_uid'] is True and proof['metadata']==read(directory/'preflight.json'),'B2_A_ALIAS_PROOF_BINDING')


def secret_prompt(label):
    with warnings.catch_warnings():
        warnings.simplefilter('error',getpass.GetPassWarning)
        return getpass.getpass(label)


def live(w,preflight,m2_idle):
    permit(w)  # Before console, bootstrap, input, claims or SDK child.
    need(sys.stdin.isatty() and m2_idle,'B2_M2_IDLE_INTERACTIVE_REQUIRED')
    directory=launch_check(w,preflight);bootstrap()
    original=sha(PACKET);fields={}
    try:
        fields['NOURA_B2R1_PUBLIC_KEY']=secret_prompt('DEV client publishable/anon key (hidden): ').strip()
        need(b1.common.client_safe_key(fields['NOURA_B2R1_PUBLIC_KEY']),'B2_CLIENT_KEY')
        fields['NOURA_B2R1_A_EMAIL']=secret_prompt('M2 account A email (hidden): ').strip().lower()
        need(fields['NOURA_B2R1_A_EMAIL']==ALIAS_A,'B2_A_ALIAS_REQUIRED')
        fields['NOURA_B2R1_A_PASSWORD']=secret_prompt('M2 account A password (hidden): ')
        need(0<len(fields['NOURA_B2R1_A_PASSWORD'])<=4096,'B2_INPUT')
        package();permit(w);need(sha(PACKET)==original,'B2_PACKET_CHANGED_DURING_INPUT')
        b1.metadata.metadata(read(preflight),'pre')
        write_new(directory/'claim.json',{'kind':'LIVE_B2R1_AUTH_ONE_SHOT','run_id':w['run_id'],'packet_sha256':original,'manifest_sha256':sha(MANIFEST),'preflight_sha256':sha(preflight)})
        env=b1.child_environment('unused-synthetic-output');env.pop('NOURA_ISSUED_OFFLINE_OUTPUT',None)
        env.update({**fields,'NOURA_ISSUED_B2R1_LIVE':'approved','NOURA_B2R1_M2_IDLE':'confirmed','NOURA_B2R1_OUTPUT':str(directory),'NOURA_B2R1_CAPSULE':str(PACKET),'NOURA_B2R1_PREFLIGHT':str(preflight)})
        print('B2 A-only one-shot started; raw child output discarded. Do NOT rerun.',flush=True)
        try:
            child=subprocess.run([str(b1.FLUTTER),'--suppress-analytics','--no-version-check','test','--no-pub',ENTRY],cwd=REPO,env=env,stdin=subprocess.DEVNULL,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,timeout=150)
            code=child.returncode
        except subprocess.TimeoutExpired: code=124
        write_new(directory/'launcher-status.json',{'run_id':w['run_id'],'child_exit':code,'status':'PRESERVE_RESULT_RETURN_TO_CODEX_NO_RETRY'})
        print('B2 child finished. Preserve claim/result; reviewed admin postflight required.',flush=True)
        return code
    finally: fields.clear()


def finalize(w):
    permit(w);directory=root(w);verify_root(w,directory)
    raw=read(directory/'result.json');verify_result(raw,w,directory)
    need(not raw['payload']['unresolved_call'],'B2_UNKNOWN_REQUIRES_SEPARATE_REVIEW')
    need(admin_path(directory,3,'reply').exists(),'B2_POSTFLIGHT_REQUIRED');launcher_check(w,directory)
    need(read(admin_path(directory,2,'reply'))['a_alias_matches_uid'] is True,'B2_POST_ALIAS_PROOF')
    before,after=read(directory/'preflight.json'),read(directory/'postflight.json')
    b1.metadata.metadata(before,'pre',fresh=False);b1.metadata.metadata(after,'post')
    need(b1.common.stamp(after['database']['observed_at'])>b1.common.stamp(before['database']['observed_at']),'B2_POST_MUST_BE_NEW_SERVER_OBSERVATION')
    need(b1.metadata.stable(before)==b1.metadata.stable(after),'B2_FINAL_DRIFT')
    t=raw['payload']['timing'];classification='UNLOCALIZED_OR_UNAVAILABLE'
    dispatched=any(x['request_id']=='ITQ03' and x['dispatched'] for x in raw['payload']['trace'])
    if t['quality']=='available': classification='FUTURE_PREDICATE_TRUE_ON_CAPTURED_SDK_VALUE' if t['issued_minus_sdk_us']>0 else 'NONFUTURE_ON_CAPTURED_SDK_VALUE'
    if not dispatched:classification='PRECONDITION_STOP_CONTEXT_NOT_DISPATCHED'
    write_new(directory/'assessment.json',{'kind':'LIVE_B2R1_DERIVED_ASSESSMENT','classification':classification,'context_request_dispatched':dispatched,'stage':raw['payload']['stage'],'SDK_outcome':t['sdk_outcome'] if dispatched else 'NOT_RUN','raw_result_sha256':sha(directory/'result.json'),'preflight_sha256':sha(directory/'preflight.json'),'postflight_sha256':sha(directory/'postflight.json'),'status':'REVIEWED_CONTEXT_ONLY_EXACT34_POSTFLIGHT','M3':'PARTIAL','historical_cause':'NOT_ESTABLISHED'})


def main(argv=None):
    import argparse
    class Quiet(argparse.ArgumentParser):
        def error(self,_message): self.exit(2,'B2_ARGUMENTS_INVALID_REDACTED\n')
    p=Quiet();p.add_argument('--capsule',default=str(PACKET));m=p.add_mutually_exclusive_group()
    for name in ('check','offline','bootstrap','live','launch-check','preauth-check','child-check','finalize'): m.add_argument('--'+name,action='store_true')
    for name in ('reserve-admin','dispatch-admin','accept-admin','unknown-admin'): m.add_argument('--'+name,choices=ADMIN)
    for name in ('preflight','claim','child-pid','input'): p.add_argument('--'+name)
    p.add_argument('--m2-idle',action='store_true');a=p.parse_args(argv)
    try:
        w,_=package(a.capsule)
        need(Path(a.capsule).resolve()==PACKET.resolve(),'B2_CANONICAL_PACKET_REQUIRED')
        if a.live:return live(w,a.preflight,a.m2_idle)
        if a.launch_check:launch_check(w,a.preflight)
        if a.reserve_admin: print(json.dumps(admin_reserve(w,a.reserve_admin)));return 0
        if a.dispatch_admin: admin_dispatch(w,a.dispatch_admin)
        if a.accept_admin: admin_accept(w,a.accept_admin,a.input)
        if a.unknown_admin: admin_unknown(w,a.unknown_admin)
        if a.preauth_check or a.child_check:claim_check(w,a.preflight,a.claim,a.child_pid if a.child_check else None)
        if a.finalize:finalize(w)
        if a.offline:offline_child()
        if a.bootstrap:bootstrap()  # Only the opt-in-absent SKIP path, no Auth.
        print('B2_CHECK_PASS');return 0
    except Exception as error:
        print(str(error) if type(error) is b1.IssuedError else 'B2_STOP_REDACTED',file=sys.stderr);return 2


if __name__=='__main__':raise SystemExit(main())
