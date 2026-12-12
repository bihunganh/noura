"""M3 clock controller. No network transport or Auth; connector bridge is separate.

Default checks are offline. --serve requires a separately pinned owner start.
"""
from __future__ import annotations

import argparse
from datetime import datetime, timezone
from fractions import Fraction
import hashlib
import json
import os
from pathlib import Path
import queue
import re
import subprocess
import sys
import threading
import time
import uuid

import r0_runner as c
import sdk_read_runner as metadata

REPO = c.REPO
PLAN = REPO / 'docs/m3/PROGRESS_M3_CLOCK_DIAGNOSTIC_MANIFEST_20261207.json'
CAPSULE = REPO / 'docs/m3/PROGRESS_M3_CLOCK_BUILD_CAPSULE_20261207.json'
HELPER = REPO / 'test/runtime/support/progress_clock_capture_helper.dart'
DART = Path('C:/flutter/bin/cache/dart-sdk/bin/dartvm.exe')
LIVE = 'LIVE_CLOCK_CLIENT_CAPTURE'
SYNTHETIC = 'SYNTHETIC_CLOCK_CLIENT_CAPTURE_NOT_DEV'
STEP_IDS = ['PROJECT_PRE', 'EXACT34_PRE', 'CP01', 'CP02', 'CP03', 'EXACT34_POST', 'PROJECT_POST']


class ClockError(Exception):
    def __init__(self, code='CLOCK_PROTOCOL_STOP'):
        super().__init__(code)


def need(value, code='CLOCK_PROTOCOL_STOP'):
    if not value:
        raise ClockError(code)


def exact(value, keys):
    need(type(value) is dict and set(value) == set(keys), 'CLOCK_FIELDS')


def canonical(value):
    return json.dumps(value, ensure_ascii=False, separators=(',', ':'))


def read(path):
    need(Path(path).stat().st_size <= 262144, 'CLOCK_FILE_LIMIT')
    return c.read(path)


def write(path, value):
    data = (canonical(value) + '\n').encode('utf-8')
    with Path(path).open('xb') as file:
        file.write(data)
        file.flush()
        os.fsync(file.fileno())


def package(capsule=CAPSULE):
    metadata.package()  # Frozen original246 + Git/index boundary.
    w, plan = read(capsule), read(PLAN)
    need(w['purpose'] == 'M3_CLOCK_CAPTURE_OFFLINE_BUILD', 'CLOCK_CAPSULE')
    need(w['plan_sha256'] == c.sha(PLAN), 'CLOCK_PLAN_PIN')
    for rel, digest in plan['source_sha256'].items():
        path = (REPO / rel).resolve()
        need(path.is_relative_to(REPO) and c.sha(path) == digest, 'CLOCK_APPROVED_SOURCE_PIN')
    for rel, digest in w['source_sha256'].items():
        path = (REPO / rel).resolve()
        need(path.is_relative_to(REPO) and c.sha(path) == digest, 'CLOCK_BUILD_SOURCE_PIN')
    need(set(plan['source_sha256']) <= set(w['source_sha256']), 'CLOCK_SOURCE_SET')
    required = {HELPER.relative_to(REPO).as_posix(), Path(__file__).relative_to(REPO).as_posix(),
                'tools/progress_runtime/clock_probe_bridge.cjs',
                'tools/progress_runtime/test_clock_probe_controller.py',
                'test/features/progress/progress_clock_capture_helper_test.dart',
                'docs/m3/PROGRESS_M3_CLOCK_BUILD_APPROVAL_20261207.json'}
    need(required <= set(w['source_sha256']), 'CLOCK_BUILD_SOURCE_SET')
    need(w['runtime']['path'] == DART.as_posix() and w['runtime']['sha256'] == c.sha(DART), 'CLOCK_RUNTIME_PIN')
    launcher=Path('C:/flutter/bin/cache/dart-sdk/bin/dart.exe')
    need(w['runtime']['launcher_path']==launcher.as_posix()
         and w['runtime']['launcher_sha256']==c.sha(launcher),'CLOCK_LAUNCHER_PIN')
    need(w['Flutter_write_gate'] is False and w['Auth_allowed'] is False, 'CLOCK_GATES')
    approval = read(REPO / 'docs/m3/PROGRESS_M3_CLOCK_BUILD_APPROVAL_20261207.json')
    need(approval['offline_build_review_approved'] is True and approval['measurement_start_approved'] is False
         and approval['approved_plan_sha256']==w['plan_sha256'] and approval['DEV_queries_allowed'] is False
         and approval['App_Auth_allowed'] is False and approval['Flutter_write_gate'] is False,
         'CLOCK_BUILD_APPROVAL')
    for run, hashes in w['historical_run_files_sha256'].items():
        category = 'm3-sdk-read-live' if run.startswith('30725') else 'm3-sdk-read-diagnostic-live'
        directory = Path(os.environ['LOCALAPPDATA']) / 'NouraAI/validation' / category / run
        need(all(c.sha(directory / p) == digest for p, digest in hashes.items()), 'CLOCK_PRIOR_RUN_PIN')
    return w, plan


