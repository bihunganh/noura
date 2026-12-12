"""B1 offline issued-time package, strict result validator and synthetic controller.

No getpass, Auth, SDK URL input, MCP connector, live root or live dispatcher.
--live/--serve are unconditionally denied before package/root/child/input access.
"""
from __future__ import annotations

from copy import deepcopy
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time

import r0_runner as common
import sdk_read_runner as metadata

REPO = Path(__file__).resolve().parents[2]
PLAN = REPO / 'docs/m3/PROGRESS_M3_ISSUED_TIME_MANIFEST_20261207.json'
CAPSULE = REPO / 'docs/m3/PROGRESS_M3_ISSUED_TIME_BUILD_20261207.json'
APPROVAL = REPO / 'docs/m3/PROGRESS_M3_ISSUED_TIME_BUILD_APPROVAL_20261207.json'
FLUTTER = Path('C:/flutter/bin/flutter.bat')
CHILD = 'test/runtime/progress_issued_time_offline_test.dart'
SIGNED = ('issued_minus_observer_us', 'issued_minus_sdk_us', 'sdk_minus_observer_us',
          'ttl_us', 'remaining_at_sdk_us', 'wall_dispatch_to_observer_us', 'wall_dispatch_to_sdk_us')
DURATIONS = ('monotonic_dispatch_to_observer_us', 'monotonic_dispatch_to_sdk_us',
             'observer_clock_bracket_us', 'sdk_clock_bracket_us')
TIMES = SIGNED + DURATIONS
STEPS = ('PROJECT_PRE', 'EXACT34_PRE', 'APP_OFFLINE', 'EXACT34_POST', 'PROJECT_POST')
PROJECT = {'id': common.PROJECT, 'name': 'noura-dev', 'region': 'ap-southeast-1', 'status': 'ACTIVE_HEALTHY'}


class IssuedError(Exception):
    """Only fixed internal codes escape; no SDK/IO payload string conversion."""


def need(condition, code='ISSUED_PROTOCOL_STOP'):
    if not condition:
        raise IssuedError(code)


def exact(value, keys):
    need(type(value) is dict and set(value) == set(keys), 'ISSUED_FIELDS')


def read(path):
    def pairs(items):
        out = {}
        for k, v in items:
            need(k not in out, 'ISSUED_DUPLICATE_KEY')
            out[k] = v
        return out
    raw = Path(path).read_bytes()
    need(len(raw) <= 1048576, 'ISSUED_FILE_LIMIT')
    return json.loads(raw.decode('utf-8'), object_pairs_hook=pairs)


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def write_new(path, value):
    with Path(path).open('x', encoding='utf-8', newline='\n') as file:
        file.write(json.dumps(value, sort_keys=True, separators=(',', ':')) + '\n')
        file.flush()
        os.fsync(file.fileno())


def package(capsule=None):
    w, plan = read(capsule or CAPSULE), read(PLAN)
    need(w['kind'] == 'NOURA_M3_ISSUED_TIME_OFFLINE_BUILD_V1', 'ISSUED_CAPSULE_KIND')
    need(w['B1_build_approved'] is True and w['live_permitted'] is False and
         w['Auth_allowed'] is False and w['DEV_measurement_allowed'] is False and
         w['run_id'] is None and w['Flutter_write_gate'] is False, 'ISSUED_BUILD_ONLY')
    need(w['plan_sha256'] == sha(PLAN), 'ISSUED_PLAN_PIN')
    approval = read(APPROVAL)
    need(approval['B1_build_approved'] is True and approval['B2_live_approved'] is False and
         approval['plan_sha256'] == sha(PLAN) and bool(approval['owner_statement'].strip()), 'ISSUED_BUILD_APPROVAL')
    required = {PLAN.relative_to(REPO).as_posix(), APPROVAL.relative_to(REPO).as_posix(), CHILD,
                'tools/progress_runtime/issued_time_runner.py', 'tools/progress_runtime/test_issued_time_runner.py',
                'tools/progress_runtime/issued_time_offline_checks.py', 'tools/progress_runtime/README_ISSUED_TIME.md',
                'tools/progress_runtime/test_sdk_read_runner.py',
                'test/runtime/support/progress_issued_time_runner.dart', 'test/runtime/support/progress_issued_time_observation.dart'}
    need(required <= set(w['source_sha256']), 'ISSUED_REQUIRED_PINS')
    for name, expected in plan['source_sha256'].items():
        need(sha(REPO / name) == expected, 'ISSUED_PARENT_SOURCE_PIN')
    for name, expected in w['source_sha256'].items():
        p = (REPO / name).resolve()
        need(not Path(name).is_absolute() and p.is_relative_to(REPO), 'ISSUED_SOURCE_PATH')
        need(sha(p) == expected, 'ISSUED_BUILD_SOURCE_PIN')
    need(set(plan['source_sha256']) <= set(w['source_sha256']), 'ISSUED_PIN_COVERAGE')
    for name, expected in w['preserved_external_sha256'].items():
        need(sha(name) == expected, 'ISSUED_EVIDENCE_PIN')
    need(w['preserved_external_sha256'].items() >= plan['preserved_external_sha256'].items(), 'ISSUED_EVIDENCE_COVERAGE')
    need(str(FLUTTER) in w['toolchain_sha256'], 'ISSUED_FLUTTER_PIN')
    for path, expected in w['toolchain_sha256'].items():
        need(sha(path) == expected, 'ISSUED_TOOLCHAIN_DRIFT')
    need(subprocess.check_output(['git', 'branch', '--show-current'], cwd=REPO).decode().strip() == plan['branch'], 'ISSUED_BRANCH')
    need(subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=REPO).decode().strip() == plan['HEAD'], 'ISSUED_HEAD')
    need(not subprocess.check_output(['git', 'diff', '--cached', '--name-only'], cwd=REPO), 'ISSUED_INDEX')
    return w, plan


