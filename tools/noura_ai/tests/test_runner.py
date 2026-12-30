"""Regression tests for authorization, evidence and the bounded two-session loop.

Temporary real Git repositories; no Codex calls, remote systems or user data.
"""
import contextlib
import ctypes
import copy
import importlib.util
import io
import json
import os
from pathlib import Path
import subprocess
import stat
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch

SPEC = importlib.util.spec_from_file_location('noura_runner', Path(__file__).parents[1] / 'runner.py')
r = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(r)


def sample():
    return {
        'schema_version': 2, 'task_id': 'NOURA-TEST', 'status': 'READY',
        'mode_now': 'IMPLEMENT', 'risk_level': 'LOW', 'owner_approved': True,
        'approval_note': 'Explicit test-only authorization, no live service actions',
        'validation_profile': 'trusted_local',
        'round_timeout_seconds': 1800,
        'expected_branch': 'feat/test', 'expected_head': 'a' * 40,
        'objective': 'Update one test-only feature file',
        'allowed_paths': ['lib/feature.txt'],
        'context_paths': ['lib/feature.txt'],
        'criteria': [{'id': 'behavior', 'description': 'Expected test-only behavior'}],
        'checks': [{'id': 'diff', 'argv': ['git', 'diff', '--check'], 'timeout_seconds': 30}],
        'max_fix_rounds': 1,
    }


def report(task, role, status='PASS', result='PASS'):
    return {'task_id': task['task_id'], 'role': role, 'status': status,
            'summary': 'Evidence from test fixture', 'findings': [], 'edits': [],
            'criteria': [{'id': c['id'], 'result': result, 'evidence': 'Observed fixture behavior'}
                         for c in task['criteria']]}


