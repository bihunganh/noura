"""Offline synthetic contract models only; no Auth/DEV/real claim allocation."""
from copy import deepcopy
from datetime import timedelta
from pathlib import Path
import contextlib
import io
import json
import re
import tempfile
import unittest
from unittest.mock import patch

import r0_runner as c
import sdk_read_diagnostic_runner as d
import test_sdk_read_runner as old_test


class DiagnosticRunnerTests(unittest.TestCase):
    def model(self):
        scope = c.read(d.SCOPE)
        _, result = old_test.ReaderTests().result()
        result.update(run_id=scope['run_id'], wrapper_sha256='a' * 64,
                      evidence_kind='LIVE_SDK_READ_DIAGNOSTIC_HTTP',
                      context_diagnostics=[self.observation(q, role) for q, role in [('SRQ05', 'A'), ('SRQ07', 'B')]])
        return scope, result

    def observation(self, request='SRQ05', role='A'):
        return {'version': 'noura-sr-context-observation-v1', 'evidence_kind': 'LIVE_SDK_READ_CONTEXT_OBSERVATION_V1',
                'request_id': request, 'actor': role, 'candidate': 'configuredCandidate', 'sdk_outcome': 'accepted',
                'runner_policy': 'candidate', 'scope_before': True, 'scope_after': True,
                'dispose_failed': False, 'http_status': 200}

    def test_capsule_locked_and_inherited_source246_still_valid(self):
        w, s = d.package()
        self.assertFalse(w['live_permitted'])
        self.assertFalse(w['auth_start_approved'])
        self.assertNotEqual(s['run_id'], c.read(d.parent.SCOPE)['run_id'])

    def test_closed_cli_before_prompt_subprocess_claim_or_root(self):
        with (patch.object(d.getpass, 'getpass', side_effect=AssertionError('PROMPT')),
              patch.object(d, 'root', side_effect=AssertionError('ROOT'))):
            capture = io.StringIO()
            with contextlib.redirect_stderr(capture), contextlib.redirect_stdout(capture):
                self.assertEqual(d.main(['--live']), 2)
            self.assertIn('DIAG_AUTH_START_NOT_APPROVED', capture.getvalue())

    def test_closed_child_precheck_before_metadata_or_claim_read(self):
        with self.assertRaisesRegex(c.ScopeError, 'DIAG_AUTH_START_NOT_APPROVED'):
            d.check_claim(d.WRAPPER, 'must-not-read-preflight', 'must-not-read-claim')

    def test_previous_SR_start_file_cannot_authorize_new_runner(self):
        w = {'live_permitted': True, 'auth_start_approved': True,
             'start_authorization_file': 'docs/m3/PROGRESS_M3_SDK_READ_START_20261207.json', 'source_sha256': {}}
        with self.assertRaisesRegex(c.ScopeError, 'DIAG_START_PIN'):
            d.permit(w)

    def test_capsule_source_hash_drift_rejected(self):
        w = c.read(d.WRAPPER)
        w['source_sha256']['test/runtime/support/progress_sdk_read_diagnostic_runner.dart'] = 'f' * 64
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / 'bad.json'
            c.write_new(path, w)
            with self.assertRaisesRegex(c.ScopeError, 'DIAG_SOURCE_PIN'):
                d.package(path)

    def test_exact_result_and_two_context_observations_pass_pure_model(self):
        s, r = self.model()
        d.verify_sanitized_result(r, s)
        d.verify_result(r, s)

    def test_observer_candidate_never_substitutes_for_SDK_acceptance(self):
        s, r = self.model()
        r['context_diagnostics'][0]['candidate'] = 'observerLimit'
        d.verify_result(r, s)
        for key, value in [('sdk_outcome', 'rejected'), ('runner_policy', 'expiredAtRunnerClock'),
                           ('scope_after', False), ('dispose_failed', True)]:
            bad = deepcopy(r)
            bad['context_diagnostics'][0][key] = value
            with self.assertRaises(c.ScopeError):
                d.verify_result(bad, s)

    def test_synthetic_evidence_never_passes_live_finalizer_validator(self):
        s, r = self.model()
        r['evidence_kind'] = 'SYNTHETIC_SDK_READ_DIAGNOSTIC_LOOPBACK'
        for v in r['context_diagnostics']:
            v['evidence_kind'] = 'SYNTHETIC_SDK_READ_CONTEXT_OBSERVATION_V1'
        d.verify_sanitized_result(r, s, synthetic=True)
        with self.assertRaises(c.ScopeError):
            d.verify_result(r, s)

    def test_unknown_fields_raw_errors_and_enum_escape_rejected(self):
        s, r = self.model()
        for mutate in [lambda v: v.update(raw_error='private-sentinel'),
                       lambda v: v['context_diagnostics'][0].update(body='private-sentinel'),
                       lambda v: v['context_diagnostics'][0].update(candidate='private-sentinel'),
                       lambda v: v['request_trace'][0].update(raw_body='private-sentinel')]:
            bad = deepcopy(r)
            mutate(bad)
            with self.assertRaises(c.ScopeError):
                d.verify_sanitized_result(bad, s)

    def test_boolean_status_and_unknown_status_types_rejected(self):
        s, r = self.model()
        for key, val in [('http_status', True), ('http_status', 600), ('scope_before', 1), ('dispose_failed', None)]:
            bad = deepcopy(r)
            bad['context_diagnostics'][0][key] = val
            with self.assertRaises(c.ScopeError):
                d.verify_sanitized_result(bad, s)

    def test_context_actor_order_count_and_trace_status_binding(self):
        s, r = self.model()
        for mutate in [lambda v: v['context_diagnostics'].reverse(),
                       lambda v: v['context_diagnostics'].append(self.observation()),
                       lambda v: v['context_diagnostics'][0].update(actor='B'),
                       lambda v: v['context_diagnostics'][0].update(http_status=400),
                       lambda v: v['context_diagnostics'].pop()]:
            bad = deepcopy(r)
            mutate(bad)
            with self.assertRaises(c.ScopeError):
                d.verify_sanitized_result(bad, s)

    def test_original_exact18_and_cleanup_strictness_not_weakened(self):
        s, r = self.model()
        for mutate in [lambda v: v['request_trace'].pop(),
                       lambda v: v['request_trace'][4].update(binding='NONE'),
                       lambda v: v['cleanup'].update(A='NOT_CONFIRMED'),
                       lambda v: v.update(old_expired_attempt_retired=True),
                       lambda v: v.update(pending_writes=True),
                       lambda v: v['request_trace'].append(deepcopy(v['request_trace'][-1]))]:
            bad = deepcopy(r)
            mutate(bad)
            with self.assertRaises(c.ScopeError):
                d.verify_result(bad, s)

    def stopped(self):
        s, r = self.model()
        r.update(status='STOPPED_NOT_PASS_SDK_READ', stage='SRQ05', reason='STOPPED_REDACTED',
                 cases={k: 'PASS' if k == 'SR01' else 'NOT_RUN' for k in d.parent.CASES},
                 request_trace=r['request_trace'][:5] + r['request_trace'][16:],
                 context_diagnostics=r['context_diagnostics'][:1])
        r['request_trace'][4]['binding'] = 'NONE'
        r['context_diagnostics'][0].update(sdk_outcome='rejected', runner_policy='notReached', candidate='nonceMismatch')
        return s, r

    def test_stopped7_is_inspectable_but_never_finalizable_success(self):
        s, r = self.stopped()
        d.verify_sanitized_result(r, s)
        with self.assertRaises(c.ScopeError):
            d.verify_result(r, s)

    def test_inspector_never_echoes_unvalidated_payload(self):
        _, r = self.stopped()
        r['context_diagnostics'][0]['raw_exception'] = 'private-sentinel'
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / 'input.json'
            c.write_new(path, r)
            capture = io.StringIO()
            with contextlib.redirect_stdout(capture), contextlib.redirect_stderr(capture):
                self.assertEqual(d.main(['--inspect-result', '--result', str(path)]), 2)
            self.assertNotIn('private-sentinel', capture.getvalue())
            self.assertNotIn('raw_exception', capture.getvalue())

    def test_json_contract_matches_frozen_Dart_enums(self):
        contract = c.read(d.CONTRACT)
        source = (c.REPO / 'test/runtime/support/progress_context_diagnostics.dart').read_text(encoding='utf-8')
        for name, key in [('ContextCandidate', 'candidate'), ('ContextSdkOutcome', 'sdk_outcome'), ('ContextRunnerPolicy', 'runner_policy')]:
            body = re.search(r'enum ' + name + r'\s*\{(.*?)\}', source, re.S).group(1)
            self.assertEqual(re.findall(r'\b\w+\b', body), contract[key])

    def test_inspector_binds_current_wrapper_before_echoing_valid_shapes(self):
        _, r = self.stopped()
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / 'result.json'
            c.write_new(path, r)
            capture = io.StringIO()
            with contextlib.redirect_stdout(capture), contextlib.redirect_stderr(capture):
                self.assertEqual(d.main(['--inspect-result', '--result', str(path)]), 2)
            self.assertIn('DIAG_INSPECT_WRAPPER', capture.getvalue())
            self.assertNotIn('context_diagnostics', capture.getvalue())
            r['wrapper_sha256'] = c.sha(d.WRAPPER)
            path.write_text(json.dumps(r), encoding='utf-8')
            capture = io.StringIO()
            with contextlib.redirect_stdout(capture), contextlib.redirect_stderr(capture):
                self.assertEqual(d.main(['--inspect-result', '--result', str(path)]), 0)
            self.assertIn('context_diagnostics', capture.getvalue())

    def test_finalizer_under_patched_TEMP_only_is_one_shot_and_metadata_bound(self):
        s, r = self.model()
        with tempfile.TemporaryDirectory() as temp:
            directory = Path(temp).resolve()
            wrapper = directory / 'wrapper.json'
            c.write_new(wrapper, {})
            r['wrapper_sha256'] = c.sha(wrapper)
            pre = old_test.synthetic_metadata('pre')
            pre['database']['observed_at'] = pre['database']['base']['observed_at'] = r['started_at']
            for name, obj in [('pre.json', pre), ('post.json', old_test.synthetic_metadata('post')), ('result.json', r),
                              ('claim.json', {'run_id': s['run_id'], 'wrapper_sha256': c.sha(wrapper), 'scope_sha256': c.sha(d.SCOPE),
                                              'contract_sha256': c.sha(d.CONTRACT), 'preflight_sha256': None}),
                              ('started.json', {'run_id': s['run_id'], 'pid': 123}),
                              ('launcher-status.json', {'run_id': s['run_id'], 'child_exit': 0})]:
                if name == 'claim.json':
                    obj['preflight_sha256'] = c.sha(directory / 'pre.json')
                c.write_new(directory / name, obj)
            with patch.object(d, 'package', return_value=({'run_id': s['run_id']}, s)), patch.object(d, 'permit'), patch.object(d, 'root', return_value=directory):
                d.finalize(wrapper, directory / 'result.json', directory / 'pre.json', directory / 'post.json', directory / 'finalized.json')
                self.assertEqual(c.read(directory / 'finalized.json')['status'], 'PASS_SDK_READ_DIAGNOSTIC_8_CASES_EXACT34')
                with self.assertRaises(Exception):
                    d.finalize(wrapper, directory / 'result.json', directory / 'pre.json', directory / 'post.json', directory / 'finalized.json')

    def test_new_scope_cannot_change_accounts_budget_or_commands(self):
        original = c.read(d.SCOPE)
        for mutate in [lambda v: v['schedule'].pop(), lambda v: v['owners'].update(A=c.OWNERS['B']),
                       lambda v: v['commands']['A_EXPIRED'].update(key='00000000-0000-4000-8000-000000000001')]:
            v = deepcopy(original)
            mutate(v)
            with tempfile.TemporaryDirectory() as temp:
                path = Path(temp) / 'scope.json'
                c.write_new(path, v)
                with patch.object(d, 'SCOPE', path), self.assertRaisesRegex(c.ScopeError, 'DIAG_SCOPE'):
                    d.package()

    def test_no_runtime_root_allocated_for_preparation(self):
        w = c.read(d.WRAPPER)
        self.assertFalse(d.root(w['run_id']).exists())


if __name__ == '__main__':
    unittest.main()
