"""Key-free D1 integration rehearsal. No live transport or key-input mode.

Combines readonly observers, bounded MCP envelopes, partial HTTP recording and
ordered postflight. All three planned mutations are unconditionally blocked.
Historical approval/claim is never read as authority. SYNTHETIC seals only.
"""
from copy import deepcopy
import argparse
import hashlib
import hmac
import json
from pathlib import Path
import subprocess

import d1_readonly_preflight_offline_v01 as observer
import d1_readonly_recorder_offline_v01 as recording
import d1_launcher_environment_offline_v01 as environment

ROOT = observer.ROOT
CAPSULE = ROOT/'docs/m3/PROGRESS_M3_D1_INTEGRATION_OFFLINE_V01_CAPSULE_20261209.json'
MANIFEST = ROOT/'docs/m3/PROGRESS_M3_D1_INTEGRATION_OFFLINE_V01_MANIFEST_20261209.json'
PREDECESSOR = ROOT/'docs/m3/PROGRESS_M3_D1_V06_OPERATIONS_MANIFEST_20261208.json'
BLUEPRINT = ROOT/'docs/m3/PROGRESS_M3_D1_CATALOG_BLUEPRINT_20261208.json'
need = recording.require
read = lambda path: recording.strict_json(Path(path).read_text(encoding='utf-8'))
sha = lambda path: hashlib.sha256(Path(path).read_bytes()).hexdigest()


def proposal():
    """New descriptor hashes; never changes the original 20-slot manifest."""
    prior = read(PREDECESSOR)
    slots = []
    for old in prior['slots']:
        slot = old['slot']
        if old['mutating']:
            args = None
            operation = 'BLOCKED_'+old['operation']
        elif slot.startswith('PROJECT'):
            args = {'id':observer.PROJECT['id']}
            operation = 'mcp__supabase_noura_scoped__get_project'
        elif slot.startswith(('NAMESPACE','AUDIT')):
            source = 'd1_readonly_namespace_v01.READONLY.sql' if slot.startswith('NAMESPACE') else 'd1_readonly_audit_v01.READONLY.sql'
            args = {'project_id':observer.PROJECT['id'],
                    'query':(ROOT/'tools/progress_runtime'/source).read_text(encoding='utf-8')}
            operation = 'mcp__supabase_noura_scoped__execute_sql'
        else:
            # A decoder boundary, not a private worker or HTTPS dispatch API.
            args = {'synthetic_response_for':slot,'prior_arguments_sha256':old['arguments_sha256']}
            operation = 'SIMULATED_HTTP_OBSERVATION_ONLY'
        slots.append({'order':old['order'],'slot':slot,'postflight':old['postflight'],
            'mutating':old['mutating'],'operation':operation,
            'arguments_sha256':None if args is None else observer.digest(args),
            'prior_arguments_sha256':old['arguments_sha256'],
            'admission':'UNCONDITIONALLY_BLOCKED' if old['mutating'] else 'SYNTHETIC_ONLY',
            'arguments':args})
    return {'kind':'NOURA_D1_INTEGRATION_OFFLINE_V01_MANIFEST','date':'2026-12-09',
        'target_expected_not_freshly_observed':observer.PROJECT,'slots':slots,
        'predecessor_manifest_sha256':sha(PREDECESSOR),'live_allowed':False,
        'owner_start_approved':False,'real_key_entry_approved':False,'Flutter_write_gate':False,
        'M3':'PARTIAL','actual_DEV_request_budget':0,'Auth':0,'retry':0,
        'reference_design_budget':deepcopy(prior['request_budget']),
        'timing_reference_unchanged_not_live_authority':deepcopy(prior['timing_policy']),
        'proposed_bucket_body_unchanged_not_creation_authority':deepcopy(prior['bucket_body']),
        'SQL_sha256_unchanged_not_apply_authority':deepcopy(prior['SQL_sha256']),
        'executor_binding':'UNPROVEN_NO_MUTATION_ADMISSION',
        'credential_input_worker_integration':'NOT_IMPLEMENTED_NO_KEY_ENTRY'}


def check_package():
    capsule = read(CAPSULE)
    need(capsule['kind']=='NOURA_D1_INTEGRATION_OFFLINE_V01_CAPSULE'
         and capsule['live_allowed'] is False and capsule['Flutter_write_gate'] is False)
    need(len(capsule['protected_source_sha256'])==867 and len(capsule['protected_external_sha256'])==260)
    need(set(capsule['source_sha256']).isdisjoint(capsule['protected_source_sha256']))
    for rel,digest in {**capsule['protected_source_sha256'],**capsule['source_sha256']}.items():
        path = (ROOT/rel).resolve(strict=True)
        need(path.is_relative_to(ROOT.resolve()) and sha(path)==digest)
    for path,digest in {**capsule['protected_external_sha256'],**capsule['toolchain_sha256']}.items():
        need(sha(path)==digest)
    origin = Path(capsule['original_repo'])
    for rel,digest in capsule['original_runtime_sha256'].items():
        path = (origin/rel).resolve(strict=True)
        need(path.is_relative_to(origin.resolve()) and sha(path)==digest)
    for repo,branch in [(ROOT,'feat/m3-completion-20261207'),(origin,'feat/ai-workflow-v2')]:
        for args,expected in [(['branch','--show-current'],branch),
            (['rev-parse','HEAD'],'baa327057527ba9c3648e0a270e02e3f05b132f7'),
            (['diff','--cached','--name-only'],'')]:
            need(subprocess.check_output(['git',*args],cwd=repo,stderr=subprocess.DEVNULL).decode().strip()==expected)
    manifest = read(MANIFEST)
    need(observer.same(manifest,proposal()))
    return manifest