def timing_schema(v):
    exact(v, {'evidence_kind', 'request_id', 'actor_alias', 'candidate', 'sdk_outcome',
              'runner_policy', 'http_status', 'scope_before', 'scope_after', 'dispose_failed',
              'hook_binding', 'quality', 'sdk_clock_call_count', 'field_availability', *TIMES})
    need(v['evidence_kind'] == 'SYNTHETIC_ISSUED_TIME_CONTEXT_V1' and
         v['request_id'] == 'ITQ03' and v['actor_alias'] == 'A', 'ISSUED_SYNTHETIC_BINDING')
    contract = read(REPO / 'docs/m3/PROGRESS_M3_SDK_READ_DIAGNOSTIC_CONTRACT_20261207.json')
    for key in ('candidate', 'sdk_outcome', 'runner_policy'):
        need(type(v[key]) is str and v[key] in contract[key], 'ISSUED_ENUM')
    need(type(v['hook_binding']) is str and type(v['quality']) is str and v['hook_binding'] in {'absent', 'bound', 'unavailable'} and
         v['quality'] in {'available', 'unavailable', 'inconsistent', 'outOfRange'}, 'ISSUED_QUALITY')
    for key in ('scope_before', 'scope_after', 'dispose_failed'):
        need(type(v[key]) is bool, 'ISSUED_BOOLEAN')
    need(v['http_status'] is None or type(v['http_status']) is int and 100 <= v['http_status'] <= 599, 'ISSUED_HTTP')
    count = v['sdk_clock_call_count']
    need(count is None or type(count) is int and 0 <= count <= 16, 'ISSUED_CALLBACK_COUNT')
    for key in TIMES:
        n = v[key]
        need(n is None or type(n) is int and
             (abs(n) <= 86400000000 if key in SIGNED else 0 <= n <= 120000000), 'ISSUED_NUMERIC_RANGE')
    need(v['field_availability'] == [k for k in TIMES if v[k] is not None], 'ISSUED_AVAILABILITY')
    if v['quality'] == 'available':
        need(v['hook_binding'] == 'bound' and count == 1 and all(v[k] is not None for k in TIMES), 'ISSUED_BOUND_FIELDS')
        need(v['issued_minus_observer_us'] - v['issued_minus_sdk_us'] == v['sdk_minus_observer_us'] and
             v['remaining_at_sdk_us'] == v['ttl_us'] + v['issued_minus_sdk_us'] and
             v['wall_dispatch_to_sdk_us'] - v['wall_dispatch_to_observer_us'] == v['sdk_minus_observer_us'], 'ISSUED_ARITHMETIC')
        need(v['monotonic_dispatch_to_sdk_us'] >= v['monotonic_dispatch_to_observer_us'], 'ISSUED_MONOTONIC_ORDER')
        need(not (v['sdk_outcome'] == 'accepted' and v['issued_minus_sdk_us'] > 0), 'ISSUED_INCONSISTENCY')
        ttl = v['ttl_us']
        if v['candidate'] == 'ttlNonPositive': need(ttl <= 0, 'ISSUED_TTL_CANDIDATE')
        elif v['candidate'] == 'ttlOverLimit': need(ttl > 300000000, 'ISSUED_TTL_CANDIDATE')
        else:
            need(0 < ttl <= 300000000, 'ISSUED_TTL_CANDIDATE')
            if v['candidate'] == 'issuedAfterObserverClock': need(v['issued_minus_observer_us'] > 0, 'ISSUED_OBSERVER_PREDICATE')
            else: need(v['issued_minus_observer_us'] <= 0, 'ISSUED_OBSERVER_PREDICATE')
        if v['sdk_outcome'] == 'accepted': need(0 < ttl <= 300000000 and v['remaining_at_sdk_us'] > 0, 'ISSUED_ACCEPTED_CALENDAR')
    else:
        need(all(v[k] is None for k in TIMES), 'ISSUED_NO_FABRICATED_FIELDS')
    if v['hook_binding'] == 'absent':
        need(count == 0 and v['quality'] == 'unavailable', 'ISSUED_ABSENT')
    return v


