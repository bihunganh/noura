"""Offline models only. Actual Dart producer is also exercised by --offline."""
from copy import deepcopy
import contextlib
import io
import json
from pathlib import Path
import subprocess
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

import issued_time_runner as q
import issued_time_offline_checks as checks
import test_sdk_read_runner as models


def timing():
    return {'evidence_kind': 'SYNTHETIC_ISSUED_TIME_CONTEXT_V1', 'request_id': 'ITQ03',
            'actor_alias': 'A', 'candidate': 'configuredCandidate', 'sdk_outcome': 'accepted',
            'runner_policy': 'candidate', 'http_status': 200, 'scope_before': True,
            'scope_after': True, 'dispose_failed': False, 'hook_binding': 'bound',
            'quality': 'available', 'sdk_clock_call_count': 1, 'field_availability': list(q.TIMES),
            'issued_minus_observer_us': -2000000, 'issued_minus_sdk_us': -2000000,
            'sdk_minus_observer_us': 0, 'ttl_us': 242000000, 'remaining_at_sdk_us': 240000000,
            'wall_dispatch_to_observer_us': 0, 'wall_dispatch_to_sdk_us': 0,
            'monotonic_dispatch_to_observer_us': 100, 'monotonic_dispatch_to_sdk_us': 200,
            'observer_clock_bracket_us': 1, 'sdk_clock_bracket_us': 1}


def result():
    return {'evidence_kind': 'SYNTHETIC_ISSUED_TIME_RUN_V1', 'status': 'OFFLINE_REVIEW_REQUIRED',
            'stage': 'COMPLETE', 'reason': 'NONE', 'timing': timing(),
            'trace': [{'request_id': f'ITQ0{i+1}', 'http_status': status,
                       'response_complete': True, 'dispatched': True, 'binding': 'VERIFIED'}
                      for i, status in enumerate([200, 200, 200, 204])],
            'cleanup': 'LOCAL_REQUEST_ACCEPTED_NOT_REVOKE_PROOF', 'unresolved_call': False,
            'flutter_write_gate': False, 'fixture_writes': 0, 'Storage_operations': 0, 'M3': 'PARTIAL'}


