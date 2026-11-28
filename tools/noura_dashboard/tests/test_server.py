import http.client
import hashlib
import copy
import importlib.util
import json
import os
from pathlib import Path
import tempfile
import re
import shutil
import subprocess
from threading import Thread
import time
import unittest
from unittest.mock import patch


MODULE = Path(__file__).resolve().parents[1] / 'server.py'
SPEC = importlib.util.spec_from_file_location('noura_dashboard_server', MODULE)
server = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(server)


def write(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value), encoding='utf-8')
    return path


def session(role, verdict):
    return {'thread_id': f'{role}-thread', 'report': {'role': role, 'task_id': 'NOURA-TEST-1', 'status': verdict,
            'summary': 'Bearer fake-bearer password="fake password" api_key=fake-key sb_secret_fake eyJaa.bb.cc',
            'findings': ['Điểm cần theo dõi'], 'criteria': [{'id': 'scope', 'result': 'PASS', 'evidence': 'Bằng chứng'}],
            'edits': []}}


def checkpoint(run_id):
    check = {'id': 'fixed-check', 'exit_code': 0, 'stdout_tail': 'PRIVATE-OUTPUT', 'argv': ['git', 'diff', '--check']}
    return {'schema_version': 2, 'task_id': 'NOURA-TEST-1', 'status': 'ACCEPTED', 'mode': 'Audit', 'phase': 'finished',
            'run_dir': f'C:\\private\\{run_id}', 'baseline': {'head': 'a' * 40, 'branch':'feat/test', 'status':''}, 'initial_checks': [check.copy()],
            'rounds': [{'round': 1, 'developer': session('developer', 'PASS'),
                        'reviewer': session('reviewer', 'PASS'), 'checks': [check], 'changed_paths': []}],
            'changed_paths': []}


def sample_task(mode='AUDIT_ONLY'):
    return {'schema_version': 2, 'task_id': 'NOURA-TEST-1', 'objective': 'Công việc kiểm thử',
            'criteria': [{'id': 'scope', 'description': 'Phạm vi'}],
            'status':'READY', 'mode_now':mode, 'risk_level':'LOW', 'owner_approved':True,
            'approval_note':'Synthetic test only', 'expected_branch':'feat/test',
            'expected_head':'a'*40, 'context_paths':['docs/a.md'], 'max_fix_rounds':1,
            'validation_profile':'trusted_local', 'round_timeout_seconds':1800,
            'allowed_paths':['docs/a.md'] if mode == 'IMPLEMENT' else [],
            'checks':[{'id':'fixed-check','argv':['git','diff','--check'],'timeout_seconds':60}]}


class ObserverTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        base = Path(temporary.name)
        self.repo, self.scoped, self.legacy = [base / name for name in ('repo', 'scoped', 'legacy')]
        for root in (self.repo, self.scoped, self.legacy):
            root.mkdir()
        self.board = {'schema_version': 1, 'project': 'NOURA', 'updated_on': '2026-11-28',
                      'deadline': '2027', 'scope_source': 'docs/scope.md', 'manager': 'Chat Codex',
                      'milestones': [], 'next_steps': [], 'attention': [], 'legacy_runs': []}
        self.board_file = write(self.repo / 'docs/AI_PROJECT_BOARD.json', self.board)
        self.app = server.Observer(self.repo, self.scoped, self.legacy)

    def http(self):
        instance = server.make_server(self.repo, self.scoped, self.legacy)
        self.addCleanup(instance.server_close)
        thread = Thread(target=instance.serve_forever, kwargs={'poll_interval': 0.05})
        thread.start()
        self.addCleanup(thread.join, 5)
        self.addCleanup(instance.shutdown)
        port = instance.server_port
        self.assertEqual(instance.server_address[0], '127.0.0.1')

        def request(path, method='GET', headers=None):
            connection = http.client.HTTPConnection('127.0.0.1', port, timeout=5)
            try:
                connection.request(method, path, headers=headers or {})
                response = connection.getresponse()
                return response.status, response.headers, response.read()
            finally:
                connection.close()

        return port, request

    def test_sources_merge_and_continuation(self):
        fallback = 'docs/ai/evidence/continued.json'
        self.board['legacy_runs'] = [{'run_id': 'old'}, {'run_id': 'continued', 'fallback': fallback},
                                     {'run_id': 'bad', 'fallback': 'docs/private.json'}]
        write(self.board_file, self.board)
        blocked = checkpoint('old')
        blocked['status'] = 'BLOCKED'
        write(self.legacy / 'old/checkpoint.json', blocked)
        write(self.scoped / 'old/checkpoint.json', checkpoint('old'))
        write(self.scoped / 'new/checkpoint.json', checkpoint('new'))
        write(self.legacy / 'unregistered/checkpoint.json', checkpoint('unregistered'))
        record = checkpoint('continued')
        record['continued_from'] = 'C:\\private\\old'
        retry = record['rounds'][0].copy()
        retry['round'] = 2
        record['rounds'][0]['reviewer'] = session('reviewer', 'NEEDS_FIX')
        record['rounds'].append(retry)
        write(self.repo / fallback, record)
        write(self.repo / 'docs/private.json', checkpoint('bad'))
        state = self.app.state()
        runs = {item['id']: item for item in state['runs']}
        self.assertEqual(set(runs), {'old', 'new', 'continued', 'bad'})
        self.assertEqual(runs['old']['status'], 'BLOCKED')
        self.assertEqual(runs['continued']['source'], 'fallback')
        self.assertTrue(runs['bad']['unavailable'])
        detail = self.app.run('continued', 'legacy', fallback)
        self.assertEqual(detail['continued_from'], 'old')
        self.assertEqual([r['round'] for r in detail['rounds']], [1, 2])
        self.assertEqual(detail['rounds'][0]['reviewer']['report']['status'], 'NEEDS_FIX')
        self.assertEqual(detail['rounds'][1]['reviewer']['report']['status'], 'PASS')
        self.assertIsNone(detail['status'])
        self.assertEqual(detail['recorded_status'], 'ACCEPTED')
        self.assertEqual(detail['initial_checks'], [{'id': 'fixed-check', 'exit_code': 0}])

    def test_registry_unavailable_and_case_aliases(self):
        self.board['legacy_runs'] = [{'run_id': 'Old'}]
        blocked = checkpoint('Old')
        blocked['status'] = 'BLOCKED'
        write(self.legacy / 'Old/checkpoint.json', blocked)
        write(self.scoped / 'old/checkpoint.json', checkpoint('old'))
        write(self.scoped / 'new/checkpoint.json', checkpoint('new'))
        write(self.scoped / 'new/task.snapshot.json', sample_task())
        self.board_file.write_text('{', encoding='utf-8')
        _, request = self.http()

        def state():
            code, _, body = request('/api/state')
            self.assertEqual(code, 200)
            return json.loads(body)

        # Fail safely both at startup and after a successful poll.
        for invalid in (None, {'legacy_runs': None}):
            with self.subTest(invalid=invalid):
                if invalid is not None:
                    write(self.board_file, self.board | invalid)
                snapshot = state()
                self.assertFalse(snapshot['registry_ready'])
                self.assertTrue(snapshot['warnings'])
                self.assertEqual(snapshot['runs'], [])
                for run_id in ('Old', 'old', 'new'):
                    self.assertEqual(request(f'/api/runs/{run_id}')[0], 503)
                write(self.board_file, self.board)
                runs = {item['id']: item['status'] for item in state()['runs']}
                self.assertEqual(runs, {'Old': 'BLOCKED', 'new': 'ACCEPTED'})
                code, _, body = request('/api/runs/Old')
                self.assertEqual(code, 200)
                self.assertEqual(json.loads(body)['status'], 'BLOCKED')
                self.assertEqual(request('/api/runs/old')[0], 404)
                self.assertEqual(request('/api/runs/new')[0], 200)

    def test_acceptance_requires_consistent_checks_and_criteria(self):
        run_id = 'audit'
        path = self.scoped / run_id / 'checkpoint.json'
        write(path.parent / 'task.snapshot.json', sample_task())
        cases = {
            'missing initial results': {'initial_checks': []},
            'wrong initial check': {'initial_checks': [{'id': 'other', 'exit_code': 0}]},
            'failed initial check': {'initial_checks': [{'id': 'fixed-check', 'exit_code': 1}]},
        }
        for label, override in cases.items():
            with self.subTest(label=label):
                write(path, checkpoint(run_id) | override)
                self.assertIsNone(self.app.run(run_id, 'scoped', None)['status'])
        record = checkpoint(run_id)
        record['mode'] = 'Implement'
        write(path.parent / 'task.snapshot.json', sample_task('IMPLEMENT'))
        proposal = record['rounds'][0]['developer']['report']
        proposal['status'] = 'READY_FOR_CHECKS'
        proposal['criteria'][0]['result'] = 'FAIL'
        write(path, record)
        result = self.app.run(run_id, 'scoped', None)
        self.assertIsNone(result['status'])
        self.assertEqual(result['rounds'][0]['developer']['report']['criteria'][0]['result'], 'FAIL')
        proposal['criteria'][0]['result'] = 'UNVERIFIED'
        write(path, record)
        self.assertEqual(self.app.run(run_id, 'scoped', None)['status'], 'ACCEPTED')
        proposal['criteria'][0]['id'] = 'different'
        write(path, record)
        self.assertIsNone(self.app.run(run_id, 'scoped', None)['status'])

    def test_task_redaction_and_preservation(self):
        directory = self.scoped / 'normal'
        record = checkpoint('normal')
        record['mode'] = 'Implement'
        record['rounds'][0]['developer']['report']['status'] = 'READY_FOR_CHECKS'
        record['rounds'][0]['developer']['report']['edits'] = [
            {'path':'docs/a.md','before_sha256':'MISSING','content':'PRIVATE-SOURCE'}]
        checkpoint_file = write(directory / 'checkpoint.json', record)
        packet = sample_task('IMPLEMENT') | {'schema_version': 2, 'task_id': 'NOURA-TEST-1', 'objective': 'Phạm vi token=fake-token',
                  'criteria': [{'id': 'scope', 'description': 'Mô tả'}], 'allowed_paths': ['docs/a.md'],
                  'checks': [{'id': 'fixed-check', 'argv': ['git','diff','--check'], 'timeout_seconds':60}]}
        task_file = write(directory / 'task.raw.json', packet)
        (directory / 'round-1-developer.prompt.txt').write_text('PRIVATE-PROMPT')
        before = {path: path.read_bytes() for path in (checkpoint_file, task_file)}
        result = self.app.run('normal', 'scoped', None)
        self.assertEqual(result['status'], 'ACCEPTED')
        self.assertEqual(result['task']['check_ids'], ['fixed-check'])
        self.assertEqual(result['rounds'][0]['developer']['report']['status'], 'READY_FOR_CHECKS')
        exported = json.dumps(result)
        for value in ('fake-', 'fake password', 'sb_secret_', 'eyJaa', 'PRIVATE-', 'stdout_tail', 'edits'):
            self.assertNotIn(value, exported)
        self.assertEqual(before, {path: path.read_bytes() for path in before})
        record['rounds'][0].pop('reviewer')
        write(checkpoint_file, record)
        self.assertIsNone(self.app.run('normal', 'scoped', None)['status'])

    def test_scoped_missing_task_rejected_and_archive_verdict_is_unverified(self):
        record = checkpoint('missing-task')
        cp = write(self.scoped / 'missing-task/checkpoint.json', record)
        self.assertIsNone(self.app.run('missing-task', 'scoped', None)['status'])
        write(cp.parent / 'task.snapshot.json', sample_task())
        self.assertEqual(self.app.run('missing-task', 'scoped', None)['status'], 'ACCEPTED')
        record['rounds'][0]['developer']['report']['status'] = 'READY_FOR_CHECKS'
        write(cp, record)
        self.assertIsNone(self.app.run('missing-task', 'scoped', None)['status'])
        record['rounds'][0]['developer']['report']['status'] = 'PASS'
        fallback = 'docs/ai/evidence/archive.json'
        write(self.repo / fallback, record)
        archived = self.app.run('missing-task', 'legacy', fallback)
        self.assertIsNone(archived['status'])
        self.assertEqual(archived['recorded_status'], 'ACCEPTED')
        self.assertEqual(archived['source'], 'fallback')
        self.assertIsNone(archived['task'])
        self.assertTrue(archived['warnings'])

    def test_bearer_variants_and_block_reason_are_safe_in_http(self):
        record = checkpoint('redaction')
        record.update(status='BLOCKED', reason='token=Bearer SECRET_REASON')
        variants = ['Bearer "SECRET_DOUBLE"', "Bearer 'SECRET_SINGLE'",
                    'Bearer `SECRET_BACKTICK`', 'token=Bearer SECRET_ASSIGN',
                    'token="Bearer SECRET_QUOTED"', 'Authorization: Bearer SECRET_HEADER']
        record['rounds'][0]['developer']['report']['findings'] = variants
        write(self.scoped / 'redaction/checkpoint.json', record)
        _, request = self.http()
        for route in ('/api/state', '/api/runs/redaction'):
            code, _, body = request(route)
            self.assertEqual(code, 200)
            decoded = json.loads(body)
            self.assertNotIn('SECRET_', json.dumps(decoded))
        detail = json.loads(request('/api/runs/redaction')[2])
        self.assertTrue(detail['reason'])
        self.assertIn('[', detail['reason'])
        self.assertEqual(detail['phase'], 'finished')

    def test_partial_packets_and_checkpoint_mode_mismatch_do_not_restore_acceptance(self):
        for source, root in [('scoped', self.scoped), ('legacy', self.legacy)]:
            with self.subTest(source=source):
                cp = write(root / 'packet/checkpoint.json', checkpoint('packet'))
                packet_path = cp.parent / 'task.snapshot.json'
                complete = sample_task()
                for key in complete:
                    partial = complete.copy()
                    del partial[key]
                    write(packet_path, partial)
                    self.assertIsNone(self.app.run('packet', source, None)['status'], key)
                partial_check = complete.copy()
                partial_check['checks'] = [{'id':'fixed-check'}]
                write(packet_path, partial_check)
                self.assertIsNone(self.app.run('packet', source, None)['status'])
                write(packet_path, complete)
                self.assertEqual(self.app.run('packet', source, None)['status'], 'ACCEPTED')
                for contexts in (['docs/a.md','docs/a.md'], ['docs/a.md','DOCS/A.MD']):
                    write(packet_path, complete | {'context_paths':contexts})
                    self.assertIsNone(self.app.run('packet', source, None)['status'])
                for path in ('../outside.md','C:/outside.md','/outside.md','docs\\a.md','CON.md','config/dev.json'):
                    write(packet_path, complete | {'context_paths':[path]})
                    self.assertIsNone(self.app.run('packet', source, None)['status'])
                write(packet_path, complete)
                mismatch = checkpoint('packet')
                mismatch.update(mode='Implement', initial_checks=[])
                mismatch['rounds'][0]['developer']['report']['status'] = 'READY_FOR_CHECKS'
                write(cp, mismatch)
                self.assertIsNone(self.app.run('packet', source, None)['status'])
                write(packet_path, sample_task('IMPLEMENT'))
                self.assertEqual(self.app.run('packet', source, None)['status'], 'ACCEPTED')

    def test_frontend_retry_phase_matches_real_runner_and_does_not_claim_liveness(self):
        node = shutil.which('node')
        if not node:
            self.skipTest('Node unavailable; browser QA required')
        source = (MODULE.parent / 'web/dashboard.js').read_text(encoding='utf-8')
        function = re.search(r'function workflowState\(run\) \{[\s\S]*?\n\}', source).group()
        view_function = re.search(r'function latestTaskView\(run\) \{[\s\S]*?\n\}', source).group()
        picker_function = re.search(r'function pickerView\(runs, selected, registryReady, connectionError\) \{[\s\S]*?\n\}', source).group()
        script = function + '\n' + view_function + '\n' + picker_function + '''
const assert = require('node:assert/strict');
for (const [phase, step] of [['round-2-developer',1],['round-2-checks',2],['round-2-reviewer',3]]) {
  const state = workflowState({status:'NEEDS_FIX',phase});
  assert.equal(state.step,step);
  assert.equal(state.retry,true);
  assert.equal(state.stopped,false);
  assert.equal(state.ended,false);
  assert.equal('alive' in state,false);
}
assert.equal(workflowState({status:'NEEDS_FIX',phase:'finished'}).stopped,true);
assert.equal(workflowState({status:'NEEDS_FIX',phase:'initial-checks-failed'}).stopped,true);
assert.equal(workflowState({status:'BLOCKED',phase:'round-2-developer'}).stopped,true);
assert.equal(workflowState({status:'IN_PROGRESS',phase:'initial-host-checks'}).step,2);
assert.equal(workflowState({status:'ACCEPTED',phase:'finished'}).step,4);
assert.equal(workflowState({status:null,phase:'finished'}).step,-1);
const base = {id:'run',task_id:'TASK',status:'IN_PROGRESS',phase:'round-1-developer',source:'scoped',warnings:[]};
assert.deepEqual(latestTaskView({...base,age_seconds:1}),latestTaskView({...base,age_seconds:10}));
assert.notDeepEqual(latestTaskView(base),latestTaskView({...base,phase:'round-1-reviewer'}));
const selected = 'private-old-run';
const normal = [{id:selected,task_id:'TASK'}];
const brokenPicker = pickerView([],selected,false,false);
assert.equal(brokenPicker.disabled,true);
assert.equal(JSON.stringify(brokenPicker).includes(selected),false);
assert.equal(pickerView(normal,selected,true,true).disabled,true);
assert.equal(pickerView(normal,selected,true,false).value,selected);
assert.equal(pickerView(normal,selected,true,false).disabled,false);
'''
        outcome = subprocess.run([node, '-e', script], capture_output=True, text=True, timeout=15)
        self.assertEqual(outcome.returncode, 0, outcome.stderr)

    def test_recorded_check_commands_match_packet_without_exposing_commands(self):
        for mode in ('Audit', 'Implement'):
            packet = sample_task('AUDIT_ONLY' if mode == 'Audit' else 'IMPLEMENT')
            directory = self.scoped / mode
            write(directory / 'task.snapshot.json', packet)
            record = checkpoint(mode)
            record['mode'] = mode
            cp = write(directory / 'checkpoint.json', record)
            self.assertEqual(self.app.run(mode, 'scoped', None)['status'], 'ACCEPTED')

            for group in ([record['rounds'][0]['checks'], record['initial_checks']]
                          if mode == 'Audit' else [record['rounds'][0]['checks']]):
                original = group[0]['argv']
                group[0]['argv'] = ['git', 'status']
                write(cp, record)
                detail = self.app.run(mode, 'scoped', None)
                self.assertIsNone(detail['status'])
                self.assertNotIn('argv', json.dumps(detail))
                self.assertNotIn('_commands', json.dumps(detail))
                group[0]['argv'] = original
            record['rounds'][0]['checks'][0]['id'] = ['bad-id']
            write(cp, record)
            self.assertIsNone(self.app.run(mode, 'scoped', None)['status'])
            record['rounds'][0]['checks'][0]['id'] = 'fixed-check'
            write(cp, record)
            self.assertEqual(self.app.run(mode, 'scoped', None)['status'], 'ACCEPTED')

    def test_saved_base_and_approval_metadata_cannot_contradict_acceptance(self):
        directory = self.scoped / 'binding'
        write(directory / 'checkpoint.json', checkpoint('binding'))
        packet_path = directory / 'task.snapshot.json'
        for override in ({'expected_head':'b'*40}, {'expected_branch':'feat/other'},
                         {'owner_approved':False}, {'status':'BLOCKED'}):
            write(packet_path, sample_task() | override)
            detail = self.app.run('binding', 'scoped', None)
            self.assertIsNone(detail['status'], override)
            self.assertNotIn('_receipt', json.dumps(detail))
        write(packet_path, sample_task())
        self.assertEqual(self.app.run('binding', 'scoped', None)['status'], 'ACCEPTED')

    def test_invalid_catalog_cannot_restore_accepted_detail_until_next_valid_poll(self):
        node = shutil.which('node')
        if not node:
            self.skipTest('Node unavailable; browser QA required')
        source = (MODULE.parent / 'web/dashboard.js').read_text(encoding='utf-8')
        refresh = re.search(r'async function refresh\(\) \{[\s\S]*?\n\}', source).group()
        invalidate = re.search(r'function invalidateDetail\(messages\) \{[\s\S]*?\n\}', source).group()
        script = '''
const assert = require('node:assert/strict');
let refreshing=false, selected='selected-run', state=null;
let detail={id:selected,status:'ACCEPTED',source:'scoped'}, connectionError=false;
let selectionPending=false, detailError='';
const elements=new Map(), calls=[], views=[];
const byId=id=>{if(!elements.has(id)) elements.set(id,{});return elements.get(id)};
const renderState=()=>{};
const renderDetail=()=>views.push({detail,detailError});
let valid=false, listed=true;
const get=async path=>{
  calls.push(path);
  if(path==='/api/state') return {ok:true,data:valid
    ? {registry_ready:true,runs:listed?[{id:selected,status:'ACCEPTED',source:'scoped'}]:[],warnings:[]}
    : {registry_ready:false,runs:[],warnings:['registry invalid']}};
  return {ok:true,data:{id:selected,status:'ACCEPTED',source:'scoped'}};
};
''' + invalidate + '\n' + refresh + '''
(async()=>{
  await refresh();
  assert.deepEqual(calls,['/api/state']);
  assert.equal(detail,null);
  assert.equal(selected,'selected-run');
  assert.ok(detailError.includes('registry invalid'));
  assert.equal(refreshing,false);
  assert.ok(views.every(view=>view.detail===null));
  valid=true;
  calls.length=0;
  await refresh();
  assert.deepEqual(calls,['/api/state','/api/runs/selected-run']);
  assert.equal(detail.status,'ACCEPTED');
  assert.equal(detailError,'');
  assert.equal(selected,'selected-run');
  listed=false;
  calls.length=0;
  views.length=0;
  await refresh();
  assert.deepEqual(calls,['/api/state','/api/runs/selected-run']);
  assert.equal(views[0].detail,null);
  assert.equal(detail.status,'ACCEPTED');
  assert.equal(selected,'selected-run');
})().catch(error=>{console.error(error);process.exitCode=1});
'''
        outcome = subprocess.run([node, '-e', script], capture_output=True, text=True, timeout=15)
        self.assertEqual(outcome.returncode, 0, outcome.stderr)

    def test_impossible_round_histories_do_not_restore_acceptance(self):
        directory = self.scoped / 'history'
        cp = directory / 'checkpoint.json'
        task_path = write(directory / 'task.snapshot.json', sample_task())
        record = checkpoint('history')
        second = copy.deepcopy(record['rounds'][0])
        second['round'] = 2
        for role in ('developer','reviewer'):
            second[role]['thread_id'] += '-2'
        record['rounds'].append(second)
        record['rounds'][0]['reviewer']['report']['status'] = 'BLOCKED'
        write(cp, record)
        self.assertIsNone(self.app.run('history','scoped',None)['status'])
        record['mode'] = 'Implement'
        write(task_path, sample_task('IMPLEMENT'))
        write(cp, record)
        self.assertIsNone(self.app.run('history','scoped',None)['status'])
        record['rounds'][0]['reviewer']['report']['status'] = 'PASS'
        write(cp, record)
        self.assertIsNone(self.app.run('history','scoped',None)['status'])
        record['rounds'][0]['reviewer']['report']['status'] = 'NEEDS_FIX'
        write(cp, record)
        self.assertEqual(self.app.run('history','scoped',None)['status'],'ACCEPTED')
        write(task_path, sample_task('IMPLEMENT') | {'max_fix_rounds':0})
        self.assertIsNone(self.app.run('history','scoped',None)['status'])
        write(task_path, sample_task('IMPLEMENT'))
        record['rounds'][0]['checks'] = []
        write(cp, record)
        self.assertIsNone(self.app.run('history','scoped',None)['status'])
        record = checkpoint('history')
        record['rounds'][0]['round'] = 2
        write(cp, record)
        write(task_path, sample_task())
        self.assertIsNone(self.app.run('history','scoped',None)['status'])

    def test_archive_audit_commands_cannot_contradict_each_other(self):
        fallback = 'docs/ai/evidence/archive-checks.json'
        record = checkpoint('archive-checks')
        path = write(self.repo / fallback, record)
        archived = self.app.run('archive-checks','legacy',fallback)
        self.assertIsNone(archived['status'])
        self.assertEqual(archived['recorded_status'],'ACCEPTED')
        record['initial_checks'][0]['argv'] = ['git','status']
        write(path, record)
        self.assertIsNone(self.app.run('archive-checks','legacy',fallback)['status'])
        record['initial_checks'][0]['argv'] = ['git','diff','--check']
        write(path, record)
        archived = self.app.run('archive-checks','legacy',fallback)
        self.assertIsNone(archived['status'])
        self.assertEqual(archived['recorded_status'],'ACCEPTED')
        for bad_args in (None, 'not-an-array', [7], []):
            record['initial_checks'][0]['argv'] = bad_args
            write(path, record)
            archived = self.app.run('archive-checks','legacy',fallback)
            self.assertIsNone(archived['status'])
            self.assertEqual(archived['recorded_status'],'ACCEPTED')
            self.assertTrue(any('Metadata' in message for message in archived['warnings']))
        self.board['legacy_runs'] = [{'run_id':'archive-checks','fallback':fallback}]
        write(self.board_file,self.board)
        _, request = self.http()
        code, _, body = request('/api/runs/archive-checks')
        self.assertEqual(code,200)
        response = json.loads(body)
        self.assertIsNone(response['status'])
        self.assertEqual(response['recorded_status'],'ACCEPTED')
        self.assertNotIn('argv',json.dumps(response))

    def test_round_binding_cannot_contradict_checkpoint(self):
        directory = self.scoped / 'round-binding'
        write(directory / 'task.snapshot.json', sample_task())
        record = checkpoint('round-binding')
        record['task_hash'] = 'a'*64
        record['rounds'][0]['task_hash'] = 'b'*64
        cp = write(directory / 'checkpoint.json',record)
        self.assertIsNone(self.app.run('round-binding','scoped',None)['status'])
        record['rounds'][0]['task_hash'] = record['task_hash']
        record['rounds'][0]['baseline'] = record['baseline'] | {'head':'b'*40}
        write(cp,record)
        self.assertIsNone(self.app.run('round-binding','scoped',None)['status'])
        record['rounds'][0]['baseline'] = record['baseline'].copy()
        write(cp,record)
        self.assertEqual(self.app.run('round-binding','scoped',None)['status'],'ACCEPTED')

    def test_saved_packets_and_raw_digest_bind_to_displayed_task(self):
        directory = self.scoped / 'saved-packets'
        packet = sample_task()
        raw = write(directory / 'task.raw.json',packet)
        snapshot = write(directory / 'task.snapshot.json',packet)
        record = checkpoint('saved-packets')
        record['task_hash'] = hashlib.sha256(raw.read_bytes()).hexdigest()
        cp = write(directory / 'checkpoint.json',record)
        self.assertEqual(self.app.run('saved-packets','scoped',None)['status'],'ACCEPTED')
        write(snapshot,packet | {'objective':'Khác mục tiêu nhưng cùng ID'})
        detail = self.app.run('saved-packets','scoped',None)
        self.assertIsNone(detail['status'])
        self.assertIsNone(detail['task'])
        write(snapshot,packet)
        record['task_hash'] = 'b'*64
        write(cp,record)
        self.assertIsNone(self.app.run('saved-packets','scoped',None)['status'])
        record['task_hash'] = hashlib.sha256(raw.read_bytes()).hexdigest()
        write(cp,record)
        detail = self.app.run('saved-packets','scoped',None)
        self.assertEqual(detail['status'],'ACCEPTED')
        self.assertNotIn('_raw_digest',json.dumps(detail))

    def test_initial_audit_checks_follow_frozen_command_order(self):
        directory = self.scoped / 'check-order'
        packet = sample_task()
        packet['checks'].append({'id':'second-check','argv':['git','diff','--check','HEAD'],'timeout_seconds':60})
        write(directory / 'task.snapshot.json', packet)
        record = checkpoint('check-order')
        second = {'id':'second-check','argv':['git','diff','--check','HEAD'],'exit_code':0}
        record['initial_checks'].append(second.copy())
        record['rounds'][0]['checks'].append(second.copy())
        cp = write(directory / 'checkpoint.json', record)
        self.assertEqual(self.app.run('check-order','scoped',None)['status'],'ACCEPTED')
        record['initial_checks'].reverse()
        write(cp, record)
        self.assertIsNone(self.app.run('check-order','scoped',None)['status'])
        record['initial_checks'].reverse()
        write(cp, record)
        self.assertEqual(self.app.run('check-order','scoped',None)['status'],'ACCEPTED')

    def test_audit_changes_at_either_level_are_not_accepted(self):
        for source, root in [('scoped', self.scoped), ('legacy', self.legacy)]:
            cp = root / 'audit-change/checkpoint.json'
            write(cp.parent / 'task.snapshot.json', sample_task())
            for location in ('checkpoint','round'):
                record = checkpoint('audit-change')
                if location == 'checkpoint':
                    record['changed_paths'] = ['docs/a.md']
                else:
                    record['rounds'][0]['changed_paths'] = ['docs/a.md']
                write(cp, record)
                self.assertIsNone(self.app.run('audit-change', source, None)['status'])
            write(cp, checkpoint('audit-change'))
            self.assertEqual(self.app.run('audit-change', source, None)['status'], 'ACCEPTED')

    def test_shared_protocol_validation_never_runs_controller_actions(self):
        cp = write(self.scoped / 'observer/checkpoint.json', checkpoint('observer'))
        task = write(cp.parent / 'task.snapshot.json', sample_task())
        before = [cp.read_bytes(), task.read_bytes()]
        with patch.object(server.PROTOCOL, 'execute', side_effect=AssertionError('execute forbidden')), \
             patch.object(server.PROTOCOL, 'run_process', side_effect=AssertionError('process forbidden')), \
             patch.object(server.PROTOCOL, 'git', side_effect=AssertionError('git forbidden')):
            detail = self.app.run('observer', 'scoped', None)
            self.assertEqual(detail['status'], 'ACCEPTED')
        self.assertEqual(before, [cp.read_bytes(), task.read_bytes()])

    def test_partial_invalid_and_recovery(self):
        directory = self.scoped / 'broken'
        directory.mkdir()
        write(directory / 'task.snapshot.json', sample_task())
        path = directory / 'checkpoint.json'
        for data in (None, b'{', b'[]', b' ' * (server.LIMIT + 1)):
            with self.subTest(size=None if data is None else len(data)):
                if data is not None:
                    path.write_bytes(data)
                result = self.app.run('broken', 'scoped', None)
                self.assertTrue(result['unavailable'])
                self.assertTrue(result['warnings'])
        record = checkpoint('broken')
        record['rounds'][0]['checks'][0]['exit_code'] = False
        write(path, record)
        self.assertIsNone(self.app.run('broken', 'scoped', None)['status'])
        record = checkpoint('broken')
        record['rounds'][0]['reviewer']['report']['status'] = ['PASS']
        write(path, record)
        self.assertIsNone(self.app.run('broken', 'scoped', None)['status'])
        write(path, checkpoint('broken'))
        self.assertEqual(self.app.run('broken', 'scoped', None)['status'], 'ACCEPTED')
        self.scoped.rename(self.scoped.with_name('moved'))
        self.assertTrue(any('Thư mục NOURA' in item for item in self.app.state()['warnings']))
        self.board_file.unlink()
        state = self.app.state()
        self.assertIsNone(state['board'])
        self.assertFalse(state['registry_ready'])
        self.assertTrue(any('Bảng dự án' in item for item in state['warnings']))

    def test_activity_uses_only_known_metadata(self):
        record = checkpoint('stale')
        record.update(status='IN_PROGRESS', phase='developer', rounds=[], initial_checks=[])
        path = write(self.scoped / 'stale/checkpoint.json', record)
        old = time.time() - 500
        os.utime(path, (old, old))
        (path.parent / 'private.log').write_text('PRIVATE-PROMPT')
        stale = self.app.run('stale', 'scoped', None)
        self.assertEqual(stale['status'], 'IN_PROGRESS')
        self.assertGreater(stale['age_seconds'], 120)
        self.assertNotIn('alive', stale)
        (path.parent / 'round-1-check-0.stdout.txt').write_text('PRIVATE-OUTPUT')
        fresh = self.app.run('stale', 'scoped', None)
        self.assertLess(fresh['age_seconds'], 120)
        self.assertNotIn('PRIVATE-', json.dumps(fresh))

    def test_confined_paths(self):
        outside = write(self.legacy / 'outside/checkpoint.json', checkpoint('escape'))
        (self.scoped / 'file').write_text('not a directory')
        self.assertEqual(self.app.state()['runs'], [])
        self.assertTrue(self.app.state()['warnings'])
        for path in (outside, '../legacy/outside'):
            with self.assertRaises(ValueError):
                server.confined(self.scoped, path)
        shared = server.Observer(self.repo, self.legacy, self.legacy).state()
        self.assertEqual(shared['runs'], [])
        self.assertTrue(shared['warnings'])

    def test_symlink_escapes(self):
        outside = write(self.legacy / 'outside/checkpoint.json', checkpoint('escape'))
        try:
            (self.scoped / 'escape').symlink_to(outside.parent, target_is_directory=True)
        except (OSError, NotImplementedError):
            self.skipTest('Directory symlinks unavailable')
        self.assertEqual(self.app.state()['runs'], [])
        self.assertTrue(self.app.run('escape', 'scoped', None)['unavailable'])
        safe = self.scoped / 'safe'
        safe.mkdir()
        (safe / 'checkpoint.json').symlink_to(outside)
        self.assertTrue(self.app.run('safe', 'scoped', None)['unavailable'])

    def test_http_observer(self):
        checkpoint_file = write(self.scoped / 'visible/checkpoint.json', checkpoint('visible'))
        port, request = self.http()
        for route in ('/', '/dashboard.css', '/dashboard.js', '/api/state', '/api/runs/visible'):
            status, headers, _ = request(route)
            self.assertEqual(status, 200, route)
            self.assertEqual(headers['Cache-Control'], 'no-store')
            self.assertEqual(headers['X-Content-Type-Options'], 'nosniff')
            self.assertIn("frame-ancestors 'none'", headers['Content-Security-Policy'])
            self.assertIsNone(headers.get('Access-Control-Allow-Origin'))
        html = request('/')[2]
        js = request('/dashboard.js')[2]
        self.assertIn(b'lang="vi"', html)
        self.assertIn(b'src="/dashboard.js"', html)
        self.assertIn(b'setInterval(refresh, 3000)', js)
        self.assertIn(b'textContent', js)
        self.assertNotIn(b'innerHTML', js)
        refresh = js[js.index(b'async function refresh()'):]
        self.assertLess(refresh.index(b'invalidateDetail(state.registry_ready'), refresh.index(b'await get(`/api/runs/'))
        for route in ('/api/runs/../visible', '/api/runs/%2e%2e', '/api/runs/C:/visible',
                      '//api/runs/visible', '/server.py', '/api/runs/visible/checkpoint.json', '/favicon.ico'):
            self.assertEqual(request(route)[0], 404, route)
        for headers in ({'Host': f'example.com:{port}'}, {'Host': '127.0.0.1'},
                        {'Origin': 'https://example.com'}, {'Sec-Fetch-Site': 'cross-site'}):
            self.assertEqual(request('/api/state', headers=headers)[0], 403)
        self.assertEqual(request('/api/state', headers={'Origin': f'http://127.0.0.1:{port}'})[0], 200)
        self.assertEqual(request('/api/runs/visible', 'POST')[0], 405)
        self.assertEqual(request('/', 'HEAD')[2], b'')
        checkpoint_file.write_text('{', encoding='utf-8')
        self.assertEqual(request('/api/runs/visible')[0], 503)
        self.assertIsNone(json.loads(request('/api/state')[2])['runs'][0]['status'])
        write(checkpoint_file, checkpoint('visible'))
        self.assertEqual(request('/api/runs/visible')[0], 200)


if __name__ == '__main__':
    unittest.main()