def result_schema(r):
    exact(r, {'evidence_kind', 'status', 'stage', 'reason', 'timing', 'trace', 'cleanup',
              'unresolved_call', 'flutter_write_gate', 'fixture_writes', 'Storage_operations', 'M3'})
    need(r['evidence_kind'] == 'SYNTHETIC_ISSUED_TIME_RUN_V1' and r['status'] == 'OFFLINE_REVIEW_REQUIRED', 'ISSUED_RESULT_KIND')
    need(type(r['stage']) is str and type(r['reason']) is str and r['stage'] in {'ENTRY', 'LOGIN', 'GET_USER', 'CONTEXT', 'COMPLETE'} and
         r['reason'] in {'NONE', 'STOPPED_REDACTED', 'DISPOSE_FAILED'}, 'ISSUED_STOP_ENUM')
    need(type(r['cleanup']) is str and r['cleanup'] in {'NOT_ATTEMPTED_UNVERIFIED', 'NOT_CONFIRMED', 'LOCAL_REQUEST_ACCEPTED_NOT_REVOKE_PROOF'}, 'ISSUED_CLEANUP')
    need(r['flutter_write_gate'] is False and type(r['unresolved_call']) is bool and
         type(r['fixture_writes']) is int and type(r['Storage_operations']) is int and
         r['fixture_writes'] == r['Storage_operations'] == 0 and r['M3'] == 'PARTIAL', 'ISSUED_GATES')
    timing_schema(r['timing'])
    trace = r['trace']
    need(type(trace) is list and len(trace) <= 4, 'ISSUED_TRACE_LIMIT')
    ids = []
    for item in trace:
        exact(item, {'request_id', 'http_status', 'response_complete', 'dispatched', 'binding'})
        need(type(item['request_id']) is str and item['request_id'] in {'ITQ01', 'ITQ02', 'ITQ03', 'ITQ04'}, 'ISSUED_REQUEST_ID')
        ids.append(item['request_id'])
        for key in ('response_complete', 'dispatched'):
            need(type(item[key]) is bool, 'ISSUED_TRACE_BOOLEAN')
        need(type(item['binding']) is str and item['binding'] in {'NONE', 'VERIFIED'}, 'ISSUED_TRACE_BINDING')
        status = item['http_status']
        need(status is None or type(status) is int and 100 <= status <= 599, 'ISSUED_TRACE_HTTP')
        need(not item['response_complete'] or item['dispatched'] and status is not None, 'ISSUED_TRACE_CAUSAL')
        need(item['dispatched'] or status is None, 'ISSUED_TRACE_UNSENT')
    need(ids == sorted(set(ids)) and (not ids or ids[0] == 'ITQ01'), 'ISSUED_TRACE_ORDER')
    if any(n in ids for n in ('ITQ03', 'ITQ04')):
        need(ids[:2] == ['ITQ01', 'ITQ02'] and all(x['binding'] == 'VERIFIED' and x['response_complete'] and x['http_status'] == 200 for x in trace[:2]), 'ISSUED_OWNER_PROOF')
    contexts = [x for x in trace if x['request_id'] == 'ITQ03']
    need((contexts and contexts[0]['http_status'] == r['timing']['http_status']) or not contexts and r['timing']['http_status'] is None, 'ISSUED_CONTEXT_STATUS')
    if r['unresolved_call']:
        need(bool(trace) and trace[-1]['dispatched'] and not trace[-1]['response_complete'], 'ISSUED_UNKNOWN_CALL')
    if r['cleanup'] == 'LOCAL_REQUEST_ACCEPTED_NOT_REVOKE_PROOF':
        need(ids[-1:] == ['ITQ04'] and trace[-1]['binding'] == 'VERIFIED' and trace[-1]['response_complete'] and trace[-1]['http_status'] == 204, 'ISSUED_CLEANUP_PROOF')
    return r