class IssuedSchemaTests(unittest.TestCase):
    def test_package_locked_parent_sources_and_evidence_verified(self):
        w, _ = q.package()
        self.assertFalse(w['live_permitted'])
        self.assertFalse(w['Auth_allowed'])
        self.assertIsNone(w['run_id'])

    def test_live_modes_denied_before_any_package_root_child_or_input(self):
        for mode in ['--live', '--serve', '--auth', '--start']:
            with patch.object(q, 'package', side_effect=AssertionError('PACKAGE')), patch.object(q, 'offline_child', side_effect=AssertionError('CHILD')):
                out = io.StringIO()
                with contextlib.redirect_stderr(out), contextlib.redirect_stdout(out):
                    self.assertEqual(q.main([mode, 'private-sentinel']), 2)
                self.assertEqual(out.getvalue(), 'ISSUED_LIVE_NOT_APPROVED\n')

    def test_unknown_arguments_never_echo_secrets(self):
        out = io.StringIO()
        with contextlib.redirect_stderr(out): self.assertEqual(q.main(['--password=private-sentinel']), 2)
        self.assertNotIn('private-sentinel', out.getvalue())

    def test_capsule_source_and_approval_drift_rejected(self):
        w = q.read(q.CAPSULE)
        for key, value in [('Auth_allowed', True), ('live_permitted', True), ('run_id', 'old-consumed'), ('B1_build_approved', 1)]:
            bad = deepcopy(w); bad[key] = value
            with tempfile.TemporaryDirectory() as temp:
                p = Path(temp)/'capsule.json'; q.write_new(p, bad)
                with self.assertRaises(q.IssuedError): q.package(p)
        bad = deepcopy(w); bad['source_sha256']['tools/progress_runtime/issued_time_runner.py'] = '0'*64
        with tempfile.TemporaryDirectory() as temp:
            p = Path(temp)/'capsule.json'; q.write_new(p, bad)
            with self.assertRaisesRegex(q.IssuedError, 'ISSUED_BUILD_SOURCE_PIN'): q.package(p)

    def test_exact_result_and_integer_equations(self):
        self.assertEqual(q.result_schema(result()), result())

    def test_unknown_fields_and_raw_payloads_rejected_at_every_layer(self):
        for mutate in [lambda r: r.update(error='private-sentinel'), lambda r: r['timing'].update(issued_at='private-sentinel'),
                       lambda r: r['trace'][0].update(token='private-sentinel')]:
            r = result(); mutate(r)
            with self.assertRaises(q.IssuedError): q.result_schema(r)

    def test_integer_boolean_string_fraction_limits(self):
        for key, value in [('issued_minus_sdk_us', True), ('ttl_us', 1.5), ('sdk_clock_call_count', True),
                           ('http_status', True), ('http_status', 600), ('sdk_clock_call_count', 17),
                           ('monotonic_dispatch_to_sdk_us', -1), ('sdk_clock_bracket_us', 120000001),
                           ('issued_minus_sdk_us', 86400000001), ('candidate', 'private-sentinel')]:
            r = result(); r['timing'][key] = value
            with self.assertRaises(q.IssuedError): q.result_schema(r)

    def test_equation_and_availability_forgery_rejected(self):
        for mutate in [lambda t: t.update(issued_minus_observer_us=5), lambda t: t.update(remaining_at_sdk_us=1),
                       lambda t: t.update(wall_dispatch_to_sdk_us=1), lambda t: t['field_availability'].pop(),
                       lambda t: t.update(monotonic_dispatch_to_sdk_us=1)]:
            r = result(); mutate(r['timing'])
            with self.assertRaises(q.IssuedError): q.result_schema(r)

    def test_missing_hook_requires_nulls_not_zero(self):
        r = result(); t = r['timing']; t.update(quality='unavailable', hook_binding='absent', sdk_clock_call_count=0, field_availability=[])
        t.update({k: None for k in q.TIMES}); q.result_schema(r)
        t['issued_minus_sdk_us'] = 0
        with self.assertRaises(q.IssuedError): q.result_schema(r)

    def test_future_accepted_inconsistent_is_never_available(self):
        r = result(); t = r['timing']; t.update(issued_minus_observer_us=1, issued_minus_sdk_us=1, ttl_us=100, remaining_at_sdk_us=101)
        with self.assertRaisesRegex(q.IssuedError, 'ISSUED_INCONSISTENCY'): q.result_schema(r)
        t.update(quality='inconsistent', field_availability=[]); t.update({k: None for k in q.TIMES})
        q.result_schema(r)

    def test_trace_routes_count_order_bindings_and_cleanup_proof(self):
        for mutate in [lambda r: r['trace'].append(deepcopy(r['trace'][-1])), lambda r: r['trace'].reverse(),
                       lambda r: r['trace'][2].update(request_id='BQ01'), lambda r: r['trace'][1].update(binding='NONE'),
                       lambda r: r['trace'][-1].update(http_status=200), lambda r: r['trace'][2].update(dispatched=False),
                       lambda r: r['trace'][2].update(http_status=201)]:
            r = result(); mutate(r)
            with self.assertRaises(q.IssuedError): q.result_schema(r)

    def test_unresolved_cannot_masquerade_as_complete_cleanup(self):
        r = result(); r['unresolved_call'] = True
        with self.assertRaises(q.IssuedError): q.result_schema(r)

    def test_synthetic_never_labeled_live(self):
        for mutate in [lambda r: r.update(evidence_kind='LIVE_ISSUED_TIME_RUN_V1'), lambda r: r['timing'].update(evidence_kind='LIVE_ISSUED_TIME_CONTEXT_V1')]:
            r = result(); mutate(r)
            with self.assertRaises(q.IssuedError): q.result_schema(r)

    def test_duplicate_json_keys_cannot_hide_unknown_or_gate_fields(self):
        with tempfile.TemporaryDirectory() as tmp:
            p = Path(tmp)/'bad.json'; p.write_text('{"gate":false,"gate":true}', encoding='utf-8')
            with self.assertRaisesRegex(q.IssuedError, 'ISSUED_DUPLICATE_KEY'): q.read(p)

    def test_offline_child_drops_environment_secrets_and_raw_output(self):
        def child(*args, **kw):
            self.assertNotIn('SUPABASE_SECRET', kw['env'])
            self.assertNotIn('NOURA_PASSWORD', kw['env'])
            self.assertEqual(kw['stdin'], subprocess.DEVNULL)
            self.assertEqual(kw['stdout'], subprocess.DEVNULL)
            self.assertEqual(kw['stderr'], subprocess.DEVNULL)
            self.assertNotIn('shell', kw)
            self.assertEqual(kw['timeout'], 150)
            q.write_new(kw['env']['NOURA_ISSUED_OFFLINE_OUTPUT'], result())
            return SimpleNamespace(returncode=0)
        prepare = q.child_environment
        def environment(output):
            return prepare(output, {'SUPABASE_SECRET':'private-sentinel','NOURA_PASSWORD':'private-sentinel'})
        with patch.object(q, 'child_environment', side_effect=environment), patch.object(q, 'package'), patch.object(q.subprocess, 'run', side_effect=child):
            self.assertEqual(q.offline_child(), 0)

    def test_environment_filter_is_pure_preserves_parent_and_drops_optins(self):
        parent = {'PATH':'existing-path','NOURA_PASSWORD':'private-sentinel','NOURA_PROGRESS_LIVE':'1','SUPABASE_URL':'private-sentinel'}
        before = dict(parent)
        env = q.child_environment('synthetic-only-output', parent)
        self.assertEqual(parent, before)
        self.assertEqual(env, {'PATH':'existing-path','NOURA_ISSUED_OFFLINE_OUTPUT':'synthetic-only-output'})

    def test_test_adapter_preserves_git_configuration_and_explicit_environments(self):
        calls = []
        def capture(call, **kw): calls.append((call, kw)); return b''
        checks.explicit_git_environment(capture, ['git','status'])
        self.assertEqual(calls[-1][1]['env'], dict(q.os.environ))
        explicit = {'GIT_CONFIG_COUNT':'1','GIT_CONFIG_KEY_0':'core.hooksPath','GIT_CONFIG_VALUE_0':''}
        checks.explicit_git_environment(capture, ['git','status'], env=explicit)
        self.assertIs(calls[-1][1]['env'], explicit)
        self.assertEqual(calls[-1][1]['env']['GIT_CONFIG_VALUE_0'], '')
        checks.explicit_git_environment(capture, ['unrelated','command'])
        self.assertNotIn('env', calls[-1][1])

    def test_windows_flutter_bootstrap_variables_retained_without_auth_or_proxy(self):
        system = {'ProgramFiles(x86)':'system-x86','ProgramW6432':'system-x64',
                  'SystemDrive':'C:','HOMEDRIVE':'C:','HOMEPATH':'synthetic-home',
                  'PROCESSOR_ARCHITECTURE':'AMD64','PROGRAMDATA':'system-data'}
        source = {**system, 'NOURA_SDK_READ_LIVE':'approved', 'HTTP_PROXY':'private-sentinel',
                  'SUPABASE_SERVICE_ROLE_KEY':'private-sentinel','NOURA_PASSWORD':'private-sentinel'}
        self.assertEqual(q.child_environment('synthetic-output', source),
                         {**system, 'NOURA_ISSUED_OFFLINE_OUTPUT':'synthetic-output'})

    def test_offline_child_timeout_is_fixed_code_no_payload_or_retry(self):
        with patch.object(q, 'package'), patch.object(q.subprocess, 'run', side_effect=subprocess.TimeoutExpired('private-sentinel', 150)) as run:
            with self.assertRaisesRegex(q.IssuedError, '^ISSUED_OFFLINE_CHILD_TIMEOUT$'): q.offline_child()
            self.assertEqual(run.call_count, 1)


class IssuedControllerTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='noura-issued-offline-')
        self.addCleanup(self.temp.cleanup)
        self.now = 0
        self.q = q.SyntheticController(self.temp.name, clock=lambda: self.now)

    def payload(self, step):
        if step.startswith('PROJECT'):
            return {'projects': [dict(q.PROJECT), {'id':'unrelated','secret':'private-sentinel'}]}
        if step.startswith('EXACT34'):
            return [{'sdk_read_metadata': models.synthetic_metadata('pre' if step.endswith('PRE') else 'post')['database']}]
        return result()

    def advance(self):
        a = self.q.next(); self.q.dispatch(a['step']); self.q.reply(a['step'], self.payload(a['step'])); return a

    def test_five_steps_exact34_and_normal_postflight(self):
        self.assertEqual([self.advance()['step'] for _ in q.STEPS], list(q.STEPS))
        self.assertTrue(self.q.result()['postflight'])
        self.assertEqual(len(list(Path(self.temp.name).glob('[0-9]*.json'))), 15)
        with self.assertRaises(q.IssuedError): self.q.next()
        self.assertNotIn('private-sentinel', ''.join(p.read_text(encoding='utf-8') for p in Path(self.temp.name).glob('*.json')))

    def test_exclusive_synthetic_claim_and_no_live_path(self):
        with self.assertRaises(FileExistsError): q.SyntheticController(self.temp.name)
        with self.assertRaisesRegex(q.IssuedError, 'ISSUED_TEMP_ONLY'): q.SyntheticController(q.REPO)

    def test_no_reply_or_dispatch_before_reservation_no_overlapping_slots(self):
        with self.assertRaises(q.IssuedError): self.q.dispatch(q.STEPS[0])
        with self.assertRaises(q.IssuedError): self.q.reply(q.STEPS[0], {})
        a = self.q.next()
        with self.assertRaises(q.IssuedError): self.q.next()
        with self.assertRaises(q.IssuedError): self.q.reply(a['step'], {})
        self.q.dispatch(a['step'])
        with self.assertRaises(q.IssuedError): self.q.dispatch(a['step'])

    def test_unknown_outcome_blocks_all_further_actions(self):
        a = self.q.next(); self.q.dispatch(a['step']); self.q.ambiguous()
        with self.assertRaises(q.IssuedError): self.q.next()
        with self.assertRaises(q.IssuedError): self.q.reply(a['step'], self.payload(a['step']))
        self.assertTrue(self.q.result()['unresolved_call'])
        self.assertFalse(self.q.result()['postflight'])

    def test_expired_local_reservation_never_dispatches(self):
        a = self.q.next(); self.now = 16
        with self.assertRaisesRegex(q.IssuedError, 'ISSUED_RESERVATION_TIMEOUT'): self.q.dispatch(a['step'])
        self.assertFalse(self.q.pending['dispatched'])

    def test_late_dispatched_reply_is_unknown_not_retry(self):
        a = self.q.next(); self.q.dispatch(a['step']); self.now = 16
        with self.assertRaisesRegex(q.IssuedError, 'ISSUED_REPLY_TIMEOUT'): self.q.reply(a['step'], self.payload(a['step']))
        self.assertTrue(self.q.unresolved)
        with self.assertRaises(q.IssuedError): self.q.next()

    def test_total_watchdog_denies_new_reservation(self):
        self.now = 181
        with self.assertRaisesRegex(q.IssuedError, 'ISSUED_TOTAL_TIMEOUT'): self.q.next()

    def test_bad_metadata_storage_or_staleness_never_reaches_app(self):
        for mutate in [lambda d: d['base'].update(storage_bucket_count=1), lambda d: d['base'].update(observed_at='2000-01-01T00:00:00Z')]:
            with tempfile.TemporaryDirectory(prefix='noura-issued-offline-') as temp:
                ctrl = q.SyntheticController(temp); a = ctrl.next(); ctrl.dispatch(a['step']); ctrl.reply(a['step'], self.payload(a['step']))
                a = ctrl.next(); ctrl.dispatch(a['step']); v = self.payload(a['step']); mutate(v[0]['sdk_read_metadata'])
                with self.assertRaises(q.IssuedError): ctrl.reply(a['step'], v)
                with self.assertRaises(q.IssuedError): ctrl.next()

    def test_known_sdk_rejection_allows_reserved_postflight(self):
        self.advance(); self.advance()
        a = self.q.next(); self.q.dispatch(a['step']); r = result()
        r.update(stage='CONTEXT', reason='STOPPED_REDACTED'); r['timing'].update(sdk_outcome='rejected', runner_policy='notReached')
        self.q.reply(a['step'], r); self.advance(); self.advance()
        self.assertTrue(self.q.postflight)

    def test_unknown_app_call_blocks_metadata_postflight(self):
        self.advance(); self.advance(); a = self.q.next(); self.q.dispatch(a['step']); r = result()
        r.update(stage='CONTEXT', reason='STOPPED_REDACTED', unresolved_call=True, cleanup='NOT_ATTEMPTED_UNVERIFIED')
        r['trace'].pop(); r['trace'][-1].update(response_complete=False, http_status=None)
        r['timing'].update(http_status=None, sdk_outcome='rejected', runner_policy='notReached', quality='unavailable', hook_binding='absent', sdk_clock_call_count=0, field_availability=[])
        r['timing'].update({k: None for k in q.TIMES})
        self.q.reply(a['step'], r)
        with self.assertRaises(q.IssuedError): self.q.next()
        self.assertFalse(self.q.postflight)

    def test_malformed_or_error_connector_reply_is_not_success(self):
        a = self.q.next(); self.q.dispatch(a['step'])
        with self.assertRaises(q.IssuedError): self.q.reply(a['step'], {'isError':True,'message':'private-sentinel'})
        self.assertFalse(self.q.postflight)
        with self.assertRaises(q.IssuedError): self.q.next()


if __name__ == '__main__': unittest.main()
