"""Separate M3 SDK diagnostic operator. Prepared offline; no start approval.

No automatic retry, credential discovery, write RPC, Storage or device operation.
Old SR package/run evidence is checked read-only, never changed or reused.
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
import sdk_read_runner as parent

REPO = c.REPO
WRAPPER = REPO / 'docs/m3/PROGRESS_M3_SDK_READ_DIAGNOSTIC_RUNNER_20261207.json'
SCOPE = REPO / 'docs/m3/PROGRESS_M3_SDK_READ_DIAGNOSTIC_SCOPE_20261207.json'
CONTRACT = REPO / 'docs/m3/PROGRESS_M3_SDK_READ_DIAGNOSTIC_CONTRACT_20261207.json'
ENTRY = 'test/runtime/progress_sdk_read_diagnostic_live_test.dart'
ENV = 'NOURA_SDK_READ_DIAGNOSTIC_LIVE'
require = c.require


def package(wrapper=WRAPPER):
    # This also rechecks the old 246 pins and old Git boundary, without Auth.
    old, old_scope = parent.package()
    w, s, contract = c.read(wrapper), c.read(SCOPE), c.read(CONTRACT)
    require(w['purpose'] == 'M3_SDK_READ_CONTEXT_DIAGNOSTIC_RUNNER', 'DIAG_PURPOSE')
    require(str(uuid.UUID(w['run_id'])) == w['run_id'] and w['run_id'] != old['run_id'], 'DIAG_RUN_ID')
    require(s == {**old_scope, 'run_id': w['run_id'], 'version': 'm3-sdk-read-diagnostic-v1'}, 'DIAG_SCOPE')
    require(w['scope_sha256'] == c.sha(SCOPE) and w['contract_sha256'] == c.sha(CONTRACT), 'DIAG_DOCUMENT_PIN')
    require(w['parent_wrapper_sha256'] == c.sha(parent.WRAPPER), 'DIAG_PARENT_PIN')
    require(w['flutter_write_gate'] is False and w['storage_allowed'] is False
            and w['fixture_writes_allowed'] is False and w['device_install_run_approved'] is False, 'DIAG_GATES')
    required = set(old['source_sha256']) | {
        'tools/progress_runtime/sdk_read_diagnostic_runner.py',
        'test/runtime/support/progress_sdk_read_diagnostic_runner.dart', ENTRY,
        'test/runtime/support/progress_context_diagnostics.dart',
        'test/features/progress/progress_sdk_read_diagnostic_runner_test.dart',
        'tools/progress_runtime/test_sdk_read_diagnostic_runner.py',
        SCOPE.relative_to(REPO).as_posix(), CONTRACT.relative_to(REPO).as_posix(),
        parent.WRAPPER.relative_to(REPO).as_posix(),
    }
    require(required <= set(w['source_sha256']), 'DIAG_SOURCE_SET')
    for rel, digest in w['source_sha256'].items():
        path = (REPO / rel).resolve()
        require(path.is_relative_to(REPO) and c.sha(path) == digest, 'DIAG_SOURCE_PIN')
    # Fixed contract is cross-checked in tests against Dart enums; no raw-field escape hatch.
    require(contract['version'] == 'noura-sr-context-observation-v1'
            and contract['request_ids'] == ['SRQ05', 'SRQ07'], 'DIAG_CONTRACT')
    return w, s


def permit(w):
    require(w.get('live_permitted') is True and w.get('auth_start_approved') is True,
            'DIAG_AUTH_START_NOT_APPROVED')
    rel = w.get('start_authorization_file', '')
    require(re.fullmatch(r'docs/m3/PROGRESS_M3_SDK_READ_DIAGNOSTIC_START_\d{8}\.json', rel)
            is not None and rel in w['source_sha256'], 'DIAG_START_PIN')
    a = c.read(REPO / rel)
    require(a['run_id'] == w['run_id'] and a['scope_sha256'] == w['scope_sha256']
            and a['contract_sha256'] == w['contract_sha256']
            and a['auth_start_approved'] is True and a['M2_idle_confirmed'] is True
            and isinstance(a['owner_statement'], str) and bool(a['owner_statement'].strip()), 'DIAG_START_SCOPE')


def root(run):
    require(str(uuid.UUID(run)) == run, 'DIAG_RUN_ID')
    base = (Path(os.environ['LOCALAPPDATA']) / 'NouraAI/validation/m3-sdk-read-diagnostic-live').resolve()
    value = (base / run).resolve()
    require(value.is_relative_to(base) and not value.is_relative_to(REPO), 'DIAG_ROOT')
    return value


def check_claim(wrapper, preflight, claim, pid=None):
    w, s = package(wrapper)
    permit(w)  # Before marker creation, secret reads or any Auth client.
    parent.metadata(c.read(preflight), 'pre')
    directory = root(w['run_id'])
    require(Path(claim).resolve() == directory / 'claim.json', 'DIAG_CLAIM_PATH')
    r = c.read(claim)
    require(r == {'run_id': w['run_id'], 'wrapper_sha256': c.sha(wrapper),
                  'scope_sha256': c.sha(SCOPE), 'contract_sha256': c.sha(CONTRACT),
                  'preflight_sha256': c.sha(preflight), 'status': 'CLAIMED_DO_NOT_RERUN'}, 'DIAG_CLAIM')
    require(not (directory / 'result.json').exists(), 'DIAG_ALREADY_FINISHED')
    if pid is None:
        require(not (directory / 'started.json').exists(), 'DIAG_ALREADY_STARTED')
    else:
        marker = c.read(directory / 'started.json')
        require(marker == {'run_id': w['run_id'], 'pid': int(pid),
                           'status': 'ENTRY_STARTED_DO_NOT_REPEAT'} and int(pid) > 0, 'DIAG_PID')
    return w, s


def observation_schema(value, contract, *, synthetic=False):
    require(isinstance(value, dict) and set(value) == set(contract['fields']), 'DIAG_FIELDS')
    require(value['version'] == contract['version'], 'DIAG_VERSION')
    require(value['evidence_kind'] == contract['synthetic_kind' if synthetic else 'live_kind'], 'DIAG_EVIDENCE_KIND')
    require((value['request_id'], value['actor']) in {('SRQ05', 'A'), ('SRQ07', 'B')}, 'DIAG_CONTEXT_BINDING')
    for key in ('candidate', 'sdk_outcome', 'runner_policy'):
        require(value[key] in contract[key], 'DIAG_ENUM')
    for key in ('scope_before', 'scope_after', 'dispose_failed'):
        require(type(value[key]) is bool, 'DIAG_BOOLEAN')
    status = value['http_status']
    require(status is None or type(status) is int and 100 <= status <= 599, 'DIAG_HTTP_STATUS')


def verify_observations(result, scope, *, success=False, synthetic=False):
    contract = c.read(CONTRACT)
    values, trace = result['context_diagnostics'], result['request_trace']
    require(isinstance(values, list) and len(values) <= 2, 'DIAG_COUNT')
    ids = []
    for value in values:
        observation_schema(value, contract, synthetic=synthetic)
        ids.append(value['request_id'])
        matches = [q for q in trace if q['request_id'] == value['request_id']]
        if matches:
            require(len(matches) == 1 and matches[0]['actor'] == value['actor']
                    and matches[0]['http_status'] == value['http_status'], 'DIAG_TRACE_BINDING')
        else:
            require(value['http_status'] is None and value['candidate'] == 'notObserved', 'DIAG_UNSENT')
    require(ids == ['SRQ05', 'SRQ07'][:len(ids)], 'DIAG_ORDER')
    require({q['request_id'] for q in trace if q['request_id'] in contract['request_ids']} <= set(ids), 'DIAG_MISSING')
    if success:
        require(ids == contract['request_ids'], 'DIAG_COMPLETE')
        for value in values:
            # The observer candidate never overrides the unchanged SDK/runner validation.
            require(value['sdk_outcome'] == 'accepted' and value['runner_policy'] == 'candidate'
                    and value['scope_before'] and value['scope_after'] and not value['dispose_failed']
                    and value['http_status'] == 200, 'DIAG_SDK_POSTCONDITION')


def verify_sanitized_result(result, scope, *, synthetic=False):
    fields = {'status', 'evidence_kind', 'cases', 'request_trace', 'cleanup', 'stage', 'reason',
              'flutter_write_gate', 'pending_writes', 'storage_operations', 'old_expired_attempt_retired',
              'context_diagnostics', 'run_id', 'wrapper_sha256', 'started_at', 'finished_at'}
    require(type(result) is dict and set(result) == fields, 'DIAG_RESULT_FIELDS')
    require(result['evidence_kind'] == ('SYNTHETIC_SDK_READ_DIAGNOSTIC_LOOPBACK' if synthetic
            else 'LIVE_SDK_READ_DIAGNOSTIC_HTTP'), 'DIAG_RESULT_KIND')
    require(result['run_id'] == scope['run_id'] and re.fullmatch('[0-9a-f]{64}', result['wrapper_sha256']) is not None, 'DIAG_RESULT_BINDING')
    require(result['status'] in {'AWAITING_ADMIN_POSTFLIGHT', 'STOPPED_NOT_PASS_SDK_READ'}, 'DIAG_RESULT_STATUS')
    require(type(result['cases']) is dict and set(result['cases']) == set(parent.CASES)
            and all(v in {'PASS', 'NOT_RUN'} for v in result['cases'].values()), 'DIAG_CASES')
    stages = {'ENTRY', 'GATE_CHECK', 'COMPLETE'} | {f'{stage}_{role}' for role in c.OWNERS for stage in ('LOGIN', 'GET_USER', 'LEASE')} | {f'SRQ{i:02}' for i in range(5, 17)}
    require(result['stage'] in stages and result['reason'] in {'NONE', 'STOPPED_REDACTED', 'DISPOSE_FAILED'}, 'DIAG_STOP_CODE')
    require(result['flutter_write_gate'] is False and type(result['pending_writes']) is int
            and type(result['storage_operations']) is int and result['pending_writes'] == result['storage_operations'] == 0
            and result['old_expired_attempt_retired'] is False, 'DIAG_RESULT_GATES')
    require(type(result['cleanup']) is dict and set(result['cleanup']) == set(c.OWNERS)
            and all(v in {'NOT_ATTEMPTED_UNVERIFIED', 'NOT_CONFIRMED', 'LOCAL_REQUEST_ACCEPTED_NOT_REVOKE_PROOF'}
                    for v in result['cleanup'].values()), 'DIAG_CLEANUP')
    trace = result['request_trace']
    require(type(trace) is list and len(trace) <= 18, 'DIAG_TRACE_COUNT')
    positions = []
    for q in trace:
        require(type(q) is dict and set(q) == {'request_id', 'actor', 'channel', 'http_status', 'binding'}, 'DIAG_TRACE_FIELDS')
        matches = [(i, step) for i, step in enumerate(scope['schedule']) if step['id'] == q['request_id']]
        require(len(matches) == 1, 'DIAG_TRACE_ID')
        i, step = matches[0]
        require(q['actor'] == step['actor'] and q['channel'] == step['channel']
                and q['binding'] in {'NONE', 'VERIFIED'}, 'DIAG_TRACE_SCOPE')
        require(q['http_status'] is None or type(q['http_status']) is int and 100 <= q['http_status'] <= 599, 'DIAG_TRACE_HTTP')
        positions.append(i)
    require(positions == sorted(set(positions)), 'DIAG_TRACE_ORDER')
    core = [i for i in positions if i < 16]
    require(core == list(range(len(core))), 'DIAG_TRACE_GAP')
    start, end = c.stamp(result['started_at']), c.stamp(result['finished_at'])
    require(timedelta(0) <= end - start <= timedelta(minutes=11), 'DIAG_TIMEBOX')
    verify_observations(result, scope, synthetic=synthetic)
    return start, end


def verify_result(result, scope):
    start, end = verify_sanitized_result(result, scope)
    normalized = {**result, 'evidence_kind': 'LIVE_SDK_READ_HTTP'}
    parent.verify_result(normalized, scope)  # Original exact18/cases/cleanup gates, unchanged.
    verify_observations(result, scope, success=True)
    return start, end


def finalize(wrapper, result_file, pre, post, output):
    w, s = package(wrapper)
    permit(w)
    directory = root(w['run_id'])
    require(Path(result_file).resolve() == directory / 'result.json'
            and Path(output).resolve() == directory / 'finalized.json', 'DIAG_PATHS')
    r = c.read(result_file)
    start, end = verify_result(r, s)
    claim, marker, launch = [c.read(directory / p) for p in ('claim.json', 'started.json', 'launcher-status.json')]
    require(claim['run_id'] == marker['run_id'] == launch['run_id'] == w['run_id'] == r['run_id'], 'DIAG_RUN_BINDING')
    require(claim['wrapper_sha256'] == r['wrapper_sha256'] == c.sha(wrapper)
            and claim['scope_sha256'] == c.sha(SCOPE) and claim['contract_sha256'] == c.sha(CONTRACT), 'DIAG_CLAIM_BINDING')
    require(claim['preflight_sha256'] == c.sha(pre) and marker['pid'] > 0 and launch['child_exit'] == 0, 'DIAG_CLAIM_POST')
    before, after = c.read(pre), c.read(post)
    t0 = parent.metadata(before, 'pre', fresh=False)
    t1 = parent.metadata(after, 'post')
    require(-timedelta(seconds=30) <= start - t0 <= timedelta(minutes=5) and t1 >= end, 'DIAG_OBSERVATION_ORDER')
    require(parent.stable(before) == parent.stable(after), 'DIAG_STATE_DRIFT')
    c.write_new(output, {**r, 'status': 'PASS_SDK_READ_DIAGNOSTIC_8_CASES_EXACT34',
                        'preflight_sha256': c.sha(pre), 'postflight_sha256': c.sha(post),
                        'raw_result_sha256': c.sha(result_file), 'M3': 'PARTIAL',
                        'limits': ['Context observation is not historical SR cause proof',
                                   'No writer/native/Storage E2E', 'Logout accepted is not revocation proof']})


def live(args, w, s):
    permit(w)  # Closed before prompts, Auth, claims and even live-root allocation.
    require(sys.stdin.isatty(), 'DIAG_INTERACTIVE_INPUT_REQUIRED')
    require(args.m2_idle and args.preflight, 'DIAG_M2_IDLE_PREFLIGHT')
    parent.metadata(c.read(args.preflight), 'pre')
    directory = root(w['run_id'])
    require(not directory.exists(), 'DIAG_ONE_SHOT_ALREADY_CLAIMED')
    fields = {}
    try:
        fields['NOURA_SRD_PUBLIC_KEY'] = getpass.getpass('DEV publishable/anon key (hidden): ').strip()
        require(c.client_safe_key(fields['NOURA_SRD_PUBLIC_KEY']), 'DIAG_CLIENT_KEY')
        for role in c.OWNERS:
            fields[f'NOURA_SRD_{role}_EMAIL'] = getpass.getpass(f'{role} email (hidden): ').strip()
            fields[f'NOURA_SRD_{role}_PASSWORD'] = getpass.getpass(f'{role} password (hidden): ')
            require(0 < len(fields[f'NOURA_SRD_{role}_EMAIL']) <= 320
                    and 0 < len(fields[f'NOURA_SRD_{role}_PASSWORD']) <= 4096, 'DIAG_INPUT')
        package(args.wrapper)
        permit(w)
        parent.metadata(c.read(args.preflight), 'pre')
        directory.mkdir(parents=True, exist_ok=False)
        c.write_new(directory / 'claim.json', {'run_id': w['run_id'], 'wrapper_sha256': c.sha(args.wrapper),
                    'scope_sha256': c.sha(SCOPE), 'contract_sha256': c.sha(CONTRACT),
                    'preflight_sha256': c.sha(args.preflight), 'status': 'CLAIMED_DO_NOT_RERUN'})
        env = c.child_environment({**fields, ENV: 'approved', 'NOURA_SRD_M2_IDLE': 'confirmed',
                    'NOURA_SRD_OUTPUT': str(directory), 'NOURA_SRD_WRAPPER': str(Path(args.wrapper).resolve()),
                    'NOURA_SRD_PREFLIGHT': str(Path(args.preflight).resolve())})
        cmd = ['C:/flutter/bin/flutter.bat', '--suppress-analytics', '--no-version-check', 'test', '--no-pub', ENTRY]
        print('SDK DIAGNOSTIC one-shot started; raw child output discarded. Do NOT rerun.', flush=True)
        try:
            child = subprocess.run(cmd, cwd=REPO, env=env, stdin=subprocess.DEVNULL,
                                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=720)
            code = child.returncode
        except subprocess.TimeoutExpired:
            code = 124
        c.write_new(directory / 'launcher-status.json', {'run_id': w['run_id'], 'child_exit': code,
                    'status': 'ADMIN_POSTFLIGHT_REQUIRED_DO_NOT_RERUN'})
        print('SDK DIAGNOSTIC child finished; preserve claim/result. Admin postflight required.', flush=True)
        return code
    finally:
        fields.clear()


def main(argv=None):
    class QuietParser(argparse.ArgumentParser):
        def error(self, _message):
            self.exit(2, 'DIAG_ARGUMENTS_INVALID_REDACTED\n')
    p = QuietParser(description=__doc__)
    p.add_argument('--wrapper', default=str(WRAPPER))
    modes = p.add_mutually_exclusive_group()
    for name in ('check', 'preauth-check', 'child-check', 'inspect-result', 'finalize', 'live'):
        modes.add_argument('--' + name, action='store_true')
    for name in ('preflight', 'postflight', 'claim', 'child-pid', 'result', 'output'):
        p.add_argument('--' + name)
    p.add_argument('--m2-idle', action='store_true')
    args = p.parse_args(argv)
    try:
        w, s = package(args.wrapper)
        if args.live:
            return live(args, w, s)
        if args.preauth_check or args.child_check:
            check_claim(args.wrapper, args.preflight, args.claim, args.child_pid if args.child_check else None)
        elif args.finalize:
            finalize(args.wrapper, args.result, args.preflight, args.postflight, args.output)
        elif args.inspect_result:
            value = c.read(args.result)
            verify_sanitized_result(value, s)
            require(value['wrapper_sha256'] == c.sha(args.wrapper), 'DIAG_INSPECT_WRAPPER')
            # Never echo the input before exact schema validation.
            print(c.canonical({k: value[k] for k in ('status', 'stage', 'reason', 'cases', 'context_diagnostics')}))
        print('SDK_DIAGNOSTIC_OFFLINE_CHECK_PASS')
        return 0
    except c.ScopeError as error:
        print(str(error), file=sys.stderr)
        return 2
    except Exception:
        print('SDK_DIAGNOSTIC_STOP_UNEXPECTED_REDACTED', file=sys.stderr)
        return 2


if __name__ == '__main__':
    raise SystemExit(main())