def permit(w):
    need(w.get('live_permitted') is True and w.get('measurement_start_approved') is True,
         'CLOCK_MEASUREMENT_NOT_APPROVED')
    run = w.get('measurement_run_id')
    need(isinstance(run, str) and str(uuid.UUID(run)) == run, 'CLOCK_RUN_ID')
    rel = w.get('start_authorization_file', '')
    need(re.fullmatch(r'docs/m3/PROGRESS_M3_CLOCK_START_\d{8}\.json', rel) is not None
         and rel in w['source_sha256'], 'CLOCK_START_PIN')
    a = read(REPO / rel)
    need(a['measurement_start_approved'] is True and a['measurement_run_id'] == run
         and a['plan_sha256'] == w['plan_sha256'] and bool(a['owner_statement'].strip()), 'CLOCK_START_BINDING')


def live_root(run):
    need(str(uuid.UUID(run)) == run, 'CLOCK_RUN_ID')
    base = (Path(os.environ['LOCALAPPDATA']) / 'NouraAI/validation/m3-clock-live').resolve()
    result = (base / run).resolve()
    need(result.is_relative_to(base) and not result.is_relative_to(REPO), 'CLOCK_ROOT')
    return result


def classify(sample, rules):
    """Integer/Fraction arithmetic; no clock reads or midpoint inference."""
    freq = sample['frequency_hz']
    if type(freq) is not int or freq <= 0:
        return {'classification': 'INVALID_FREQUENCY'}
    values = [sample[k] for k in ('client_send_us', 'client_receive_us', 'server_us')]
    ticks = sample['ticks']
    if len(ticks) != 4 or any(type(v) is not int for v in values + ticks):
        return {'classification': 'INVALID_FIELDS'}
    a, b, z, e = ticks
    if not 0 <= a <= b <= z <= e:
        return {'classification': 'INVALID_TICKS'}
    c0, c1, server = values
    if c1 < c0:
        return {'classification': 'INVALID_WALL'}
    if max(Fraction((b-a)*1000000, freq), Fraction((e-z)*1000000, freq)) > rules['endpoint_bracket_limit_us']:
        return {'classification': 'INVALID_ENDPOINT'}
    minimum = ((z-b)*1000000) // freq
    maximum = -(-((e-a)*1000000) // freq)
    if maximum > rules['maximum_window_us']:
        return {'classification': 'INVALID_WINDOW'}
    tolerance = rules['wall_monotonic_tolerance_us']
    if not minimum-tolerance <= c1-c0 <= maximum+tolerance:
        return {'classification': 'INVALID_WALL_MONOTONIC'}
    pad = rules['uncertainty_pad_us']
    lo, hi = server-c1-pad, server-c0+pad
    verdict = 'SERVER_AHEAD_AT_SAMPLE' if lo > 0 else 'SERVER_BEHIND_AT_SAMPLE' if hi < 0 else 'INCONCLUSIVE'
    return {'classification': verdict, 'lower_us': lo, 'upper_us': hi,
            'mono_min_us': minimum, 'mono_max_us': maximum}


def aggregate(values):
    labels = [v['classification'] for v in values]
    if any(v.startswith('INVALID') for v in labels):
        return 'INVALID_BATCH_STOPPED'
    if len(labels) != 3:
        return 'INCOMPLETE'
    if all(v == 'SERVER_AHEAD_AT_SAMPLE' for v in labels):
        return 'CONSISTENT_SERVER_AHEAD_AT_SAMPLE_TIMES'
    if all(v == 'SERVER_BEHIND_AT_SAMPLE' for v in labels):
        return 'CONSISTENT_SERVER_BEHIND_AT_SAMPLE_TIMES'
    return 'INCONCLUSIVE'


def server_frame(payload, sample):
    rows = c.unwrap(payload)
    need(type(rows) is list and len(rows) == 1, 'CLOCK_REPLY_ROWS')
    exact(rows[0], {'clock_probe'})
    result = rows[0]['clock_probe']
    exact(result, {'protocol', 'sample_id', 'sample_nonce', 'server_utc'})
    need(result['protocol'] == 'noura-m3-clock-sample-v1' and result['sample_id'] == sample['sample_id']
         and result['sample_nonce'] == sample['sample_nonce'], 'CLOCK_REPLY_BINDING')
    stamp = result['server_utc']
    need(type(stamp) is str and re.fullmatch(r'\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{6}Z', stamp) is not None,
         'CLOCK_SERVER_TIME')
    try:
        instant = datetime.fromisoformat(stamp.replace('Z', '+00:00'))
    except Exception:
        raise ClockError('CLOCK_SERVER_TIME') from None
    delta = instant - datetime(1970, 1, 1, tzinfo=timezone.utc)
    return result, (delta.days*86400+delta.seconds)*1000000+delta.microseconds


class DartHelper:
    """Local persistent pipe only. No connector/network in this class."""
    def __init__(self, root, plan, kind, run):
        self.root = Path(root) / 'client'
        self.root.mkdir(exist_ok=False)
        self.run, self.kind = run, kind
        self.config = {'run_id': run, 'instance_id': str(uuid.uuid4()), 'kind': kind,
                       'runtime_sha256': c.sha(DART), 'helper_sha256': c.sha(HELPER),
                       'runtime_path': DART.as_posix(), 'helper_path': HELPER.as_posix(),
                       'directory': self.root.as_posix(),
                       'samples': [{k:s[k] for k in ('sample_id','sample_nonce')} for s in plan['samples']]}
        config_path = self.root / 'config.json'
        write(config_path, self.config)
        self.process = subprocess.Popen([str(DART), str(HELPER), '--config', str(config_path)],
            cwd=REPO, env=c.child_environment({}), stdin=subprocess.PIPE, stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL, text=True, encoding='utf-8', bufsize=1)
        self.messages = queue.Queue()
        def pump():
            try:
                while True:
                    line = self.process.stdout.readline(4098)
                    if not line:
                        break
                    need(len(line) <= 4097 and line.endswith('\n'), 'CLOCK_HELPER_LINE_LIMIT')
                    self.messages.put(json.loads(line))
            except Exception:
                self.messages.put({'notice':'PIPE_FAILED'})
            finally:
                self.messages.put({'notice':'EOF'})
        self.reader = threading.Thread(target=pump, daemon=True)
        self.reader.start()
        try:
            need(self._message()['notice'] == 'READY', 'CLOCK_HELPER_START')
            self.header = read(self.root / 'header.json')
            exact(self.header, {'protocol','kind','run_id','instance_id','pid','frequency_hz','runtime_sha256','helper_sha256'})
            need(self.header['protocol'] == 'noura-clock-client-header-v1'
                 and self.header['pid'] == self.process.pid and type(self.header['frequency_hz']) is int
                 and self.header['frequency_hz'] > 0, 'CLOCK_HELPER_PID')
            for k in ('run_id','instance_id','kind','runtime_sha256','helper_sha256'):
                need(self.header[k] == self.config[k], 'CLOCK_HELPER_BINDING')
        except Exception as error:
            self.abort()
            if type(error) is ClockError:
                raise
            raise ClockError('CLOCK_HELPER_START') from None
        self.sequence, self.last_tick = 0, -1

    def _message(self):
        try:
            return self.messages.get(timeout=12)
        except queue.Empty:
            raise ClockError('CLOCK_HELPER_ACK_TIMEOUT') from None

    def capture(self, sample, phase):
        need(self.process.poll() is None, 'CLOCK_HELPER_EXITED')
        command = {'run_id':self.run,'seq':self.sequence+1,'command':phase,
                   'sample_id':sample['sample_id'],'sample_nonce':sample['sample_nonce']}
        self.process.stdin.write(canonical(command)+'\n'); self.process.stdin.flush()
        ack = self._message()
        name = sample['sample_id']+'.'+phase.lower()+'.json'
        need(ack == {'notice':'ACK','file':name,'seq':self.sequence+1}, 'CLOCK_HELPER_ACK')
        event = read(self.root / name)
        exact(event, set(self.header)|{'seq','phase','sample_id','sample_nonce','client_wall_utc_us','m_a_ticks','m_b_ticks'})
        for k,v in self.header.items():
            need(event[k] == ('noura-clock-client-event-v1' if k=='protocol' else v), 'CLOCK_HELPER_EVENT_BINDING')
        need(event['seq'] == self.sequence+1 and event['phase']==phase
             and event['sample_id']==sample['sample_id'] and event['sample_nonce']==sample['sample_nonce'], 'CLOCK_HELPER_SEQUENCE')
        need(all(type(event[k]) is int for k in ('client_wall_utc_us','m_a_ticks','m_b_ticks'))
             and event['m_b_ticks'] >= event['m_a_ticks'] >= max(self.last_tick,0), 'CLOCK_HELPER_TICKS')
        self.last_tick = event['m_b_ticks']; self.sequence += 1
        return event

    def finish(self):
        self.process.stdin.write('{"command":"FINISH"}\n');self.process.stdin.flush()
        need(self._message() == {'notice':'COMPLETE'}, 'CLOCK_HELPER_FINISH')
        self.process.wait(timeout=3)
        need(self.process.returncode == 0 and (self.root/'complete.json').exists(), 'CLOCK_HELPER_COMPLETE')
        self._close_pipes()

    def abort(self):
        try:
            if self.process.poll() is None:
                self.process.stdin.write('{"command":"ABORT"}\n');self.process.stdin.flush()
                self.process.wait(timeout=3)
        except Exception:
            if self.process.poll() is None:
                self.process.kill(); self.process.wait(timeout=3)
        self._close_pipes()

    def _close_pipes(self):
        for pipe in (self.process.stdin,self.process.stdout):
            try:pipe.close()
            except Exception:pass


class Controller:
    """One action at a time; dispatch reservation is durable before bridge I/O."""
    def __init__(self, directory, plan, *, kind, run, helper_factory=DartHelper):
        self.root, self.plan, self.kind, self.run = Path(directory), plan, kind, run
        need(kind in {LIVE,SYNTHETIC}, 'CLOCK_KIND')
        self.step, self.serial, self.pending = 0, 0, None
        self.helper, self.helper_factory = None, helper_factory
        self.samples, self.project, self.pre, self.post = [], None, None, None
        self.failure, self.unresolved, self.postflight = None, False, False
        self.started = time.monotonic()

    def journal(self, name, fields):
        self.serial += 1
        write(self.root/f'{self.serial:03}-{name}.json', {'kind':self.kind,'run_id':self.run,**fields})

    def _stop(self, reason):
        self.failure = reason
        if self.helper:
            self.helper.abort()
        self.journal('stop',{'reason':reason,'postflight':'PENDING'})
        self.step = 5 if self.pre is not None else 7

    def next(self):
        need(self.pending is None, 'CLOCK_ACTION_PENDING')
        if self.step >= 7 or self.unresolved:
            return {'notice':'DONE','status':self.result()['status']}
        name = STEP_IDS[self.step]
        if name.startswith('CP'):
            if time.monotonic()-self.started > 120:
                self._stop('CAPTURE_DEADLINE')
                return {'notice':'LOCAL_CAPTURE_STOPPED','reason':self.failure}
            try:
                if self.helper is None:
                    self.helper = self.helper_factory(self.root,self.plan,self.kind,self.run)
                before = self.helper.capture(self.plan['samples'][self.step-2],'BEFORE')
            except Exception:
                self._stop('CLOCK_BEFORE_CAPTURE_FAILED')
                return {'notice':'LOCAL_CAPTURE_STOPPED','reason':self.failure}
        else:
            before = None
        action = {'call_id':str(uuid.uuid4()),'step':name,'tool':'list_projects' if name.startswith('PROJECT') else 'execute_sql'}
        if action['tool']=='list_projects':
            action['arguments']={}
        else:
            spec=self.plan['samples'][self.step-2] if before else self.plan['metadata_sql']
            file=spec.get('sql_file',spec.get('file'));digest=spec.get('sql_sha256',spec.get('sha256'))
            need(c.sha(REPO/file)==digest,'CLOCK_QUERY_PIN')
            action['arguments']={'project_id':self.plan['target']['project_id'],'query':(REPO/file).read_text(encoding='utf-8')}
        self.pending={'action':action,'before':before,'dispatched':False}
        self.journal('reserved',{'step':name,'call_id':action['call_id'],'tool':action['tool']})
        return action

    def dispatch(self, call_id):
        need(self.pending is not None and self.pending['action']['call_id']==call_id
             and not self.pending['dispatched'],'CLOCK_DISPATCH_REPLAY')
        self.pending['dispatched']=True
        self.journal('dispatched',{'call_id':call_id,'step':self.pending['action']['step']})
        return {'notice':'DISPATCHED','call_id':call_id}

    def reply(self, call_id, payload):
        need(self.pending is not None and self.pending['dispatched']
             and self.pending['action']['call_id']==call_id,'CLOCK_REPLY_CALL_ID')
        pending=self.pending;self.pending=None
        name=pending['action']['step']
        self.journal('reply-received',{'step':name,'call_id':call_id})
        known_finished=False
        try:
            need(len(canonical(payload)) <= 262144,'CLOCK_REPLY_LIMIT')
            need(not (isinstance(payload,dict) and payload.get('isError') is True),'CLOCK_TOOL_ERROR')
            if name.startswith('PROJECT'):
                body=c.unwrap(payload)
                projects=body['projects'] if type(body) is dict else body
                need(type(projects) is list,'CLOCK_PROJECT_SHAPE')
                values=[{k:p[k] for k in ('id','name','region','status')} for p in projects if p.get('id')==self.plan['target']['project_id']]
                need(values==[{'id':c.PROJECT,'name':'noura-dev','region':'ap-southeast-1','status':'ACTIVE_HEALTHY'}],'CLOCK_PROJECT')
                known_finished=True
                self.project=values[0];write(self.root/(name.lower()+'.json'),{'kind':self.kind,'project':self.project})
                if name=='PROJECT_POST':
                    self.post['project']=self.project;metadata.metadata(self.post,'post')
                    need(metadata.stable(self.pre)==metadata.stable(self.post),'CLOCK_STATE_DRIFT')
                    self.postflight=True
            elif name.startswith('EXACT34'):
                rows=c.unwrap(payload);need(type(rows) is list and len(rows)==1,'CLOCK_METADATA_SHAPE')
                exact(rows[0],{'sdk_read_metadata'})
                known_finished=True
                stage='pre' if name=='EXACT34_PRE' else 'post'
                value={'evidence_kind':'MCP_READONLY_M3_SDK_READ_METADATA','stage':stage,'project':self.project,'database':rows[0]['sdk_read_metadata']}
                metadata.metadata(value,stage)
                write(self.root/(name.lower()+'.json'),{'kind':self.kind,'metadata':value})
                if stage=='pre':self.pre=value
                else:self.post=value
            else:
                spec=self.plan['samples'][self.step-2]
                frame,server=server_frame(payload,spec)
                known_finished=True
                write(self.root/(name+'.server.json'),{'kind':self.kind,'clock_probe':frame})
                after=self.helper.capture(spec,'AFTER')
                before=pending['before']
                sample={'sample_id':name,'server_utc':frame['server_utc'],'sample_nonce':spec['sample_nonce'],
                        'client_send_us':before['client_wall_utc_us'],'client_receive_us':after['client_wall_utc_us'],
                        'server_us':server,'ticks':[before['m_a_ticks'],before['m_b_ticks'],after['m_a_ticks'],after['m_b_ticks']],
                        'frequency_hz':after['frequency_hz']}
                outcome=classify(sample,self.plan['analysis'])
                write(self.root/(name+'.sample.json'),{'kind':self.kind,**sample,**outcome})
                self.samples.append(outcome)
                if outcome['classification'].startswith('INVALID'):
                    self._stop(outcome['classification']);return {'notice':'STOPPED','reason':self.failure}
                if name=='CP03':self.helper.finish()
            self.step+=1
            return {'notice':'ACCEPTED','call_id':call_id}
        except Exception as error:
            reason=str(error) if type(error) is ClockError else 'CLOCK_REPLY_OR_CAPTURE_INVALID'
            # Only our fixed enums, never external exception messages.
            if not known_finished:
                self.unresolved=True;self.failure='CONNECTOR_OUTCOME_AMBIGUOUS';self.step=7
                if self.helper:self.helper.abort()
                self.journal('unresolved',{'call_id':call_id,'reason':self.failure,'postflight':'PENDING'})
            elif name in {'EXACT34_POST','PROJECT_POST'}:
                self.failure='CLOCK_POSTFLIGHT_INVALID';self.step=7
                self.journal('postflight-invalid',{'reason':self.failure})
            else:self._stop(reason)
            return {'notice':'STOPPED','reason':self.failure}

    def ambiguous(self,call_id):
        need(self.pending is not None and self.pending['action']['call_id']==call_id,'CLOCK_UNKNOWN_CALL')
        self.unresolved=True
        if self.helper:self.helper.abort()
        self.journal('unresolved',{'call_id':call_id,'reason':'CONNECTOR_OUTCOME_AMBIGUOUS','postflight':'PENDING'})
        return {'notice':'STOPPED','reason':'CONNECTOR_OUTCOME_AMBIGUOUS'}

    def result(self):
        status='POSTFLIGHT_PENDING' if not self.postflight else 'STOPPED_CAPTURE' if self.failure else 'CLOCK_OBSERVATIONS_REVIEW_REQUIRED'
        return {'kind':self.kind,'run_id':self.run,'status':status,'classification':aggregate(self.samples),
                'sample_count':len(self.samples),'postflight_verified':self.postflight,'failure':self.failure,
                'unresolved_call':self.unresolved,'App_Auth_requests':0,'Flutter_write_gate':False,
                'historical_SR_cause':'NOT_ESTABLISHED','M3':'PARTIAL'}


def serve(w,plan):
    permit(w)  # BEFORE root/helper/claim or connector action exposure.
    root=live_root(w['measurement_run_id']);root.mkdir(parents=True,exist_ok=False)
    write(root/'claim.json',{'run_id':w['measurement_run_id'],'capsule_sha256':c.sha(CAPSULE),'plan_sha256':c.sha(PLAN)})
    controller=Controller(root,plan,kind=LIVE,run=w['measurement_run_id'])
    print(canonical({'notice':'READY'}),flush=True)
    try:
        while True:
            line=sys.stdin.buffer.readline(262145)
            need(line and len(line)<=262144 and line.endswith(b'\n'),'CLOCK_INPUT_LIMIT')
            request=json.loads(line)
            op=request.get('op')
            if op=='next':exact(request,{'op'});answer=controller.next()
            elif op=='dispatch':exact(request,{'op','call_id'});answer=controller.dispatch(request['call_id'])
            elif op=='reply':exact(request,{'op','call_id','payload'});answer=controller.reply(request['call_id'],request['payload'])
            elif op=='ambiguous':exact(request,{'op','call_id'});answer=controller.ambiguous(request['call_id'])
            elif op=='finish':
                exact(request,{'op'});need(controller.step>=7 or controller.unresolved,'CLOCK_NOT_FINISHED')
                answer=controller.result();write(root/'result.json',answer)
                print(canonical(answer),flush=True);return 0
            else:raise ClockError('CLOCK_COMMAND')
            print(canonical(answer),flush=True)
    except Exception:
        if controller.pending and controller.pending['dispatched']:
            controller.ambiguous(controller.pending['action']['call_id'])
        else:
            controller._stop('CLOCK_INPUT_OR_IO_FAILED')
        if not (root/'result.json').exists():write(root/'result.json',controller.result())
        raise ClockError('CLOCK_SERVE_STOPPED') from None
    finally:
        if controller.helper:controller.helper.abort()


def main(argv=None):
    class QuietParser(argparse.ArgumentParser):
        def error(self,_message):self.exit(2,'CLOCK_ARGUMENTS_INVALID_REDACTED\n')
    p=QuietParser(description=__doc__)
    p.add_argument('--check',action='store_true');p.add_argument('--serve',action='store_true')
    args=p.parse_args(argv)
    try:
        w,plan=package()
        if args.serve:return serve(w,plan)
        print('CLOCK_BUILD_OFFLINE_CHECK_PASS');return 0
    except Exception as error:
        print(str(error) if type(error) is ClockError else 'CLOCK_STOP_REDACTED',file=sys.stderr);return 2


if __name__=='__main__':raise SystemExit(main())