class ReadRecorder(recording.ObservationRecorder):
    def project(self,slot,value):
        try:
            need(type(value) is dict and len(observer.canonical(value))<=recording.LIMIT)
            summary = {k:value[k] for k in observer.PROJECT}
            need(observer.same(summary,observer.PROJECT))
            # Only fixed non-sensitive project facts survive; arbitrary extras don't.
        except Exception:
            return self.failure(slot,'OBSERVATION_INVALID')
        return self._record(slot,'OBSERVED',summary,observer.digest(value))


class Session:
    """Explicit injected synthetic responses only. No tool invocation API."""
    def __init__(self,run):
        self.manifest = check_package()
        self._recorder = ReadRecorder(run)
        self._slots = self.manifest['slots']
        self._normal = [x['slot'] for x in self._slots if not x['postflight']]
        self._post = [x['slot'] for x in self._slots if x['postflight']]
        self._normal_index = self._post_index = 0
        self._pending = None
        self._normal_stopped = False
        self._post_started = False
        self._reason = 'OFFLINE_ONLY_EXECUTOR_UNPROVEN'
        self._reviewed = False
        self._finished = False
        self._blocked = []

    def review_inventory(self,inventory):
        need(not self._normal_stopped and not self._post_started and self._pending is None and not self._reviewed)
        prior = self._recorder.records().get('AUDIT_PRE')
        need(prior is not None and prior['status']=='OBSERVED')
        need(observer.same(inventory,prior['summary']['inventory']))
        self._reviewed = True

    def request(self,slot):
        need(not self._finished and self._pending is None)
        descriptor = next((x for x in self._slots if x['slot']==slot),None)
        need(descriptor is not None)
        if descriptor['mutating']:
            self._normal_stopped = True
            self._reason = 'BLOCKED_EXECUTION_ROLE_UNPROVEN_NO_LIVE_AUTHORITY'
            if slot not in self._blocked:self._blocked.append(slot)
            raise recording.Rejected()
        if descriptor['postflight']:
            need('PROJECT_PRE' in self._recorder.records() and self._normal_stopped)
            need(self._post_index<len(self._post) and slot==self._post[self._post_index])
            self._post_started = True
        else:
            need(not self._normal_stopped and not self._post_started)
            need(self._normal_index<len(self._normal) and slot==self._normal[self._normal_index])
            if slot=='REST_CONFIG_PRE':need(self._reviewed)
        binding = self._recorder.reserve(slot,observer.digest(descriptor))
        self._pending = binding
        return {'binding':deepcopy(binding),'descriptor':deepcopy(descriptor),'dispatch_allowed':False}

    def stop_normal(self):
        need(self._pending is None and not self._finished)
        self._normal_stopped = True
        self._reason = 'EXPLICIT_OFFLINE_POSTFLIGHT_ONLY'

    def _complete(self,entry):
        slot = self._pending['slot']
        if slot in self._post:
            self._post_index += 1
        elif entry['status']=='OBSERVED':
            self._normal_index += 1
            if slot.startswith('AUDIT'):
                summary = entry['summary']
                # Observer ownership false is recorded, not forged into writer authority.
                if summary['stage']!=0 or any(x!='policy_owner_ok' for x in summary['failed_preconditions']):
                    self._normal_stopped = True;self._reason = 'READONLY_PRECONDITION_NOT_MET'
                if slot=='AUDIT_READY':
                    old = self._recorder.records()['AUDIT_PRE']['summary']
                    if any(old[k]!=summary[k] for k in ('inventory_sha256','invariant_sha256','catalog_executor_sha256')):
                        self._normal_stopped = True;self._reason = 'READY_OBSERVATION_DRIFT'
        else:
            self._normal_stopped = True;self._reason = 'NORMAL_OBSERVATION_FAILED'
        self._pending = None
        return entry

    def fail_pending(self,code):
        need(self._pending is not None and not self._finished)
        return self._complete(self._recorder.failure(self._pending['slot'],code))

    def receive_stream(self,binding,total_bytes,digest,frames):
        need(self._pending is not None and not self._finished)
        slot = self._pending['slot']
        envelope = None
        try:
            need(observer.same(binding,self._pending))
            envelope = recording.MemoryEnvelope(binding,total_bytes,digest)
            for packet,data in frames:envelope.append(packet,data)
            value = envelope.finish()
        except Exception:
            return self.fail_pending('ENVELOPE_REJECTED')
        finally:
            if envelope is not None:envelope.data.clear()
        try:
            descriptor = next(x for x in self._slots if x['slot']==slot)
            if descriptor['operation'].startswith('mcp__'):
                value = recording.unwrap(value)
            if slot.startswith('PROJECT'):
                entry = self._recorder.project(slot,value)
            elif slot.startswith(('AUDIT','NAMESPACE')):
                column = 'd1_readonly_audit' if slot.startswith('AUDIT') else 'd1_readonly_namespace'
                need(type(value) is list and len(value)==1 and type(value[0]) is dict and set(value[0])=={column})
                value = value[0][column]
                if slot.startswith('AUDIT'):
                    entry = self._recorder.audit(slot,value,read(BLUEPRINT))
                else:
                    if slot=='NAMESPACE_POST':
                        audit = self._recorder.records().get('AUDIT_POST')
                        need(audit is not None and audit['status'].startswith('OBSERVED') and 'stage' in audit['summary'])
                        stage = audit['summary']['stage']
                    else:stage = 0
                    entry = self._recorder.namespace(slot,value,stage=stage)
            else:entry = self._recorder.http(slot,value)
        except Exception:
            return self.fail_pending('OBSERVATION_INVALID')
        return self._complete(entry)

    def feed_synthetic_response(self,request,value):
        """Convenience codec for fixtures, not a trusted live response adapter."""
        data = observer.canonical(value)
        envelope = recording.MemoryEnvelope(request['binding'],len(data),hashlib.sha256(data).hexdigest())
        frames = ((envelope.frame(seq,data[offset:offset+recording.CHUNK]),data[offset:offset+recording.CHUNK])
                  for seq,offset in enumerate(range(0,len(data),recording.CHUNK)))
        return self.receive_stream(request['binding'],len(data),hashlib.sha256(data).hexdigest(),frames)

    def assessment(self):
        records = self._recorder.records()
        return {**self._recorder.assessment(),'kind':'NOURA_D1_INTEGRATION_OFFLINE_V01_ASSESSMENT',
            'status':'OFFLINE_POSTFLIGHT_COMPLETE_NO_DEPLOYMENT' if self._post_index==len(self._post) else 'OFFLINE_PARTIAL_NO_DEPLOYMENT',
            'reason':self._reason,'postflight_slots_recorded':self._post_index,
            'all_postflight_observations_valid':self._post_index==len(self._post) and all(
                records[x]['status']=='OBSERVED' for x in self._post),
            'blocked_mutations':list(self._blocked),'manual_inventory_reviewed':self._reviewed,
            'unrequested_slots':[x['slot'] for x in self._slots if x['slot'] not in records],
            'request_pending':self._pending is not None,'real_key_input':False,
            'manifest_sha256':sha(MANIFEST),'capsule_sha256':sha(CAPSULE),'resume_or_live_authority':False}

    def finalize(self,directory):
        need(not self._finished and self._pending is None)
        directory = environment.synthetic_directory(directory)
        body = self.assessment()
        packet = {'body':body,'seal':hmac.new(recording.SYNTHETIC_KEY,observer.canonical(body),'sha256').hexdigest()}
        with (directory/'offline-session-result.json').open('xb') as output:
            output.write(observer.canonical(packet))
        self._finished = True
        return body


