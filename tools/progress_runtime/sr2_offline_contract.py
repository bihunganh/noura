"""Offline SR2 plan compiler. NO network, credential, live or claim mode.

An in-memory request-order model is NOT the future durable live operator.
Frozen SR/B2 sources are read from their original execution checkout only.
"""
from copy import deepcopy
import argparse
import hashlib
import json
import os
from pathlib import Path
import sys
import uuid

REPO = Path(__file__).resolve().parents[2]
ORIGIN = Path('C:/dev/noura-m2-workout-20261202-151651-verified')
PROPOSAL = REPO/'docs/m3/PROGRESS_M3_SR2_OFFLINE_PROPOSAL_20261207.json'
PACKAGE = REPO/'docs/m3/PROGRESS_M3_SR2_OFFLINE_PACKAGE_20261207.json'
BUDGET = {'total':22,'Auth':6,'context':2,'snapshot':5,'lookup':5,
          'admin_project':2,'admin_metadata':2,'mutation':0,'Storage':0,'refresh_retry':0}
ALIASES = {'A':'hunganh@example.com','B':'dev-b@example.test'}

class OfflineStop(Exception):
    """Only fixed codes, never raw response/credential/error interpolation."""

def need(ok, code='SR2_OFFLINE_INVALID'):
    if not ok: raise OfflineStop(code)

def digest(path): return hashlib.sha256(Path(path).read_bytes()).hexdigest()
def canonical(value):return json.dumps(value,sort_keys=True,separators=(',',':'),ensure_ascii=False)
def value_digest(value):return hashlib.sha256(canonical(value).encode('utf-8')).hexdigest()
def read(path):
    def unique(items):
        out={}
        for k,v in items:
            need(k not in out,'SR2_DUPLICATE_JSON_KEY');out[k]=v
        return out
    return json.loads(Path(path).read_text(encoding='utf-8'),object_pairs_hook=unique)

def frozen_inputs():
    # No frozen module is patched, activated, prompted or invoked in live mode.
    if str(ORIGIN/'tools/progress_runtime') not in sys.path:
        sys.path.insert(0,str(ORIGIN/'tools/progress_runtime'))
    import issued_time_b2_retry1_runner as b2
    import sdk_read_runner as sr
    parent,_=b2.package();old,_=sr.package()
    assessment=sr.c.read(b2.root(parent)/'assessment.json')
    need(assessment['status']=='REVIEWED_CONTEXT_ONLY_EXACT34_POSTFLIGHT' and
         assessment['SDK_outcome']=='accepted','SR2_CONTEXT_BASELINE')
    receipt=sr.c.read(ORIGIN/'docs/m3/PROGRESS_M3_ISSUED_TIME_B2_RETRY1_RESULT_20261207.receipt.json')
    need(all(digest(b2.root(parent)/p)==h for p,h in receipt['root_file_sha256'].items()),'SR2_PRESERVE_B2_ROOT')
    scope=sr.c.read(sr.SCOPE)
    return scope,parent,old,sr

def validate_proposal(p,scope,context_run):
    expected={'kind','status','planned_run_id','frozen_scope_file','frozen_scope_sha256',
      'schedule_sha256','namespace_sha256','actors','budget','live_permitted',
      'Auth_allowed','DEV_metadata_allowed','fixture_writes_allowed','Storage_allowed',
      'Flutter_write_gate','live_operator_implemented','requires_new_owner_start'}
    need(type(p) is dict and set(p)==expected,'SR2_PROPOSAL_SHAPE')
    need(p['kind']=='NOURA_M3_SR2_OFFLINE_CONTRACT_V1' and p['status']=='PROPOSAL_OFFLINE_ONLY','SR2_KIND')
    need(str(uuid.UUID(p['planned_run_id']))==p['planned_run_id'] and
         p['planned_run_id'] not in {scope['run_id'],context_run},'SR2_FRESH_ID')
    need(type(p['budget']) is dict and p['budget']==BUDGET and
         all(type(v) is int for v in p['budget'].values()),'SR2_BUDGET')
    need(p['actors']=={r:{'uid':u,'email_alias':ALIASES[r]} for r,u in scope['owners'].items()},'SR2_ACTORS')
    for key in ['live_permitted','Auth_allowed','DEV_metadata_allowed','fixture_writes_allowed',
                'Storage_allowed','Flutter_write_gate','live_operator_implemented']:
        need(p[key] is False,'SR2_OFFLINE_ONLY')
    need(p['requires_new_owner_start'] is True,'SR2_NEW_START_REQUIRED')
    need(p['frozen_scope_file']=='docs/m3/PROGRESS_M3_SDK_READ_SCOPE_20261207.json' and
         p['frozen_scope_sha256']==digest(ORIGIN/p['frozen_scope_file']),'SR2_SCOPE_PIN')
    need(p['schedule_sha256']==value_digest(scope['schedule']) and
         p['namespace_sha256']==value_digest(scope['namespace']),'SR2_FROZEN_ORACLE')