class SyntheticController:
    """Local test model only. No executable connector, Auth input or live ID.

    Reserve -> durable dispatch ACK -> reply, one operation at a time. Unknown
    dispatch outcomes permanently stop the model; it never schedules cleanup.
    """
    def __init__(self, directory, *, clock=time.monotonic):
        self.root = Path(directory).resolve()
        need(self.root.is_relative_to(Path(tempfile.gettempdir()).resolve()) and
             self.root.name.startswith('noura-issued-offline-'), 'ISSUED_TEMP_ONLY')
        self.clock, self.start = clock, clock()
        self.pending, self.step, self.serial = None, 0, 0
        self.unresolved, self.failed, self.postflight = False, False, False
        self.project, self.pre, self.post, self.app = None, None, None, None
        write_new(self.root / 'synthetic-claim.json', {'kind': 'SYNTHETIC_OFFLINE_ONLY', 'run_id': None})

    def journal(self, event, **values):
        self.serial += 1
        write_new(self.root / f'{self.serial:03}-{event}.json', {'kind': 'SYNTHETIC_OFFLINE_ONLY', **values})

    def next(self):
        need(self.pending is None and not self.unresolved and not self.failed, 'ISSUED_CONTROLLER_STOPPED')
        need(self.clock() - self.start <= 180, 'ISSUED_TOTAL_TIMEOUT')
        need(self.step < len(STEPS), 'ISSUED_DONE')
        self.pending = {'step': STEPS[self.step], 'dispatched': False, 'reserved': self.clock()}
        self.journal('reserved', step=STEPS[self.step])
        return {'kind': 'SYNTHETIC_OFFLINE_ONLY', 'step': STEPS[self.step]}

    def dispatch(self, step):
        need(self.pending is not None and self.pending['step'] == step and not self.pending['dispatched'], 'ISSUED_DISPATCH_ORDER')
        need(self.clock() - self.pending['reserved'] <= 15, 'ISSUED_RESERVATION_TIMEOUT')
        self.journal('dispatched', step=step)
        self.pending.update(dispatched=True, sent=self.clock())
        return {'notice': 'DISPATCHED_OFFLINE_ONLY', 'step': step}

    def ambiguous(self):
        need(self.pending is not None and self.pending['dispatched'], 'ISSUED_NOT_DISPATCHED')
        self.unresolved = self.failed = True
        self.journal('unknown', step=self.pending['step'])

    def reply(self, step, value):
        need(self.pending is not None and self.pending['step'] == step and self.pending['dispatched'], 'ISSUED_REPLY_ORDER')
        need(not self.unresolved, 'ISSUED_UNKNOWN_NO_FURTHER_ACTION')
        limit = 150 if step == 'APP_OFFLINE' else 15
        if self.clock() - self.pending['sent'] > limit:
            self.ambiguous()
            raise IssuedError('ISSUED_REPLY_TIMEOUT')
        self.journal('reply', step=step)
        self.pending = None
        try:
            need(len(json.dumps(value)) <= 262144, 'ISSUED_REPLY_LIMIT')
            need(not (type(value) is dict and value.get('isError') is True), 'ISSUED_TOOL_ERROR')
            if step.startswith('PROJECT'):
                body = common.unwrap(value)
                projects = body['projects'] if type(body) is dict else body
                need(type(projects) is list, 'ISSUED_PROJECT_SHAPE')
                selected = [{k: p[k] for k in PROJECT} for p in projects if p.get('id') == common.PROJECT]
                need(selected == [PROJECT], 'ISSUED_PROJECT')
                self.project = selected[0]
                if step == 'PROJECT_POST':
                    self.post['project'] = self.project
                    metadata.metadata(self.post, 'post')
                    need(metadata.stable(self.pre) == metadata.stable(self.post), 'ISSUED_STATE_DRIFT')
                    self.postflight = True
            elif step.startswith('EXACT34'):
                rows = common.unwrap(value)
                need(type(rows) is list and len(rows) == 1, 'ISSUED_METADATA_SHAPE')
                exact(rows[0], {'sdk_read_metadata'})
                stage = 'pre' if step == 'EXACT34_PRE' else 'post'
                v = {'evidence_kind': 'MCP_READONLY_M3_SDK_READ_METADATA', 'stage': stage,
                     'project': self.project, 'database': rows[0]['sdk_read_metadata']}
                metadata.metadata(v, stage)  # Same frozen exact34/freshness oracle.
                if stage == 'pre': self.pre = deepcopy(v)
                else: self.post = deepcopy(v)
            else:
                self.app = deepcopy(result_schema(value))
                if self.app['unresolved_call']:
                    self.unresolved = self.failed = True
            self.step += 1
        except Exception:
            self.failed = True
            raise IssuedError('ISSUED_REPLY_REJECTED') from None

    def result(self):
        return {'kind': 'SYNTHETIC_OFFLINE_ONLY', 'postflight': self.postflight,
                'unresolved_call': self.unresolved, 'live_permitted': False, 'run_id': None}