def readback(directory):
    directory = environment.synthetic_directory(directory)
    packet = read(directory/'offline-session-result.json')
    need(set(packet)=={'body','seal'})
    expected = hmac.new(recording.SYNTHETIC_KEY,observer.canonical(packet['body']),'sha256').hexdigest()
    need(type(packet['seal']) is str and hmac.compare_digest(packet['seal'],expected))
    body = packet['body']
    need(body['kind']=='NOURA_D1_INTEGRATION_OFFLINE_V01_ASSESSMENT' and body['run'].startswith('SYNTHETIC-'))
    need(body['manifest_sha256']==sha(MANIFEST) and body['capsule_sha256']==sha(CAPSULE)
         and body['mutation_permitted'] is False and body['deployment_pass'] is False
         and body['resume_or_live_authority'] is False)
    return body


def main(argv=None):
    class Quiet(argparse.ArgumentParser):
        def error(self,_):self.exit(2,'OFFLINE_INTEGRATION_ARGUMENTS_REJECTED\n')
    parser = Quiet();parser.add_argument('--check',action='store_true');args = parser.parse_args(argv)
    if args.check:check_package()
    print('{"status":"OFFLINE_INTEGRATION_ONLY_NO_LIVE_MODE","DEV_calls":0,"key_input":false,"Flutter_write_gate":false}')
    return 0


if __name__=='__main__':raise SystemExit(main())