def compile_plan(scope):
    """Descriptions/allowlists only. No requests, secrets, new command keys."""
    actions=[{'id':'PROJECT_PRE','actor':'admin','method':'MCP','path':'list_projects','expected':'VALIDATED_PROJECT'},
             {'id':'EXACT34_PRE','actor':'admin','method':'MCP','path':'execute_reserved_readonly_sql','expected':'VALIDATED_EXACT34'}]
    rpc={'context':'read_progress_context','read':'read_progress_snapshot','lookup':'lookup_progress_receipt'}
    for step in scope['schedule']:
        op=step['action']
        if op=='password_login':path='/auth/v1/token?grant_type=password';method='POST'
        elif op=='getUser':path='/auth/v1/user';method='GET'
        elif op=='logout_local_verified_owned_session_only':path='/auth/v1/logout?scope=local';method='POST'
        else:
            need(op in rpc,'SR2_UNEXPECTED_RPC');path='/rest/v1/rpc/'+rpc[op];method='POST'
        actions.append({'id':step['id'],'actor':step['actor'],'method':method,'path':path,'expected':step['expected_http']})
    actions += [{'id':'EXACT34_POST','actor':'admin','method':'MCP','path':'execute_reserved_readonly_sql','expected':'VALIDATED_EXACT34'},
                {'id':'PROJECT_POST','actor':'admin','method':'MCP','path':'list_projects','expected':'VALIDATED_PROJECT'}]
    need(len(actions)==22 and sum('/auth/' in x['path'] for x in actions)==6,'SR2_SCHEDULE_COUNT')
    need(not any(any(s in x['path'] for s in ['preview','execute_progress','storage','refresh']) for x in actions),'SR2_WRITE_ROUTE')
    return actions

class OfflineOrderModel:
    """RAM-only synthetic contract test. Never a durable claim or live permit."""
    def __init__(self,plan):
        self._plan=deepcopy(plan);self._cursor=0;self._pending=None;self._dispatched=False;self._blocked=False
    def reserve(self,action):
        need(not self._blocked and self._pending is None and self._cursor<len(self._plan),'SR2_ORDER_BLOCKED')
        need(action==self._plan[self._cursor],'SR2_ORDER_OR_ENDPOINT')
        self._pending=deepcopy(action);self._dispatched=False
    def dispatch(self):
        need(not self._blocked and self._pending is not None and not self._dispatched,'SR2_DISPATCH_ONCE')
        self._dispatched=True
    def accept(self,status,binding):
        need(not self._blocked and self._pending is not None and self._dispatched,'SR2_REPLY_ORDER')
        if type(status) is not type(self._pending['expected']) or status!=self._pending['expected'] or binding!='VERIFIED':
            self._blocked=True;raise OfflineStop('SR2_REPLY_REJECTED_NO_RETRY')
        self._pending=None;self._dispatched=False;self._cursor+=1
    def unknown(self):
        need(self._pending is not None and self._dispatched,'SR2_UNKNOWN_WITHOUT_DISPATCH')
        self._blocked=True
    @property
    def complete(self):return not self._blocked and self._pending is None and self._cursor==len(self._plan)

def check():
    scope,parent,old,_=frozen_inputs()
    p=read(PROPOSAL);validate_proposal(p,scope,parent['run_id'])
    capsule=read(PACKAGE)
    need(capsule['kind']=='NOURA_SR2_OFFLINE_PACKAGE_V1' and capsule['live_permitted'] is False,'SR2_PACKAGE')
    need(capsule['proposal_sha256']==digest(PROPOSAL),'SR2_PROPOSAL_PIN')
    required={'tools/progress_runtime/sr2_offline_contract.py','tools/progress_runtime/test_sr2_offline_contract.py',
      'docs/m3/PROGRESS_M3_SR2_OFFLINE_PROPOSAL_20261207.json','docs/m3/PROGRESS_M3_SR2_OFFLINE_CONTRACT_20261207.txt'}
    need(required<=set(capsule['source_sha256']),'SR2_REQUIRED_SOURCE_PINS')
    for rel,h in capsule['source_sha256'].items():
        file=(REPO/rel).resolve();need(file.is_relative_to(REPO.resolve()) and digest(file)==h,'SR2_SOURCE_PIN')
    need(capsule['frozen_runtime_packet_sha256']==digest(ORIGIN/'docs/m3/PROGRESS_M3_ISSUED_TIME_B2_RETRY1_PACKET_20261207.json'),'SR2_FROZEN_RUNTIME')
    need(capsule['frozen_reader_wrapper_sha256']==digest(ORIGIN/'docs/m3/PROGRESS_M3_SDK_READ_RUNNER_20261207.json'),'SR2_OLD_READER')
    root=Path(os.environ['LOCALAPPDATA'])/'NouraAI/validation'
    need(not (root/'m3-sdk-read-sr2-live'/p['planned_run_id']).exists() and
         not (root/'m3-sdk-read-sr2-admin'/p['planned_run_id']).exists(),'SR2_UNEXPECTED_LIVE_ROOT')
    return p,compile_plan(scope)

def main(argv=None):
    class Quiet(argparse.ArgumentParser):
        def error(self,_):self.exit(2,'SR2_OFFLINE_ONLY_NO_AUTH_MODE\n')
    parser=Quiet();parser.add_argument('--check',action='store_true');parser.add_argument('--show-plan',action='store_true')
    args=parser.parse_args(argv)
    try:
        p,plan=check()
        print(json.dumps({'kind':'SYNTHETIC_OFFLINE_PLAN_VALIDATION','status':'OFFLINE_CONTRACT_CHECK_PASS',
          'planned_requests':22,'live_permitted':False,'live_operator_implemented':False,
          **({'plan':plan} if args.show_plan else {})}))
        return 0
    except Exception:
        print('SR2_OFFLINE_CHECK_STOP_REDACTED',file=sys.stderr);return 2

if __name__=='__main__':raise SystemExit(main())