class SchemaTests(unittest.TestCase):
    def test_cleanup_success_cannot_pass_after_late_final_accounting(self):
        job = object.__new__(r.supervisor.Job)
        job.api = Mock()
        job.handle = 123
        state = {'calls': 0, 'late': False}
        def accounting():
            state['calls'] += 1
            if state['calls'] == 2:
                state['late'] = True
            return {'active': 0, 'total': 0}
        with patch.object(job, 'seal_for_cleanup'), patch.object(job, 'stop_watcher'), \
                patch.object(job, 'capture_births'), patch.object(job, '_retain_members'), \
                patch.object(job, 'active_processes', return_value=0), \
                patch.object(job, 'accounting', side_effect=accounting), \
                patch.object(r.supervisor.time, 'monotonic', side_effect=lambda: 2 if state['late'] else 0):
            with self.assertRaisesRegex(r.supervisor.CleanupFailure, 'deadline'):
                job.terminate_and_wait(1)
        self.assertEqual(state['calls'], 2)
        empty_job = Mock()
        empty_job.active_processes.return_value = 0
        ticks = iter([0, 0.1])
        with self.assertRaises(r.supervisor.CleanupFailure):
            r.supervisor.Job.wait_empty(empty_job, 0.01, clock=lambda: next(ticks), sleep=lambda _: None)

    def test_watcher_failure_blocks_cleanup_and_closes_retained_handles_once(self):
        job = object.__new__(r.supervisor.Job)
        job.api = Mock()
        job.handle, job.port = 11, 22
        job._birth_retained = {77: 456}
        job._birth_observed = [77]
        job.api.CloseHandle.return_value = True
        with patch.object(job, 'seal_for_cleanup'), \
                patch.object(job, 'active_processes', return_value=0), \
                patch.object(job, 'stop_watcher') as stopped, \
                patch.object(job, 'watcher_error', return_value=RuntimeError('injected watcher failure')), \
                patch.object(job, 'capture_births') as captured:
            with self.assertRaisesRegex(r.supervisor.CleanupFailure, 'watcher failed'):
                job.terminate_and_wait(0.1)
            stopped.assert_called_once()
            captured.assert_not_called()
        self.assertEqual(job._birth_retained, {})
        job.close()
        self.assertEqual([call.args[0] for call in job.api.CloseHandle.call_args_list], [456, 11, 22])

    def test_frozen_records_reject_boolean_number_and_format_substitution(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            task = sample()
            raw = json.dumps(task).encode('utf-8')
            (root / 'task.raw.json').write_bytes(raw)
            summary = {'status': 'IN_PROGRESS', 'exit_code': 0, 'owner_approved': True}
            for name, field, value in (
                    ('task.snapshot.json', 'owner_approved', 1),
                    ('task.snapshot.json', 'round_timeout_seconds', 1800.0),
                    ('checkpoint.json', 'owner_approved', 1),
                    ('checkpoint.json', 'exit_code', False),
                    ('checkpoint.json', 'exit_code', 0.0)):
                with self.subTest(name=name, field=field, value=value):
                    r.write_json(root / 'task.snapshot.json', task)
                    r.write_json(root / 'checkpoint.json', summary)
                    r.verify_run_records(root, task, r.digest(raw), summary)
                    changed_record = r.read_json(root / name)
                    changed_record[field] = value
                    r.write_json(root / name, changed_record)
                    with self.assertRaisesRegex(r.Blocked, 'Frozen run records changed'):
                        r.verify_run_records(root, task, r.digest(raw), summary)
            r.write_json(root / 'task.snapshot.json', task)
            r.write_json(root / 'checkpoint.json', summary)
            checkpoint = root / 'checkpoint.json'
            checkpoint.write_bytes(checkpoint.read_bytes().replace(b'\n', b'\r\n'))
            with self.assertRaisesRegex(r.Blocked, 'Frozen run records changed'):
                r.verify_run_records(root, task, r.digest(raw), summary)

    def test_supervisor_startup_consumes_budget_before_resume_and_wait(self):
        cases = (
                ([100, 101, 103, 104, 104.5], [1, 5.0], 1, 1),
                ([100, 106], [], 0, 0),
                ([100, 101, 106], [5.0], 0, 1),
                ([100, 101, 103, 106], [5.0], 1, 1),
                ([100, 101, 103, 104, 106], [1, 5.0], 1, 1))
        for ticks, expected_waits, resumes, launches, absolute in (
                (*case, absolute) for case in cases for absolute in (None, 105)):
            with self.subTest(ticks=ticks, absolute=absolute):
                job = Mock(assigned_pid=123)
                process = Mock(pid=123)
                process.wait.return_value = 0
                with patch.object(r.supervisor, 'Job', return_value=job), \
                        patch.object(r.supervisor.subprocess, 'Popen', return_value=process) as launch, \
                        patch.object(r.supervisor.time, 'monotonic', side_effect=ticks):
                    if ticks[-1] >= 105:
                        with self.assertRaises(r.supervisor.SupervisionError) as caught:
                            r.supervisor.run_owned(['fixture'], '.', None, None, None,
                                5 if absolute is None else 900, absolute_deadline=absolute)
                        self.assertIsInstance(caught.exception.__cause__, subprocess.TimeoutExpired)
                    else:
                        self.assertEqual(r.supervisor.run_owned(['fixture'], '.', None, None, None,
                            5 if absolute is None else 900, absolute_deadline=absolute), 0)
                self.assertEqual([c.kwargs['timeout'] for c in process.wait.call_args_list], expected_waits)
                self.assertEqual(launch.call_count, launches)
                self.assertEqual(job.resume.call_count, resumes)
                job.terminate_and_wait.assert_called_once_with(r.supervisor.CLEANUP_SECONDS)
                job.close.assert_called_once()
        for absolute in (105, True, float('nan'), 'later'):
            with self.subTest(invalid_or_expired_absolute=absolute):
                with patch.object(r.supervisor, 'Job') as constructor, \
                        patch.object(r.supervisor.time, 'monotonic', return_value=106):
                    with self.assertRaises(r.supervisor.SupervisionError):
                        r.supervisor.run_owned(['fixture'], '.', None, None, None, 900,
                            absolute_deadline=absolute)
                    constructor.assert_not_called()

    def test_zero_job_accounting_still_requires_retained_process_signal(self):
        # Windows can account zero active processes before their handles signal.
        # Do not accept that accounting transition as completed cleanup.
        for wait_result in (r.supervisor.WAIT_TIMEOUT, r.supervisor.WAIT_OBJECT_0):
            with self.subTest(wait_result=wait_result):
                job = object.__new__(r.supervisor.Job)
                job.api = Mock()
                job.handle = 123
                job.api.WaitForSingleObject.return_value = wait_result
                job.api.CloseHandle.return_value = True
                def retain(retained, deadline):
                    retained[77] = 456
                with patch.object(job, '_retain_members', side_effect=retain), \
                        patch.object(job, 'active_processes', return_value=0), \
                        patch.object(job, 'seal_for_cleanup'), \
                        patch.object(job, 'capture_births'), \
                        patch.object(job, 'accounting', return_value={'total': 0, 'active': 0}) as accounting:
                    if wait_result == r.supervisor.WAIT_TIMEOUT:
                        with self.assertRaisesRegex(r.supervisor.CleanupFailure, 'signal termination'):
                            job.terminate_and_wait(0.1)
                        accounting.assert_not_called()
                    else:
                        job.terminate_and_wait(0.1)
                        self.assertGreaterEqual(accounting.call_count, 2)
                    job.api.WaitForSingleObject.assert_called_once()
                    self.assertEqual(job.api.WaitForSingleObject.call_args.args[0], 456)
                    job.api.TerminateJobObject.assert_not_called()
                    job.api.CloseHandle.assert_called_once_with(456)

    def test_template_approval_cannot_launch(self):
        task = r.validate_task(sample())
        actual = {'branch': 'feat/test', 'head': 'a' * 40, 'status': ''}
        task['owner_approved'] = False
        with self.assertRaises(r.Blocked):
            r.gate(task, actual, 'Implement')

    def test_invalid_and_missing_authorization_fields_fail_closed(self):
        mutations = [
            ('owner_approved', 'YES'), ('risk_level', 'UNKNOWN'), ('mode_now', 'AUDIT'),
            ('status', 'AUTOMATIC'), ('schema_version', True), ('expected_head', 'a1'),
            ('max_fix_rounds', True), ('max_fix_rounds', 3), ('criteria', []), ('checks', []),
            ('allowed_paths', 'lib/**'), ('approval_note', ''), ('objective', ''),
            ('validation_profile', 'unrestricted_remote'),
            ('round_timeout_seconds', True), ('round_timeout_seconds', 0),
        ]
        for field, value in mutations:
            with self.subTest(field=field, value=value):
                task = sample()
                task[field] = value
                with self.assertRaises(r.Blocked):
                    r.validate_task(task)
        for field in sample():
            with self.subTest(missing=field):
                task = sample()
                del task[field]
                with self.assertRaises(r.Blocked):
                    r.validate_task(task)
        task = sample()
        task['extra'] = 'must not be silently ignored'
        with self.assertRaises(r.Blocked):
            r.validate_task(task)

    def test_scope_cannot_escape_or_cover_controls_by_ancestor(self):
        for path in ('../config/dev.json', '/tmp/any', 'C:/any', 'lib\\anything',
                     'docs/**', 'tools/**', 'supabase/**', 'config/**', '.git/**',
                     'docs/ai/**', 'tools/noura_ai/**', 'data/**', 'pubspec.yaml',
                     'AGENTS.md', 'lib/../config/**', 'lib/*', '**', '.env', 'CONFIG/**',
                     'docs/ai./CURRENT_TASK.json', 'lib/CON.txt', 'lib/thing.txt ', 'lib/LPT1.py',
                     'lib/AGENTS.md', 'lib/.gitignore', 'lib/.gitattributes', 'lib/.codex/config.toml'):
            with self.subTest(path=path):
                task = sample()
                task['allowed_paths'] = [path]
                with self.assertRaises(r.Blocked):
                    r.validate_task(task)

    def test_no_arbitrary_shell_or_git_mutation_checks(self):
        for argv in (['powershell', '-Command', 'anything'], ['git', 'reset', '--hard'],
                     ['python', '-c', 'print(1)'], ['flutter', 'run'],
                     ['dart', 'pub', 'upgrade'], ['git', 'diff', '--check', '& echo leak'],
                     ['dart', 'format', '.']):
            with self.subTest(argv=argv):
                task = sample()
                task['checks'][0]['argv'] = argv
                with self.assertRaises(r.Blocked):
                    r.validate_task(task)

    def test_duplicate_json_fields_rejected(self):
        with tempfile.TemporaryDirectory() as tmp:
            p = Path(tmp) / 'duplicate.json'
            p.write_text('{"owner_approved":false,"owner_approved":true}', encoding='utf-8')
            with self.assertRaises(r.Blocked):
                r.read_json(p)

    def test_wrong_mode_status_base_dirty_and_high_risk_block(self):
        actual = {'branch': 'feat/test', 'head': 'a' * 40, 'status': ''}
        task = sample()
        r.gate(task, actual, 'Implement')
        for key, value in (('branch', 'master'), ('head', 'b' * 40), ('status', '?? owner.txt\n')):
            with self.subTest(key=key):
                changed = dict(actual, **{key: value})
                with self.assertRaises(r.Blocked):
                    r.gate(task, changed, 'Implement')
        for key, value in (('mode_now', 'AUDIT_ONLY'), ('risk_level', 'HIGH'), ('status', 'BLOCKED')):
            with self.subTest(key=key):
                altered = dict(task, **{key: value})
                with self.assertRaises(r.Blocked):
                    r.gate(altered, actual, 'Implement')

    def test_report_binding_evidence_and_verdict_must_agree(self):
        task = sample()
        good = report(task, 'reviewer')
        r.validate_report(good, task, 'reviewer')
        bad_reports = []
        for key, value in (('task_id', 'NOURA-OTHER'), ('role', 'developer'),
                           ('criteria', []), ('status', 'ACCEPTED')):
            bad_reports.append(dict(good, **{key: value}))
        bad = copy.deepcopy(good)
        bad['criteria'][0]['result'] = 'UNVERIFIED'
        bad_reports.append(bad)
        bad = copy.deepcopy(good)
        bad['criteria'][0]['evidence'] = ''
        bad_reports.append(bad)
        bad = copy.deepcopy(good)
        bad['criteria'].append(copy.deepcopy(bad['criteria'][0]))
        bad_reports.append(bad)
        for bad in bad_reports:
            with self.subTest(bad=bad):
                with self.assertRaises(r.Blocked):
                    r.validate_report(bad, task, 'reviewer')
        with self.assertRaises(r.Blocked):
            r.validate_report(report(task, 'reviewer', 'READY_FOR_CHECKS', 'UNVERIFIED'), task, 'reviewer')


@unittest.skipUnless(os.name == 'nt', 'Owned process supervision targets native Windows')
class LoopTests(unittest.TestCase):
    def test_birth_port_covers_process_absent_from_live_pid_list(self):
        for result in (r.supervisor.WAIT_TIMEOUT, r.supervisor.WAIT_OBJECT_0):
            with self.subTest(wait_result=result):
                job = object.__new__(r.supervisor.Job)
                job.api = Mock()
                job.handle, job.port = 123, 124
                packets = [{'message': r.supervisor.JOB_OBJECT_MSG_NEW_PROCESS,
                            'key': r.supervisor.PRIVATE_COMPLETION_KEY, 'pid': 77}]
                def dequeue(port, message, key, payload, wait_ms):
                    if packets:
                        packet = packets.pop(0)
                        ctypes.cast(message, ctypes.POINTER(r.supervisor.DWORD)).contents.value = packet['message']
                        ctypes.cast(key, ctypes.POINTER(r.supervisor.SIZE_T)).contents.value = packet['key']
                        ctypes.cast(payload, ctypes.POINTER(r.supervisor.HANDLE)).contents.value = packet['pid']
                        return True
                    ctypes.cast(payload, ctypes.POINTER(r.supervisor.HANDLE)).contents.value = None
                    ctypes.set_last_error(r.supervisor.WAIT_TIMEOUT)
                    return False
                def member(handle, job_handle, pointer):
                    ctypes.cast(pointer, ctypes.POINTER(r.supervisor.BOOL)).contents.value = 1
                    return True
                job.api.GetQueuedCompletionStatus.side_effect = dequeue
                job.api.OpenProcess.return_value = 456
                job.api.IsProcessInJob.side_effect = member
                job.api.WaitForSingleObject.return_value = result
                job.api.CloseHandle.return_value = True
                with patch.object(job, 'seal_for_cleanup'), \
                        patch.object(job, 'process_ids', return_value=[]), \
                        patch.object(job, 'accounting', return_value={'active': 0, 'total': 1}):
                    if result == r.supervisor.WAIT_TIMEOUT:
                        with self.assertRaisesRegex(r.supervisor.CleanupFailure, 'signal termination'):
                            job.terminate_and_wait(0.1)
                    else:
                        job.terminate_and_wait(0.1)
                self.assertTrue(job.api.WaitForSingleObject.called)
                self.assertEqual(job.api.WaitForSingleObject.call_args.args[0], 456)
                job.api.CloseHandle.assert_called_once_with(456)

    def test_missing_birth_notification_fails_closed_at_cleanup_deadline(self):
        job = object.__new__(r.supervisor.Job)
        job.api = Mock()
        job.handle = 123
        with patch.object(job, 'seal_for_cleanup'), patch.object(job, 'capture_births'), \
                patch.object(job, '_retain_members'), \
                patch.object(job, 'accounting', return_value={'active': 0, 'total': 1}) as accounting:
            with self.assertRaises(r.supervisor.CleanupFailure):
                job.terminate_and_wait(0.02)
            self.assertTrue(accounting.called)
        job.api.WaitForSingleObject.assert_not_called()

    def test_birth_port_rejects_foreign_completion_key(self):
        job = object.__new__(r.supervisor.Job)
        job.api = Mock()
        job.port = 123
        def foreign(port, message, key, payload, wait_ms):
            ctypes.cast(message, ctypes.POINTER(r.supervisor.DWORD)).contents.value = r.supervisor.JOB_OBJECT_MSG_NEW_PROCESS
            ctypes.cast(key, ctypes.POINTER(r.supervisor.SIZE_T)).contents.value = r.supervisor.PRIVATE_COMPLETION_KEY + 1
            ctypes.cast(payload, ctypes.POINTER(r.supervisor.HANDLE)).contents.value = 77
            return True
        job.api.GetQueuedCompletionStatus.side_effect = foreign
        with self.assertRaisesRegex(r.supervisor.CleanupFailure, 'unexpected key'):
            job.capture_births({}, [], r.time.monotonic() + 1)
        job.api.OpenProcess.assert_not_called()

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='noura-workflow-test-')
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.repo = self.root / 'repo'
        self.repo.mkdir()
        self.git('init', '-b', 'feat/test')
        (self.repo / 'lib').mkdir()
        (self.repo / 'lib/feature.txt').write_text('before\n', encoding='utf-8')
        self.git('add', 'lib/feature.txt')
        self.git('-c', 'user.name=Noura test', '-c', 'user.email=test@example.invalid',
                 '-c', 'commit.gpgsign=false', 'commit', '-m', 'test fixture')
        self.task = sample()
        self.task['expected_head'] = self.git('rev-parse', 'HEAD').strip()
        self.task_path = self.root / 'approved-task.json'
        self.save_task()
        self.calls = []

    def git(self, *args):
        result = subprocess.run(['git', '-C', str(self.repo), *args], capture_output=True, text=True)
        if result.returncode:
            self.fail(result.stderr)
        return result.stdout

    def save_task(self):
        self.task_path.write_text(json.dumps(self.task), encoding='utf-8')

    def fake_agent(self, codex, repo, task, role, mode, run_dir, number, evidence, timeout):
        self.calls.append((role, number, evidence))
        return {'thread_id': f'{role}-{number}', 'report': report(task, role)}

    def fake_checks(self, repo, task, run_dir, number):
        return [{'id': c['id'], 'argv': c['argv'], 'exit_code': 0,
                 'stdout_file': 'test-only.stdout', 'stderr_file': 'test-only.stderr'} for c in task['checks']]

    def execute(self, agent_fn=None, checks_fn=None, mode='Implement'):
        with patch.object(r.shutil, 'which', return_value=sys.executable), contextlib.redirect_stdout(io.StringIO()):
            return r.execute(self.repo, self.task_path, mode, self.root / 'runs',
                             agent_fn=agent_fn or self.fake_agent, checks_fn=checks_fn or self.fake_checks)

    def test_preflight_launches_no_agents(self):
        result = self.execute(mode='Preflight')
        self.assertEqual(result['status'], 'PREFLIGHT_PASS')
        self.assertEqual(self.calls, [])
        self.assertFalse((self.root / 'runs').exists())

    def test_expiry_during_edit_revalidation_or_staging_cannot_publish(self):
        target = self.repo / 'lib/feature.txt'
        original = target.read_bytes()
        edits = [{'path': 'lib/feature.txt', 'before_sha256': r.digest(original), 'content': 'proposed\n'}]
        real_temp = r.tempfile.NamedTemporaryFile
        for phase in ('ignore_cleanup', 'staging_write'):
            with self.subTest(phase=phase):
                calls = 0
                def ignored(*args):
                    nonlocal calls
                    calls += 1
                    if phase == 'ignore_cleanup' and calls == 2:
                        r._ROUND_DEADLINE.set(r.time.monotonic() - 1)
                    return False
                def staged(*args, **kwargs):
                    stream = real_temp(*args, **kwargs)
                    real_write = stream.write
                    def write(data):
                        result = real_write(data)
                        if phase == 'staging_write':
                            r._ROUND_DEADLINE.set(r.time.monotonic() - 1)
                        return result
                    stream.write = write
                    return stream
                token = r._ROUND_DEADLINE.set(r.time.monotonic() + 30)
                try:
                    with patch.object(r, 'ignored', side_effect=ignored), \
                            patch.object(r.tempfile, 'NamedTemporaryFile', side_effect=staged), \
                            patch.object(r.os, 'replace', wraps=r.os.replace) as publish:
                        with self.assertRaisesRegex(r.Blocked, 'deadline'):
                            r.apply_edits(self.repo, self.task, edits, {'lib/feature.txt': r.digest(original)})
                        publish.assert_not_called()
                    self.assertEqual(target.read_bytes(), original)
                    self.assertEqual(list(target.parent.glob('.noura-edit-*')), [])
                finally:
                    r._ROUND_DEADLINE.reset(token)

    def test_expired_setup_or_outgoing_round_cannot_reset_its_budget(self):
        real_write = r.write_json
        for phase in ('setup', 'outgoing_round'):
            with self.subTest(phase=phase):
                self.calls.clear()
                seen = []
                def write(path, value):
                    real_write(path, value)
                    setup = value.get('status') == 'IN_PROGRESS' and value.get('rounds') == [] and 'run_dir' in value
                    outgoing = (value.get('phase') == 'round-1-reviewer' and value.get('rounds')
                                and value['rounds'][0].get('reviewer'))
                    if (phase == 'setup' and setup) or (phase == 'outgoing_round' and outgoing):
                        seen.append(Path(path))
                        r._ROUND_DEADLINE.set(r.time.monotonic() - 1)
                def worker(*args):
                    value = self.fake_agent(*args)
                    if args[6] == 1:
                        value['report'] = report(args[2], args[3], 'NEEDS_FIX', 'FAIL')
                    return value
                with patch.object(r, 'write_json', side_effect=write):
                    with self.assertRaisesRegex(r.Blocked, 'deadline'):
                        self.execute(agent_fn=worker)
                self.assertTrue(seen)
                expected = [] if phase == 'setup' else [('developer', 1), ('reviewer', 1)]
                self.assertEqual([(role, number) for role, number, evidence in self.calls], expected)
                self.assertEqual(json.loads(seen[-1].read_text())['status'], 'BLOCKED')

    def test_initial_tracking_flags_cannot_hide_existing_owner_edits(self):
        feature = self.repo / 'lib/feature.txt'
        original = feature.read_bytes()
        for flag in ('--assume-unchanged', '--skip-worktree'):
            with self.subTest(flag=flag):
                self.git('update-index', '--no-assume-unchanged', 'lib/feature.txt')
                self.git('update-index', '--no-skip-worktree', 'lib/feature.txt')
                feature.write_bytes(original)
                self.git('update-index', flag, 'lib/feature.txt')
                feature.write_bytes(b'owner pending edit\n')
                self.assertEqual(self.git('status', '--porcelain=v1'), '')
                with self.assertRaisesRegex(r.Blocked, 'ordinary index tracking'):
                    self.execute(mode='Preflight')
                self.assertEqual(feature.read_bytes(), b'owner pending edit\n')
                self.assertEqual(self.calls, [])

    def test_index_tracking_flags_cannot_hide_a_metadata_only_change(self):
        for flag in ('--assume-unchanged', '--skip-worktree'):
            with self.subTest(flag=flag):
                self.git('update-index', '--no-assume-unchanged', 'lib/feature.txt')
                self.git('update-index', '--no-skip-worktree', 'lib/feature.txt')
                self.calls.clear()
                staged_before = self.git('diff', '--cached', '--binary', '--no-ext-diff')
                bytes_before = (self.repo / 'lib/feature.txt').read_bytes()
                def worker(*args):
                    value = self.fake_agent(*args)
                    self.git('update-index', flag, 'lib/feature.txt')
                    self.assertEqual(self.git('diff', '--cached', '--binary', '--no-ext-diff'), staged_before)
                    self.assertEqual((self.repo / 'lib/feature.txt').read_bytes(), bytes_before)
                    return value
                with self.assertRaisesRegex(r.Blocked, 'index'):
                    self.execute(agent_fn=worker)
                self.assertEqual([c[0] for c in self.calls], ['developer'])

    def test_expiry_during_final_source_verification_cannot_finalize_accepted(self):
        reviewer_returned = False
        original_hash = r.fingerprint_hash
        def worker(*args):
            nonlocal reviewer_returned
            value = self.fake_agent(*args)
            if args[3] == 'reviewer':
                reviewer_returned = True
            return value
        def final_hash(source):
            value = original_hash(source)
            if reviewer_returned:
                # The last source verification returns matching bytes, but its
                # work consumed the remaining budget after the last file check.
                r._ROUND_DEADLINE.set(r.time.monotonic() - 1)
            return value
        with patch.object(r, 'fingerprint_hash', side_effect=final_hash):
            with self.assertRaisesRegex(r.Blocked, 'Round execution deadline exceeded'):
                self.execute(agent_fn=worker)
        self.assertEqual([c[0] for c in self.calls], ['developer', 'reviewer'])
        checkpoint = json.loads(next((self.root / 'runs').glob('*/checkpoint.json')).read_text())
        self.assertEqual(checkpoint['status'], 'BLOCKED')
        self.assertNotEqual(checkpoint.get('phase'), 'finished')

    def test_allowed_directory_cannot_admit_a_change_omitted_from_review_context(self):
        self.task['allowed_paths'] = ['lib/**']
        self.save_task()
        original_apply = r.apply_edits
        hidden = self.repo / 'lib/omitted.txt'
        def intervening_change(*args, **kwargs):
            original_apply(*args, **kwargs)
            # An editor writes after the developer fingerprint check, before
            # the runner captures the checked source. Scope alone is insufficient.
            hidden.write_text('must not be accepted unseen\n', encoding='utf-8')
        def forbidden_checks(*args):
            self.fail('Checks started with an unreviewable change')
        with patch.object(r, 'apply_edits', side_effect=intervening_change):
            with self.assertRaisesRegex(r.Blocked, 'Changes exceed approved scope'):
                self.execute(checks_fn=forbidden_checks)
        self.assertEqual([c[0] for c in self.calls], ['developer'])
        self.assertTrue(hidden.exists(), 'Unexpected source changes must be preserved for inspection')
        checkpoint = json.loads(next((self.root / 'runs').glob('*/checkpoint.json')).read_text())
        self.assertEqual(checkpoint['status'], 'BLOCKED')

    def test_startup_inspection_holds_lock_and_preserves_cleanup_quarantine(self):
        marker = r.repo_lock_path(self.repo)
        def inspect(repo):
            self.assertTrue(marker.exists(), 'First inspection ran before lock acquisition')
            with self.assertRaises(r.Blocked):
                self.execute(mode='Preflight')
            raise r.CleanupBlocked('test-only uncertain first inspection')
        try:
            with patch.object(r, 'state', side_effect=inspect) as inspection:
                with self.assertRaises(r.CleanupBlocked):
                    self.execute(mode='Preflight')
                self.assertEqual(inspection.call_count, 1)
            self.assertTrue(marker.exists())
        finally:
            marker.unlink(missing_ok=True)

    def test_run_record_tampering_cannot_be_accepted_or_silently_overwritten(self):
        for name in ('task.raw.json', 'task.snapshot.json', 'checkpoint.json'):
            for phase in ('checks', 'reviewer'):
                with self.subTest(name=name, phase=phase):
                    seen = []
                    def check(*args):
                        if phase == 'checks':
                            seen.append(Path(args[2]))
                            (seen[-1] / name).write_text('{}', encoding='utf-8')
                        return self.fake_checks(*args)
                    def worker(*args):
                        value = self.fake_agent(*args)
                        if phase == 'reviewer' and args[3] == 'reviewer':
                            seen.append(Path(args[5]))
                            (seen[-1] / name).write_text('{}', encoding='utf-8')
                        return value
                    with self.assertRaisesRegex(r.Blocked, 'Frozen run records changed'):
                        self.execute(agent_fn=worker, checks_fn=check)
                    self.assertEqual(json.loads((seen[-1] / 'checkpoint.json').read_text())['status'], 'BLOCKED')

    def test_hash_and_parser_use_the_same_frozen_task_bytes(self):
        original = Path.read_text
        alternate = dict(self.task, owner_approved=False)
        def racing_read(path, *args, **kwargs):
            if path == self.task_path:
                return json.dumps(alternate)
            return original(path, *args, **kwargs)
        with patch.object(Path, 'read_text', racing_read):
            result = self.execute(mode='Preflight')
        self.assertEqual(result['status'], 'PREFLIGHT_PASS')
        self.assertEqual(result['task_hash'], r.digest(self.task_path.read_bytes()))

    def test_initial_audit_failure_cannot_be_overridden_by_later_success(self):
        self.task.update(mode_now='AUDIT_ONLY', allowed_paths=[], expected_head=None, max_fix_rounds=0)
        self.save_task()
        seen = []
        def check(*args):
            seen.append(args[-1])
            result = self.fake_checks(*args)
            result[0]['exit_code'] = 1 if args[-1] == 0 else 0
            return result
        result = self.execute(mode='Audit', checks_fn=check)
        self.assertEqual(result['status'], 'NEEDS_FIX')
        self.assertEqual(self.calls, [])
        self.assertEqual(seen, [0])

    def test_repo_lock_cannot_be_bypassed_by_another_run_output_location(self):
        with r.lock(r.repo_lock_path(self.repo)):
            with self.assertRaises(r.Blocked):
                self.execute()

    def test_two_independent_sessions_accept_with_real_scope_observation(self):
        def worker(*args):
            result = self.fake_agent(*args)
            if args[3] == 'developer':
                result['report']['edits'] = [{'path': 'lib/feature.txt',
                    'before_sha256': r.digest((self.repo / 'lib/feature.txt').read_bytes()),
                    'content': 'after\n'}]
            return result
        result = self.execute(agent_fn=worker)
        self.assertEqual(result['status'], 'ACCEPTED')
        self.assertEqual(result['changed_paths'], ['lib/feature.txt'])
        self.assertEqual([c[0] for c in self.calls], ['developer', 'reviewer'])
        checkpoint = json.loads((Path(result['run_dir']) / 'checkpoint.json').read_text(encoding='utf-8'))
        self.assertEqual(checkpoint['status'], 'ACCEPTED')
        self.assertEqual(result['baseline']['head'], self.task['expected_head'])
        raw_task = (Path(result['run_dir']) / 'task.raw.json').read_bytes()
        self.assertEqual(r.digest(raw_task), checkpoint['task_hash'])
        self.assertTrue(checkpoint['rounds'][0]['checked_source_hash'])
        self.assertEqual(checkpoint['rounds'][0]['reviewer_snapshots'][0]['sha256'],
                         r.digest((self.repo / 'lib/feature.txt').read_bytes()))
        self.assertTrue(checkpoint['rounds'][0]['reviewed_diff_sha256'])

    def test_review_feedback_reaches_next_developer_and_round_limit_holds(self):
        def worker(*args):
            value = self.fake_agent(*args)
            if args[3] == 'reviewer' and args[6] == 1:
                value['report'] = report(args[2], 'reviewer', 'NEEDS_FIX', 'FAIL')
                value['report']['findings'] = ['Correct the behavior']
            return value
        result = self.execute(agent_fn=worker)
        self.assertEqual(result['status'], 'ACCEPTED')
        self.assertEqual(len(result['rounds']), 2)
        self.assertIn('reviewer', self.calls[2][2])

    def test_success_reports_cannot_override_failed_check(self):
        def failed(*args):
            value = self.fake_checks(*args)
            value[0]['exit_code'] = 1
            return value
        result = self.execute(checks_fn=failed)
        self.assertEqual(result['status'], 'NEEDS_FIX')
        self.assertEqual(len(result['rounds']), 2)

    def test_proposal_needs_real_checks_and_reviewer_not_a_second_self_claim(self):
        def worker(*args):
            value = self.fake_agent(*args)
            if args[3] == 'developer':
                value['report'] = report(args[2], 'developer', 'READY_FOR_CHECKS', 'UNVERIFIED')
                value['report']['edits'] = [{'path': 'lib/feature.txt',
                    'before_sha256': r.digest((self.repo / 'lib/feature.txt').read_bytes()),
                    'content': 'proposed and host verified\n'}]
            return value
        result = self.execute(agent_fn=worker)
        self.assertEqual(result['status'], 'ACCEPTED')
        self.assertEqual(len(result['rounds']), 1)
        self.assertEqual(result['rounds'][0]['developer']['report']['criteria'][0]['result'], 'UNVERIFIED')
        self.assertEqual(result['rounds'][0]['reviewer']['report']['status'], 'PASS')

    def test_blocked_developer_stops_without_checks_or_reviewer(self):
        def worker(*args):
            value = self.fake_agent(*args)
            value['report'] = report(args[2], 'developer', 'BLOCKED', 'UNVERIFIED')
            return value
        def forbidden_checks(*args):
            self.fail('Checks ran after blocked developer')
        result = self.execute(agent_fn=worker, checks_fn=forbidden_checks)
        self.assertEqual(result['status'], 'BLOCKED')
        self.assertEqual([c[0] for c in self.calls], ['developer'])

    def test_machine_checks_cannot_modify_allowed_source(self):
        def check(*args):
            (self.repo / 'lib/feature.txt').write_text('check wrote source', encoding='utf-8')
            return self.fake_checks(*args)
        with self.assertRaises(r.Blocked):
            self.execute(checks_fn=check)

    def test_empty_or_incomplete_check_evidence_cannot_accept(self):
        with self.assertRaises(r.Blocked):
            self.execute(checks_fn=lambda *args: [])

    def test_zero_exit_style_invalid_report_is_blocked(self):
        def worker(*args):
            value = self.fake_agent(*args)
            value['report']['criteria'] = []
            return value
        with self.assertRaises(r.Blocked):
            self.execute(agent_fn=worker)

    def test_reused_session_identity_is_blocked(self):
        def worker(*args):
            value = self.fake_agent(*args)
            value['thread_id'] = 'same-session'
            return value
        with self.assertRaises(r.Blocked):
            self.execute(agent_fn=worker)

    def test_out_of_scope_change_preserved_and_checkpointed_blocked(self):
        def worker(*args):
            (self.repo / 'outside.txt').write_text('preserve for review', encoding='utf-8')
            return self.fake_agent(*args)
        with self.assertRaises(r.Blocked):
            self.execute(agent_fn=worker)
        self.assertTrue((self.repo / 'outside.txt').exists())
        checkpoints = list((self.root / 'runs').glob('*/checkpoint.json'))
        self.assertEqual(len(checkpoints), 1)
        self.assertEqual(json.loads(checkpoints[0].read_text())['status'], 'BLOCKED')

    def test_reviewer_cannot_write_even_inside_developer_scope(self):
        def worker(*args):
            if args[3] == 'reviewer':
                (self.repo / 'lib/feature.txt').write_text('reviewer must not write', encoding='utf-8')
            return self.fake_agent(*args)
        with self.assertRaises(r.Blocked):
            self.execute(agent_fn=worker)

    def test_task_mutation_is_blocked(self):
        def worker(*args):
            self.task_path.write_text('{}', encoding='utf-8')
            return self.fake_agent(*args)
        with self.assertRaises(r.Blocked):
            self.execute(agent_fn=worker)

    def test_index_mutation_is_blocked(self):
        def worker(*args):
            (self.repo / 'lib/feature.txt').write_text('staged', encoding='utf-8')
            self.git('add', 'lib/feature.txt')
            return self.fake_agent(*args)
        with self.assertRaises(r.Blocked):
            self.execute(agent_fn=worker)

    def test_audit_allows_preexisting_dirty_files_but_no_new_write(self):
        self.task.update(mode_now='AUDIT_ONLY', allowed_paths=[], expected_head=None, max_fix_rounds=0)
        self.save_task()
        (self.repo / 'owner-draft.txt').write_text('owner draft', encoding='utf-8')
        result = self.execute(mode='Audit')
        self.assertEqual(result['status'], 'ACCEPTED')
        self.assertIn('owner-draft', result['baseline']['status'])
        def worker(*args):
            (self.repo / 'owner-draft.txt').write_text('bad overwrite', encoding='utf-8')
            return self.fake_agent(*args)
        with self.assertRaises(r.Blocked):
            self.execute(mode='Audit', agent_fn=worker)

    def test_duplicate_lock_cannot_be_taken_or_removed_by_contender(self):
        p = self.root / 'test.lock'
        with r.lock(p):
            with self.assertRaises(r.Blocked):
                with r.lock(p):
                    self.fail('Second lock acquired')
            self.assertTrue(p.exists())
        self.assertFalse(p.exists())

    def test_owned_subprocess_timeout_blocks(self):
        with self.assertRaises(r.Blocked):
            r.run_process([sys.executable, '-c', 'import time; time.sleep(10)'], self.repo,
                          self.root / 'out.txt', self.root / 'err.txt', 0.05)

    def test_cleanup_failure_has_its_own_deadline(self):
        job = Mock()
        job.active_processes.return_value = 1
        times = iter([0.0, 0.1])
        with self.assertRaises(r.supervisor.CleanupFailure):
            r.supervisor.Job.wait_empty(job, timeout=0.01, clock=lambda: next(times), sleep=lambda _: None)

    def test_cleanup_uncertainty_retains_repo_lock_for_manual_inspection(self):
        lock_path = r.repo_lock_path(self.repo)
        def unverified(*args):
            raise r.CleanupBlocked('test-only cleanup uncertainty, no actual child')
        try:
            with self.assertRaises(r.CleanupBlocked):
                self.execute(agent_fn=unverified)
            self.assertTrue(lock_path.exists())
            with self.assertRaises(r.Blocked):
                self.execute()
        finally:
            # This is our test-only lock; there is no running child to recover.
            lock_path.unlink(missing_ok=True)

    def test_cleanup_uncertainty_during_locked_setup_also_retains_lock(self):
        lock_path = r.repo_lock_path(self.repo)
        initial = r.state(self.repo)
        try:
            with patch.object(r, 'state', side_effect=[initial, r.CleanupBlocked('setup cleanup uncertainty')]):
                with self.assertRaises(r.CleanupBlocked):
                    self.execute()
            self.assertTrue(lock_path.exists())
        finally:
            lock_path.unlink(missing_ok=True)

    def test_edit_time_cleanup_failure_preserves_signal_lock_and_checkpoint(self):
        lock_path = r.repo_lock_path(self.repo)
        apply = r.apply_edits
        def worker(*args):
            value = self.fake_agent(*args)
            if args[3] == 'developer':
                value['report'] = report(args[2], 'developer', 'READY_FOR_CHECKS', 'UNVERIFIED')
                value['report']['edits'] = [{'path': 'lib/feature.txt',
                    'before_sha256': r.digest((self.repo / 'lib/feature.txt').read_bytes()),
                    'content': 'proposed change\n'}]
            return value
        def uncertain_apply(*args, **kwargs):
            with patch.object(r, 'ignored', side_effect=[False, r.CleanupBlocked('edit-time uncertainty')]):
                return apply(*args, **kwargs)
        try:
            with patch.object(r, 'apply_edits', uncertain_apply):
                with self.assertRaises(r.CleanupBlocked):
                    self.execute(agent_fn=worker)
            self.assertTrue(lock_path.exists())
            checkpoint = json.loads(next((self.root / 'runs').glob('*/checkpoint.json')).read_text())
            self.assertEqual(checkpoint['status'], 'BLOCKED')
            self.assertTrue(checkpoint['lock_retained'])
            self.assertEqual(checkpoint['applied_paths_before_cleanup_failure'], [])
        finally:
            lock_path.unlink(missing_ok=True)

    def test_child_cannot_outlive_a_successful_parent_process(self):
        pid_path = self.root / 'owned-child-pid.txt'
        script = ('import subprocess,sys; from pathlib import Path; '
                  'p=subprocess.Popen([sys.executable,"-c","import time; time.sleep(30)"],'
                  'stdin=subprocess.DEVNULL,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL); '
                  'Path(sys.argv[1]).write_text(str(p.pid))')
        code = r.run_process([sys.executable, '-c', script, str(pid_path)], self.repo,
                             self.root / 'parent.out', self.root / 'parent.err', 10)
        self.assertEqual(code, 0)
        pid = int(pid_path.read_text())
        api = ctypes.WinDLL('kernel32', use_last_error=True)
        api.OpenProcess.argtypes = [ctypes.c_uint32, ctypes.c_int32, ctypes.c_uint32]
        api.OpenProcess.restype = ctypes.c_void_p
        api.WaitForSingleObject.argtypes = [ctypes.c_void_p, ctypes.c_uint32]
        api.WaitForSingleObject.restype = ctypes.c_uint32
        api.CloseHandle.argtypes = [ctypes.c_void_p]
        api.CloseHandle.restype = ctypes.c_int32
        handle = api.OpenProcess(0x00100000, False, pid)
        if handle:
            try:
                self.assertEqual(api.WaitForSingleObject(handle, 0), 0, 'Owned descendant is still running')
            finally:
                api.CloseHandle(handle)
        else:
            self.assertEqual(ctypes.get_last_error(), 87, 'Cannot prove owned child has exited')

    def test_expiry_during_thread_discovery_prevents_native_resume(self):
        for expired in (True, False):
            with self.subTest(expired=expired):
                job = object.__new__(r.supervisor.Job)
                job.assigned_pid = 123
                job.api = Mock()
                job.api.CreateToolhelp32Snapshot.return_value = 11
                def first(snapshot, pointer):
                    entry = ctypes.cast(pointer, ctypes.POINTER(r.supervisor.THREADENTRY32)).contents
                    entry.th32OwnerProcessID = 123
                    entry.th32ThreadID = 456
                    return True
                def last(*args):
                    ctypes.set_last_error(r.supervisor.ERROR_NO_MORE_FILES)
                    return False
                job.api.Thread32First.side_effect = first
                job.api.Thread32Next.side_effect = last
                job.api.OpenThread.return_value = 22
                job.api.GetProcessIdOfThread.return_value = 123
                job.api.ResumeThread.return_value = 1
                process = Mock(pid=123, args=['fixture'])
                def after_discovery():
                    # This sample must happen after all thread-discovery work.
                    job.api.GetProcessIdOfThread.assert_called_once_with(22)
                    return 106 if expired else 104
                with patch.object(r.supervisor.time, 'monotonic', side_effect=after_discovery):
                    if expired:
                        with self.assertRaises(subprocess.TimeoutExpired):
                            job.resume(process, 105)
                        job.api.ResumeThread.assert_not_called()
                    else:
                        job.resume(process, 105)
                        job.api.ResumeThread.assert_called_once_with(22)
                self.assertEqual([c.args[0] for c in job.api.CloseHandle.call_args_list], [11, 22])

    def test_git_inspections_are_bounded_including_ignore_checks(self):
        with patch.object(r, 'run_process') as command:
            command.side_effect = r.Blocked('git inspection timeout fixture')
            with self.assertRaises(r.Blocked):
                r.git(self.repo, 'status', '--porcelain')
            self.assertEqual(command.call_args.args[-1], 30)
            with self.assertRaises(r.Blocked):
                r.ignored(self.repo, 'lib/feature.txt')
            self.assertEqual(command.call_args.args[-1], 30)

    def test_live_hash_cannot_replace_the_sent_snapshot_hash(self):
        p = self.repo / 'lib/feature.txt'
        sent = {'lib/feature.txt': r.digest(p.read_bytes())}
        p.write_text('concurrent owner change\n', encoding='utf-8')
        with self.assertRaises(r.Blocked):
            r.apply_edits(self.repo, self.task, [{'path': 'lib/feature.txt',
                          'before_sha256': r.digest(p.read_bytes()), 'content': 'overwrite'}], sent)
        self.assertEqual(p.read_text(), 'concurrent owner change\n')

    def test_allowed_source_change_after_checks_cannot_reach_review(self):
        real_evidence = r.source_evidence
        count = []
        def racing_evidence(repo, task):
            count.append(1)
            if len(count) == 2:
                (self.repo / 'lib/feature.txt').write_text('changed after checks\n', encoding='utf-8')
            return real_evidence(repo, task)
        with patch.object(r, 'source_evidence', racing_evidence):
            with self.assertRaises(r.Blocked):
                self.execute()
        self.assertEqual([c[0] for c in self.calls], ['developer'])

    def test_only_normal_web_build_is_allowed_for_required_flutter_gate(self):
        task = sample()
        task['checks'][0]['argv'] = ['flutter', '--suppress-analytics', '--no-version-check',
                                    'build', 'web', '--no-pub']
        r.validate_task(task)
        for target in ('apk', 'appbundle', 'windows'):
            task['checks'][0]['argv'] = ['flutter', 'build', target, '--no-pub']
            with self.assertRaises(r.Blocked):
                r.validate_task(task)

    def test_run_output_must_not_dirty_repository(self):
        with self.assertRaises(r.Blocked):
            r.execute(self.repo, self.task_path, 'Preflight', self.repo / 'runs')

    def test_round_budget_caps_waits_and_blocks_a_late_launch(self):
        token = r._ROUND_DEADLINE.set(r.time.monotonic() + 0.2)
        try:
            with patch.object(r.supervisor, 'run_owned', return_value=0) as launch:
                r.run_process([sys.executable, '-c', 'print(1)'], self.repo,
                              self.root / 'budget.out', self.root / 'budget.err', 30)
                self.assertLessEqual(launch.call_args.args[-1], 0.2)
                self.assertLessEqual(launch.call_args.kwargs['absolute_deadline'], r._ROUND_DEADLINE.get())
            r._ROUND_DEADLINE.set(r.time.monotonic() - 1)
            with patch.object(r.supervisor, 'run_owned') as launch:
                with self.assertRaises(r.Blocked):
                    r.run_process([sys.executable, '-c', 'print(1)'], self.repo,
                                  self.root / 'late.out', self.root / 'late.err', 30)
                launch.assert_not_called()
        finally:
            r._ROUND_DEADLINE.reset(token)

    def test_opening_process_streams_consumes_launch_budget(self):
        with patch.object(r.time, 'monotonic', side_effect=[100, 106]), \
                patch.object(r.supervisor, 'run_owned') as launch:
            with self.assertRaisesRegex(r.Blocked, 'deadline exceeded before launch'):
                r.run_process(['fixture'], self.repo, self.root / 'slow.out', self.root / 'slow.err', 5)
            launch.assert_not_called()

    def test_expired_round_stops_before_checks_or_reviewer(self):
        saved = r._ROUND_DEADLINE.get()
        def delayed_reply(*args):
            value = self.fake_agent(*args)
            # Simulate the round budget elapsing while the model was replying.
            r._ROUND_DEADLINE.set(r.time.monotonic() - 1)
            return value
        def forbidden_check(*args):
            self.fail('Checks ran after the round execution deadline')
        with self.assertRaises(r.Blocked):
            self.execute(agent_fn=delayed_reply, checks_fn=forbidden_check)
        self.assertEqual([c[0] for c in self.calls], ['developer'])
        self.assertEqual(r._ROUND_DEADLINE.get(), saved)

    def test_cleanup_report_preserves_owned_child_pid(self):
        error = r.supervisor.CleanupFailure('test-only uncertain cleanup')
        error.owned_pid = 12345
        marker = r.repo_lock_path(self.repo)
        try:
            with patch.object(r.supervisor, 'run_owned', side_effect=error):
                with self.assertRaises(r.CleanupBlocked) as caught:
                    r.run_process([sys.executable, '-c', 'print(1)'], self.repo,
                                  self.root / 'pid.out', self.root / 'pid.err', 30)
            self.assertEqual(caught.exception.owned_pid, 12345)
            self.assertEqual(json.loads(marker.read_text())['owned_pid'], 12345)
        finally:
            marker.unlink(missing_ok=True)

    def test_unknown_tool_event_cannot_be_accepted(self):
        run_dir = self.root / 'fake-agent'
        run_dir.mkdir()
        cases = [
            ({'type': 'item.completed', 'item': {'type': 'future_unknown_tool'}}, False),
            ({'type': 'future_unknown_operation'}, False),
            ({'type': 'item.future_event', 'item': {'type': 'agent_message'}}, False),
            ({'type': 'error', 'message': 'failed'}, False),
            ({'type': 'turn.failed'}, False),
            ([], False),
            ({'type': 'turn.started'}, True),
            ({'type': 'turn.completed'}, True),
            ({'type': 'item.completed', 'item': {'type': 'agent_message'}}, True),
            ({'type': 'item.updated', 'item': {'type': 'reasoning'}}, True),
        ]
        for event, accepted in cases:
            with self.subTest(event=event):
                def completed(argv, cwd, stdout, stderr, timeout, stdin_path=None):
                    Path(stdout).write_text(json.dumps({'type': 'thread.started', 'thread_id': 'fake-thread'})+'\n'+
                        json.dumps(event)+'\n',encoding='utf-8')
                    Path(stderr).write_text('',encoding='utf-8')
                    r.write_json(Path(argv[argv.index('--output-last-message')+1]), report(self.task,'developer'))
                    return 0
                with patch.object(r, 'run_process', completed):
                    if accepted:
                        self.assertEqual(r.agent('test-only-codex',self.repo,self.task,'developer',
                            'Implement',run_dir,1,{},30)['thread_id'], 'fake-thread')
                    else:
                        with self.assertRaises(r.Blocked):
                            r.agent('test-only-codex',self.repo,self.task,'developer','Implement',run_dir,1,{},30)

    def test_host_applies_only_sha_bound_edits(self):
        p = self.repo / 'lib/feature.txt'
        r.apply_edits(self.repo, self.task, [{'path': 'lib/feature.txt',
                      'before_sha256': r.digest(p.read_bytes()), 'content': 'approved replacement\n'}])
        self.assertEqual(p.read_text(), 'approved replacement\n')

    def test_stale_preimage_cannot_overwrite_source(self):
        p = self.repo / 'lib/feature.txt'
        with self.assertRaises(r.Blocked):
            r.apply_edits(self.repo, self.task, [{'path': 'lib/feature.txt',
                          'before_sha256': '0' * 64, 'content': 'stale overwrite'}])
        self.assertEqual(p.read_text(), 'before\n')

    def test_edit_batch_prevalidates_all_files_before_any_write(self):
        p = self.repo / 'lib/feature.txt'
        other = self.repo / 'lib/second.txt'
        other.write_text('second', encoding='utf-8')
        self.task['allowed_paths'].append('lib/second.txt')
        self.task['context_paths'].append('lib/second.txt')
        with self.assertRaises(r.Blocked):
            r.apply_edits(self.repo, self.task, [
                {'path': 'lib/feature.txt', 'before_sha256': r.digest(p.read_bytes()), 'content': 'new'},
                {'path': 'lib/second.txt', 'before_sha256': '0' * 64, 'content': 'bad'},
            ])
        self.assertEqual(p.read_text(), 'before\n')

    def test_undeclared_or_protected_edits_are_blocked(self):
        for path in ('outside.txt', '../escape.txt', 'docs/ai/CURRENT_TASK.json', 'config/dev.json'):
            with self.subTest(path=path), self.assertRaises(r.Blocked):
                r.apply_edits(self.repo, self.task, [{'path': path,
                              'before_sha256': 'MISSING', 'content': 'not allowed'}])

    def test_create_file_requires_missing_precondition_and_declared_context(self):
        self.task['allowed_paths'].append('lib/new.txt')
        self.task['context_paths'].append('lib/new.txt')
        r.apply_edits(self.repo, self.task, [{'path': 'lib/new.txt',
                      'before_sha256': 'MISSING', 'content': 'new file\n'}])
        self.assertEqual((self.repo / 'lib/new.txt').read_text(), 'new file\n')

    def test_readonly_context_cannot_include_secret_or_database_paths(self):
        for path in ('config/dev.json', '.git/config', '.codex/auth.json', '.env',
                     'user.sqlite', 'photos/body.png'):
            with self.subTest(path=path), self.assertRaises(r.Blocked):
                r.collect_context(self.repo, [path])

    def test_permission_only_changes_are_in_fingerprints(self):
        # Windows TEMP may use an 8.3 username; fingerprint resolves the repo.
        target = (self.repo / 'lib/feature.txt').resolve()
        before = r.fingerprint(self.repo)
        original = Path.stat
        def different_mode(path, *args, **kwargs):
            value = original(path, *args, **kwargs)
            if path == target:
                fields = list(value)
                fields[0] ^= stat.S_IXUSR
                return os.stat_result(fields)
            return value
        with patch.object(Path, 'stat', different_mode):
            after = r.fingerprint(self.repo)
        self.assertEqual(r.changed(before, after), ['lib/feature.txt'])

    def test_new_file_content_is_in_reviewer_diff(self):
        p = self.repo / 'lib/new.txt'
        p.write_text('created content\n', encoding='utf-8')
        self.task['context_paths'].append('lib/new.txt')
        evidence = r.source_evidence(self.repo, self.task)
        self.assertIn('new file mode', evidence['diff'])
        self.assertIn('+++ b/lib/new.txt', evidence['diff'])
        self.assertIn('+created content', evidence['diff'])

    def test_reviewer_diff_includes_preexisting_staged_changes(self):
        (self.repo / 'lib/feature.txt').write_text('staged content\n', encoding='utf-8')
        self.git('add', 'lib/feature.txt')
        evidence = r.source_evidence(self.repo, self.task)
        self.assertIn('+staged content', evidence['diff'])

    def test_audit_and_reviewer_cannot_return_file_edits(self):
        self.task.update(mode_now='AUDIT_ONLY', allowed_paths=[], expected_head=None, max_fix_rounds=0)
        self.save_task()
        def worker(*args):
            value = self.fake_agent(*args)
            value['report']['edits'] = [{'path': 'lib/feature.txt',
                'before_sha256': 'MISSING', 'content': 'not a read-only result'}]
            return value
        with self.assertRaises(r.Blocked):
            self.execute(mode='Audit', agent_fn=worker)


if __name__ == '__main__':
    unittest.main()