def child_environment(output, source=None):
    source = os.environ if source is None else source
    env = {k: v for k, v in source.items() if k.upper() in
           {'PATH', 'SYSTEMROOT', 'SYSTEMDRIVE', 'WINDIR', 'COMSPEC', 'TEMP', 'TMP', 'USERPROFILE',
            'HOMEDRIVE', 'HOMEPATH', 'APPDATA', 'LOCALAPPDATA', 'PROGRAMDATA',
            'PUB_CACHE', 'FLUTTER_ROOT', 'PATHEXT', 'PROGRAMFILES', 'PROGRAMFILES(X86)',
            'PROGRAMW6432', 'PROCESSOR_ARCHITECTURE', 'NUMBER_OF_PROCESSORS'}}
    env['NOURA_ISSUED_OFFLINE_OUTPUT'] = str(output)
    return env


def offline_child():
    """Finite local Flutter test child; arbitrary paths/credentials are not inputs."""
    package()
    with tempfile.TemporaryDirectory(prefix='noura-issued-offline-') as tmp:
        output = Path(tmp) / 'result.json'
        env = child_environment(output)
        # No shell credentials, dart-define, DEV URL, real key or stdout forwarding.
        try:
            proc = subprocess.run([str(FLUTTER),
                                   '--suppress-analytics', '--no-version-check', 'test',
                                   '--no-pub', '--reporter', 'expanded', CHILD], cwd=REPO,
                                  env=env, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                  stderr=subprocess.DEVNULL, timeout=150)
        except subprocess.TimeoutExpired:
            raise IssuedError('ISSUED_OFFLINE_CHILD_TIMEOUT') from None
        need(proc.returncode == 0, 'ISSUED_OFFLINE_CHILD_FAILED')
        actual = result_schema(read(output))
        # Connect the real Dart producer to the real model controller/oracle.
        # All four admin payloads are explicitly synthetic, never connector I/O.
        from test_sdk_read_runner import synthetic_metadata
        controller = SyntheticController(tmp)
        for step in STEPS:
            action = controller.next()
            need(action['step'] == step, 'ISSUED_OFFLINE_ACTION_ORDER')
            controller.dispatch(step)
            if step.startswith('PROJECT'):
                payload = {'projects': [dict(PROJECT)]}
            elif step.startswith('EXACT34'):
                phase = 'pre' if step.endswith('PRE') else 'post'
                payload = [{'sdk_read_metadata': synthetic_metadata(phase)['database']}]
            else:
                payload = actual
            controller.reply(step, payload)
        need(controller.postflight and not controller.unresolved, 'ISSUED_OFFLINE_POSTFLIGHT_MODEL')
    package()
    return 0


def main(argv=None):
    # Deny forbidden mode BEFORE argument echo, files, roots, prompts or children.
    args = list(sys.argv[1:] if argv is None else argv)
    if any(a in {'--live', '--serve', '--auth', '--start'} for a in args):
        print('ISSUED_LIVE_NOT_APPROVED', file=sys.stderr)
        return 2
    try:
        need(args in [[], ['--check'], ['--offline']], 'ISSUED_ARGUMENTS_INVALID')
        if args == ['--offline']:
            offline_child()
        else:
            package()
        print('ISSUED_OFFLINE_ONLY_PASS_NO_DEV_AUTH')
        return 0
    except Exception as error:
        print(str(error) if type(error) is IssuedError else 'ISSUED_STOP_REDACTED', file=sys.stderr)
        return 2


if __name__ == '__main__':
    raise SystemExit(main())
