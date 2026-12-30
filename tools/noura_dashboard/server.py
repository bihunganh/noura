"""Read-only loopback observer for NOURA workflow records."""

import argparse
import hashlib
import importlib.util
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from itertools import islice
import json
import os
from pathlib import Path
import re
import stat
import time


WEB = Path(__file__).resolve().parent / 'web'
_protocol_spec = importlib.util.spec_from_file_location(
    '_noura_dashboard_protocol', Path(__file__).resolve().parents[1] / 'noura_ai' / 'runner.py')
PROTOCOL = importlib.util.module_from_spec(_protocol_spec)
_protocol_spec.loader.exec_module(PROTOCOL)
ID = re.compile(r'[A-Za-z0-9_-]{1,100}')
FALLBACK = re.compile(r'docs/ai/evidence/[A-Za-z0-9_-]{1,100}\.json')
LOG = re.compile(r'(?:events\.jsonl|(?:round-\d+-)?(?:developer|reviewer)(?:[.-](?:events|stdout|stderr))?\.(?:jsonl|txt)|round-\d+-check-\d+\.(?:stdout|stderr)\.txt)')
SECRET = re.compile(
    r'''sb_secret_[\w.-]+|\beyJ[\w-]+\.[\w-]+\.[\w-]+|\bBearer\s+[^\s,;"'`]+|'''
    r'''\b(?:[\w-]*[_-])?(?:password|passwd|token|api[_-]?key|secret)["']?\s*[:=]\s*(?:"[^"\r\n]*"|'[^'\r\n]*'|`[^`\r\n]*`|[^\s,;]+)''',
    re.IGNORECASE,
)
BEARER = re.compile(r'''\bBearer\s+(?:"[^"\r\n]*"|'[^'\r\n]*'|`[^`\r\n]*`|[^\s,;"'`]+)''', re.IGNORECASE)
LIMIT = 2 * 1024 * 1024
MAX_RUNS = 100
MAX_SCAN = 5000
CSP = "default-src 'none'; script-src 'self'; style-src 'self'; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'"
ASSETS = {'/': ('index.html', 'text/html'), '/dashboard.css': ('dashboard.css', 'text/css'), '/dashboard.js': ('dashboard.js', 'text/javascript')}
READ_ERRORS = (OSError, ValueError, RuntimeError)


def confined(root, relative):
    part = Path(relative)
    if part.anchor or '..' in part.parts:
        raise ValueError('Đường dẫn nguồn không hợp lệ.')
    candidate = root / part
    resolved = candidate.resolve(strict=True)
    if not resolved.is_relative_to(root) or resolved != candidate:
        raise ValueError('Đường dẫn chuyển hướng hoặc nằm ngoài nguồn cho phép.')
    return resolved


def regular(path):
    metadata = path.stat()
    if not stat.S_ISREG(metadata.st_mode):
        raise ValueError('Nguồn không phải tệp thường.')
    return metadata


def bounded_read(path):
    if regular(path).st_size > LIMIT:
        raise ValueError('Tệp vượt giới hạn 2 MiB.')
    with path.open('rb') as stream:
        data = stream.read(LIMIT + 1)
    if len(data) > LIMIT:
        raise ValueError('Tệp vượt giới hạn 2 MiB.')
    return data


def object_fields(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError('JSON có trường trùng tên.')
        result[key] = value
    return result


def invalid_constant(_):
    raise ValueError('JSON có giá trị số không hợp lệ.')


def decode_object(raw):
    return mapping(json.loads(raw.decode('utf-8-sig'), object_pairs_hook=object_fields,
                              parse_constant=invalid_constant))


def load(path):
    return decode_object(bounded_read(path))


def mapping(value):
    if not isinstance(value, dict):
        raise ValueError('Cần một đối tượng JSON.')
    return value


def sequence(value, limit=100):
    if not isinstance(value, list) or len(value) > limit:
        raise ValueError('Danh sách sai kiểu hoặc vượt giới hạn hiển thị.')
    return value


def text(value, limit=4000):
    if not isinstance(value, str):
        raise ValueError('Trường văn bản sai kiểu.')
    clean = SECRET.sub('[đã che]', BEARER.sub('[REDACTED]', value)).encode('utf-8', 'replace').decode('utf-8')
    return clean if len(clean) <= limit else clean[:limit] + '…'


def token(value):
    if not isinstance(value, str) or not ID.fullmatch(value):
        raise ValueError('Mã định danh không hợp lệ.')
    return text(value, 100)


def basename(value):
    if not isinstance(value, str):
        raise ValueError('Định danh nguồn tiếp nối sai kiểu.')
    return value.replace('\\', '/').rstrip('/').rsplit('/', 1)[-1]


def choice(value, allowed):
    if not isinstance(value, str) or value not in allowed:
        raise ValueError('Giá trị trạng thái không hợp lệ.')
    return value


def version(record, expected):
    if type(record.get('schema_version')) is not int or record['schema_version'] != expected:
        raise ValueError('Phiên bản dữ liệu không hợp lệ.')


def warning(label, error):
    if isinstance(error, FileNotFoundError):
        reason = 'Không tìm thấy nguồn.'
    elif isinstance(error, (json.JSONDecodeError, UnicodeError, RecursionError)):
        reason = 'JSON chưa hoàn chỉnh hoặc không hợp lệ.'
    elif isinstance(error, ValueError):
        reason = text(str(error), 200)
    else:
        reason = 'Không thể đọc nguồn.'
    return f'{label} · {reason}'


def texts(values):
    return [text(value) for value in sequence(values)]


def unique_ids(ids):
    if len(set(ids)) != len(ids):
        raise ValueError('Danh sách có mã định danh trùng.')
    return ids


def check_results(values):
    checks = []
    for item in sequence(values):
        item = mapping(item)
        code = item.get('exit_code')
        if type(code) is not int or not -(2**31) <= code < 2**32:
            raise ValueError('Mã thoát kiểm tra không hợp lệ.')
        checks.append({'id': token(item.get('id')), 'exit_code': code})
    unique_ids([item['id'] for item in checks])
    return checks


def task_packet(record, task_id):
    try:
        PROTOCOL.validate_task(record)
    except PROTOCOL.Blocked as error:
        raise ValueError('Gói công việc không đúng giao thức workflow.') from error
    version(record, 2)
    required = {'schema_version', 'task_id', 'status', 'mode_now', 'risk_level',
                'owner_approved', 'approval_note', 'expected_branch', 'expected_head',
                'objective', 'allowed_paths', 'context_paths', 'criteria', 'checks',
                'max_fix_rounds', 'validation_profile', 'round_timeout_seconds'}
    if not required.issubset(record):
        raise ValueError('Gói công việc thiếu trường bắt buộc.')
    mode = choice(record['mode_now'], ('IMPLEMENT', 'AUDIT_ONLY'))
    choice(record['status'], ('READY', 'IN_PROGRESS', 'OWNER_REVIEW', 'ACCEPTED', 'BLOCKED'))
    choice(record['risk_level'], ('LOW', 'MEDIUM', 'HIGH'))
    if type(record['owner_approved']) is not bool or record['validation_profile'] != 'trusted_local':
        raise ValueError('Metadata phê duyệt hoặc chế độ kiểm tra không hợp lệ.')
    for key, low, high in (('max_fix_rounds', 0, 2), ('round_timeout_seconds', 30, 7200)):
        if type(record[key]) is not int or not low <= record[key] <= high:
            raise ValueError('Giới hạn công việc không hợp lệ.')
    for key in ('approval_note', 'objective'):
        if not text(record[key]).strip():
            raise ValueError('Thiếu mô tả công việc hoặc căn cứ phê duyệt.')
    branch, head = record['expected_branch'], record['expected_head']
    if branch is not None and not text(branch).strip():
        raise ValueError('Nhánh công việc không hợp lệ.')
    if head is not None and (not isinstance(head, str) or not re.fullmatch(r'[a-f0-9]{40}', head)):
        raise ValueError('Phiên bản nguồn của công việc không hợp lệ.')
    contexts = texts(record['context_paths'])
    allowed_paths = texts(record['allowed_paths'])
    if not contexts or any(not path.strip() for path in contexts + allowed_paths):
        raise ValueError('Phạm vi công việc chưa đầy đủ.')
    if len({path.lower() for path in contexts}) != len(contexts):
        raise ValueError('Phạm vi nguồn có đường dẫn trùng lặp.')
    if mode == 'IMPLEMENT' and (not allowed_paths or not branch or not head):
        raise ValueError('Gói triển khai thiếu phạm vi hoặc phiên bản nguồn.')
    if mode == 'AUDIT_ONLY' and allowed_paths:
        raise ValueError('Gói audit cấp quyền ghi không hợp lệ.')
    if token(record.get('task_id')) != task_id:
        raise ValueError('Gói công việc thuộc task khác.')
    criteria = [{'id': token(item.get('id')), 'description': text(item.get('description'))}
                for item in map(mapping, sequence(record.get('criteria')))]
    unique_ids([item['id'] for item in criteria])
    if not criteria or any(not item['description'].strip() for item in criteria):
        raise ValueError('Thiếu tiêu chí công việc.')
    checks = sequence(record['checks'])
    if not checks:
        raise ValueError('Thiếu kiểm tra công việc.')
    for item in map(mapping, checks):
        argv = texts(item.get('argv'))
        timeout = item.get('timeout_seconds')
        if not argv or any(not argument.strip() for argument in argv) or type(timeout) is not int or not 1 <= timeout <= 1800:
            raise ValueError('Định nghĩa phép kiểm tra chưa đầy đủ.')
    check_ids = unique_ids([token(item.get('id')) for item in checks])
    return {
        'task_id': task_id,
        'mode': 'Implement' if mode == 'IMPLEMENT' else 'Audit',
        '_commands': dict(zip(check_ids, [item['argv'] for item in checks])),
        '_contexts': contexts,
        '_raw': record,
        '_receipt': {'expected_head': head, 'expected_branch': branch,
                     'approved': record['owner_approved'], 'status': record['status'],
                     'risk': record['risk_level']},
        'objective': text(record.get('objective'), 12000),
        'criteria': criteria,
        'allowed_paths': texts(record.get('allowed_paths')),
        'check_ids': check_ids,
    }


def read_task(directory, task_id, warnings):
    for filename in ('task.snapshot.json', 'task.raw.json'):
        try:
            content = bounded_read(confined(directory, filename))
            record = decode_object(content)
            packet = task_packet(record, task_id)
            if filename == 'task.raw.json':
                raw_content = content
            else:
                try:
                    raw_content = bounded_read(confined(directory, 'task.raw.json'))
                except FileNotFoundError:
                    raw_content = None
            if raw_content is not None and (
                json.dumps(record, sort_keys=True) != json.dumps(decode_object(raw_content), sort_keys=True)
            ):
                raise ValueError('Phiếu công việc và bản chụp không khớp nhau.')
            packet['_raw_digest'] = hashlib.sha256(raw_content).hexdigest() if raw_content is not None else None
            return packet
        except FileNotFoundError:
            continue
        except READ_ERRORS as error:
            warnings.append(warning('Gói công việc', error))
            return None
    warnings.append('Thiếu gói công việc đã lưu.')
    return None


def report_session(record, role, task_id):
    if record is None:
        return None
    record = mapping(record)
    if record.get('report') is None:
        return None
    report = mapping(record['report'])
    if report.get('role') != role or token(report.get('task_id')) != task_id:
        raise ValueError('Báo cáo sai task hoặc vai trò.')
    allowed = {'PASS', 'BLOCKED', 'NEEDS_FIX'}
    if role == 'developer':
        allowed.add('READY_FOR_CHECKS')
    verdict = choice(report.get('status'), allowed)
    criteria = []
    for criterion in map(mapping, sequence(report.get('criteria'))):
        criteria.append({'id': token(criterion.get('id')),
                         'result': choice(criterion.get('result'), ('PASS', 'FAIL', 'UNVERIFIED')),
                         'evidence': text(criterion.get('evidence'))})
    if verdict == 'PASS' and (not criteria or any(item['result'] != 'PASS' or not item['evidence'].strip() for item in criteria)):
        raise ValueError('Kết quả PASS thiếu bằng chứng tiêu chí đạt.')
    unique_ids([item['id'] for item in criteria])
    return {'thread_id': token(record.get('thread_id')),
            'report': {'status': verdict, 'summary': text(report.get('summary')),
                       'findings': texts(report.get('findings')), 'criteria': criteria}}


def read_rounds(values, task_id, warnings):
    rounds = []
    for index, value in enumerate(sequence(values, 20), 1):
        label = f'Vòng ở vị trí {index}'
        try:
            record = mapping(value)
            number = record.get('round')
            if type(number) is not int or not 1 <= number <= 100 or any(item['round'] == number for item in rounds):
                raise ValueError('Số vòng không hợp lệ hoặc bị trùng.')
        except READ_ERRORS as error:
            warnings.append(warning(label, error))
            continue
        result = {'round': number, 'developer': None, 'reviewer': None, 'checks': [], 'changed_paths': []}
        for role in ('developer', 'reviewer'):
            try:
                result[role] = report_session(record.get(role), role, task_id)
            except READ_ERRORS as error:
                warnings.append(warning(f'{label} / {role}', error))
        try:
            result['checks'] = check_results(record.get('checks', []))
            result['changed_paths'] = texts(record.get('changed_paths', []))
        except READ_ERRORS as error:
            warnings.append(warning(label, error))
        rounds.append(result)
    return sorted(rounds, key=lambda item: item['round'])


def accepted_evidence(rounds, initial, task, mode):
    if not rounds:
        return False
    final = rounds[-1]
    developer, reviewer = final['developer'], final['reviewer']
    if not developer or not reviewer or developer['thread_id'].lower() == reviewer['thread_id'].lower():
        return False
    proposal, review = developer['report'], reviewer['report']
    if proposal['status'] not in ('PASS', 'READY_FOR_CHECKS') or review['status'] != 'PASS':
        return False
    if mode != 'Implement' and proposal['status'] != 'PASS':
        return False
    if any(item['result'] == 'FAIL' or not item['evidence'].strip() for item in proposal['criteria']):
        return False
    proposed_criteria = {item['id'] for item in proposal['criteria']}
    reviewed_criteria = {item['id'] for item in review['criteria']}
    if proposed_criteria != reviewed_criteria:
        return False
    checks = final['checks']
    if not checks or any(item['exit_code'] != 0 for item in initial + checks):
        return False
    check_ids = {item['id'] for item in checks}
    if mode == 'Audit' and {item['id'] for item in initial} != check_ids:
        return False
    if task is None:
        return True
    return check_ids == set(task['check_ids']) and proposed_criteria == {item['id'] for item in task['criteria']}


def activity(directory, checkpoint, warnings):
    if directory is None:
        return None
    timestamp = regular(checkpoint).st_mtime
    try:
        with os.scandir(directory) as entries:
            for index, entry in enumerate(islice(entries, 401)):
                if index == 400:
                    warnings.append('Đã giới hạn số mục kiểm tra thời điểm cập nhật.')
                    break
                if LOG.fullmatch(entry.name):
                    try:
                        timestamp = max(timestamp, regular(confined(directory, entry.name)).st_mtime)
                    except READ_ERRORS:
                        continue
    except OSError as error:
        warnings.append(warning('Thời điểm cập nhật', error))
    return max(0, int(time.time() - timestamp))


def commands_match(recorded, expected):
    if not isinstance(recorded, list) or any(
        not isinstance(item, dict) or not isinstance(item.get('id'), str) for item in recorded
    ):
        return False
    return {item['id']: item.get('argv') for item in recorded} == expected


def recorded_commands(recorded):
    if not isinstance(recorded, list) or any(
        not isinstance(item, dict) or not isinstance(item.get('id'), str)
        or not isinstance(item.get('argv'), list) or not item['argv']
        or any(not isinstance(arg, str) or not arg.strip() for arg in item['argv']) for item in recorded
    ):
        return None
    return [(item['id'], item['argv']) for item in recorded]


def read_run(run_id, checkpoint, directory, source):
    record = load(checkpoint)
    version(record, 2)
    recorded_id = record.get('run_id')
    if recorded_id is None:
        recorded_id = basename(record.get('run_dir'))
    if recorded_id != run_id or ('run_dir' in record and basename(record['run_dir']) != run_id):
        raise ValueError('Checkpoint thuộc lượt chạy khác.')
    task_id = token(record.get('task_id'))
    mode = choice(record.get('mode'), ('Audit', 'Implement', 'Preflight'))
    status = choice(record.get('status'), ('IN_PROGRESS', 'ACCEPTED', 'BLOCKED', 'NEEDS_FIX', 'READY'))
    recorded_status = status if source == 'fallback' else None
    phase = token(record['phase']) if 'phase' in record else None
    baseline = mapping(record.get('baseline', {})).get('head')
    if baseline is not None and (not isinstance(baseline, str) or not re.fullmatch(r'[0-9a-fA-F]{40}', baseline)):
        raise ValueError('SHA gốc không hợp lệ.')
    previous = record.get('continued_from')
    previous = token(basename(previous)) if previous is not None else None
    warnings = []
    rounds = read_rounds(record.get('rounds', []), task_id, warnings)
    initial = check_results(record.get('initial_checks', []))
    if mode == 'Audit' and rounds:
        last_record = next((item for item in record.get('rounds', [])
                            if isinstance(item, dict) and item.get('round') == rounds[-1]['round']), {})
        before_commands = recorded_commands(record.get('initial_checks'))
        after_commands = recorded_commands(last_record.get('checks'))
        if before_commands is None or after_commands is None:
            warnings.append('Bằng chứng Audit · Metadata lệnh kiểm tra chưa đầy đủ hoặc sai kiểu.')
        elif before_commands != after_commands:
            warnings.append('Bằng chứng Audit · Lệnh kiểm tra đầu/cuối mâu thuẫn nhau.')
    changed = texts(record.get('changed_paths', []))
    task = read_task(directory, task_id, warnings) if directory else None
    scope_contexts = []
    if task is not None:
        raw_digest = task.pop('_raw_digest', None)
        if raw_digest is not None and 'task_hash' in record and record['task_hash'] != raw_digest:
            warnings.append('Gói công việc · Dấu nhận diện không khớp phiếu gốc.')
        expected_commands = task.pop('_commands')
        scope_contexts = task.pop('_contexts')
        frozen_task = task.pop('_raw')
        receipt = task.pop('_receipt')
        if status == 'ACCEPTED':
            try:
                PROTOCOL.gate(frozen_task, record.get('baseline', {}), mode)
                if mode == 'Audit':
                    PROTOCOL.validate_check_results(record.get('initial_checks'), frozen_task)
                sessions = set()
                recorded_rounds = record.get('rounds', [])
                limit = 1 if mode == 'Audit' else frozen_task['max_fix_rounds'] + 1
                if not 1 <= len(recorded_rounds) <= limit:
                    raise PROTOCOL.Blocked('Round history exceeds task budget')
                for number, recorded_round in enumerate(recorded_rounds, 1):
                    if type(recorded_round.get('round')) is not int or recorded_round['round'] != number:
                        raise PROTOCOL.Blocked('Round history is not sequential')
                    for binding in ('task_hash', 'baseline'):
                        if binding in recorded_round and binding in record and (
                            json.dumps(recorded_round[binding], sort_keys=True) != json.dumps(record[binding], sort_keys=True)
                        ):
                            raise PROTOCOL.Blocked('Round binding contradicts checkpoint')
                    for role in ('developer', 'reviewer'):
                        PROTOCOL._validate_agent_result(recorded_round.get(role), frozen_task, role, sessions)
                    proposals = [recorded_round[role]['report']['status'] for role in ('developer', 'reviewer')]
                    if 'BLOCKED' in proposals:
                        raise PROTOCOL.Blocked('History continues after a blocked report')
                    results = recorded_round.get('checks')
                    PROTOCOL.validate_check_results(results, frozen_task)
                    if not commands_match(results, expected_commands):
                        raise PROTOCOL.Blocked('Historical check commands do not match')
                    would_accept = (proposals[0] in ('PASS', 'READY_FOR_CHECKS') and proposals[1] == 'PASS'
                                    and all(item['exit_code'] == 0 for item in results))
                    if number < len(recorded_rounds) and would_accept:
                        raise PROTOCOL.Blocked('History continues after an accepted round')
            except (PROTOCOL.Blocked, KeyError, TypeError, AttributeError):
                warnings.append('Gói công việc · Báo cáo hoặc metadata không đúng giao thức workflow.')
        baseline_record = mapping(record.get('baseline', {}))
        if (receipt['expected_head'] is not None and receipt['expected_head'] != baseline_record.get('head')
                or receipt['expected_branch'] is not None and receipt['expected_branch'] != baseline_record.get('branch')
                or not receipt['approved'] or receipt['status'] != 'READY'
                or mode == 'Implement' and receipt['risk'] == 'HIGH'):
            warnings.append('Gói công việc · Phiên bản, nhánh hoặc metadata phê duyệt không khớp lượt chạy.')
        final_number = rounds[-1]['round'] if rounds else None
        final_record = next((item for item in record.get('rounds', [])
                             if isinstance(item, dict) and item.get('round') == final_number), {})
        groups = [final_record.get('checks', [])]
        if mode == 'Audit':
            groups.append(record.get('initial_checks', []))
        if status == 'ACCEPTED' and any(
            not commands_match(group, expected_commands)
            for group in groups
        ):
            warnings.append('Gói công việc · Lệnh kiểm tra thực tế không khớp định nghĩa đã lưu.')
    if task is not None and task['mode'] != mode:
        warnings.append('Gói công việc · Chế độ không khớp với checkpoint.')
    if directory is None:
        warnings.append('Bản chứng cứ lưu trữ thiếu gói công việc và thời điểm hoạt động.')
    malformed = any(' · ' in message for message in warnings)
    if status == 'ACCEPTED' and (malformed or (task is None and source != 'fallback')
                                 or phase != 'finished' or not accepted_evidence(rounds, initial, task, mode)):
        status = None
        warnings.append('Chưa đủ bằng chứng hợp lệ để hiển thị ACCEPTED.')
    if status == 'ACCEPTED':
        recorded_paths = changed + [path for round_ in rounds for path in round_['changed_paths']]
        if mode == 'Audit' and recorded_paths:
            status = None
            warnings.append('Audit ghi nhận thay đổi tệp; chưa thể hiển thị ACCEPTED.')
        elif source != 'fallback' and task is not None and any(
            PROTOCOL.protected(path) or path not in scope_contexts
            or not any(PROTOCOL.matches(path, allowed) for allowed in task['allowed_paths'])
            for path in recorded_paths
        ):
            status = None
            warnings.append('Thay đổi tệp không khớp phạm vi công việc.')
    age = activity(directory, checkpoint, warnings)
    if source == 'fallback':
        status = None
        warnings.append('Bản lưu chỉ ghi nhận kết quả lịch sử; chưa xác minh với phiếu công việc gốc.')
    return {'id': run_id, 'task_id': task_id, 'source': source, 'status': status, 'phase': phase,
            'recorded_status': recorded_status,
            'baseline_sha': baseline, 'mode': mode, 'continued_from': previous, 'age_seconds': age,
            'task': task, 'rounds': rounds, 'initial_checks': initial, 'changed_paths': changed,
            'warnings': warnings, 'reason': text(record.get('reason', ''))}


def board_data(repo):
    record = load(confined(repo, 'docs/AI_PROJECT_BOARD.json'))
    version(record, 1)
    if record.get('project') != 'NOURA':
        raise ValueError('Bảng dự án sai định danh.')
    legacy = {}
    folded = set()
    warnings = []
    for item in sequence(record.get('legacy_runs'), MAX_RUNS):
        item = mapping(item)
        run_id = item.get('run_id')
        if not isinstance(run_id, str) or not ID.fullmatch(run_id) or token(run_id) != run_id:
            raise ValueError('Định danh lịch sử không hợp lệ.')
        if run_id.lower() in folded:
            raise ValueError('Định danh lịch sử bị trùng.')
        folded.add(run_id.lower())
        fallback = item.get('fallback')
        if fallback is not None and (not isinstance(fallback, str) or not FALLBACK.fullmatch(fallback)
                                     or text(fallback) != fallback):
            warnings.append('Đăng ký lịch sử · Đường dẫn chứng cứ ngoài danh sách cho phép.')
            fallback = None
        legacy[run_id] = fallback
    try:
        board = {key: text(record.get(key)) for key in ('updated_on', 'deadline', 'scope_source', 'manager')}
        for section, required, optional in (
            ('milestones', ('title', 'status', 'note', 'evidence'), ()),
            ('next_steps', ('title', 'note'), ('task_id',)),
            ('attention', ('title', 'note'), ('evidence',)),
        ):
            board[section] = [{key: text(item.get(key), 1000) for key in (*required, *optional) if key in required or key in item}
                              for item in map(mapping, sequence(record.get(section)))]
        for milestone in board['milestones']:
            choice(milestone['status'], ('ACCEPTED', 'PARTIAL', 'PLANNED', 'BLOCKED', 'NEEDS_FIX', 'IN_PROGRESS', 'IMPLEMENTED', 'LOCALLY_VERIFIED', 'DEV_VERIFIED'))
    except READ_ERRORS as error:
        board = None
        warnings.append(warning('Mốc dự án', error))
    return board, legacy, warnings


class Observer:
    def __init__(self, repo, runs_root, legacy_root):
        self.repo = Path(repo).absolute()
        self.runs_root = Path(runs_root).absolute()
        self.legacy_root = Path(legacy_root).absolute()

    def catalog(self, selected=None):
        try:
            board, legacy, warnings = board_data(self.repo.resolve(strict=True))
        except READ_ERRORS as error:
            # Without the registry, no scoped identity can safely take priority.
            warnings = [warning('Bảng dự án', error), 'Tạm ẩn lượt chạy vì chưa đọc được đăng ký lịch sử.']
            return None, {}, warnings, False
        sources = {run_id: ('legacy', fallback) for run_id, fallback in legacy.items()}
        legacy_keys = {run_id.lower() for run_id in legacy}
        if selected is not None and selected.lower() in legacy_keys:
            return board, sources, warnings, True
        try:
            root = self.runs_root.resolve(strict=True)
            if root == self.legacy_root.resolve():
                raise ValueError('Thư mục NOURA phải khác thư mục lịch sử.')
            if selected is not None:
                if ID.fullmatch(selected) and token(selected) == selected and confined(root, selected).is_dir():
                    sources[selected] = ('scoped', None)
            else:
                self.scan_scoped(root, sources, legacy_keys, warnings)
        except READ_ERRORS as error:
            if selected is None:
                warnings.append(warning('Thư mục NOURA', error))
        return board, sources, warnings, True

    def scan_scoped(self, root, sources, legacy_keys, warnings):
        ids = []
        rejected = 0
        with os.scandir(root) as entries:
            for index, entry in enumerate(islice(entries, MAX_SCAN + 1)):
                if index == MAX_SCAN:
                    warnings.append('Đã giới hạn số mục quét trong thư mục NOURA.')
                    break
                if not ID.fullmatch(entry.name) or entry.name.lower() in legacy_keys:
                    continue
                try:
                    if token(entry.name) == entry.name and confined(root, entry.name).is_dir():
                        ids.append(entry.name)
                        continue
                except READ_ERRORS:
                    pass
                rejected += 1
        if rejected:
            warnings.append('Đã bỏ qua mục NOURA không phải thư mục run an toàn.')
        remaining = MAX_RUNS - len(sources)
        if len(ids) > remaining:
            warnings.append('Đã giới hạn danh sách ở 100 lượt chạy, ưu tiên lịch sử đã đăng ký.')
        for run_id in sorted(ids, reverse=True)[:remaining]:
            sources[run_id] = ('scoped', None)

    def run(self, run_id, source, fallback):
        root = self.legacy_root if source == 'legacy' else self.runs_root
        notes = []
        try:
            if token(run_id) != run_id:
                raise ValueError('Định danh lượt chạy không hợp lệ.')
            directory = confined(root.resolve(strict=True), run_id)
            if not directory.is_dir():
                raise ValueError('Nguồn lượt chạy không phải thư mục.')
            checkpoint = confined(directory, 'checkpoint.json')
            return read_run(run_id, checkpoint, directory, source)
        except READ_ERRORS as error:
            notes.append(warning('Checkpoint lịch sử' if source == 'legacy' else 'Checkpoint NOURA', error))
        if source == 'legacy' and fallback and FALLBACK.fullmatch(fallback):
            try:
                checkpoint = confined(self.repo.resolve(strict=True), fallback)
                result = read_run(run_id, checkpoint, None, 'fallback')
                result['evidence_path'] = text(fallback)
                result['warnings'] = notes + result['warnings']
                return result
            except READ_ERRORS as error:
                notes.append(warning('Bản chứng cứ lưu trữ', error))
        return {'id': text(run_id), 'source': source, 'status': None, 'unavailable': True, 'warnings': notes}

    def state(self):
        board, sources, warnings, registry_ready = self.catalog()
        fields = ('id', 'task_id', 'status', 'recorded_status', 'phase', 'source', 'age_seconds', 'warnings', 'unavailable', 'reason')
        runs = []
        for run_id, (source, fallback) in sorted(sources.items(), reverse=True):
            record = self.run(run_id, source, fallback)
            runs.append({key: record[key] for key in fields if key in record})
        return {'board': board, 'runs': runs, 'warnings': warnings, 'registry_ready': registry_ready}


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def setup(self):
        self.request.settimeout(8)
        super().setup()

    def send_error(self, code, message=None, explain=None):
        self.reply(code, {'error': {400: 'Yêu cầu không hợp lệ.', 403: 'Nguồn yêu cầu bị từ chối.',
                                   404: 'Không tìm thấy.', 405: 'Chỉ hỗ trợ đọc.',
                                   503: 'Nguồn dữ liệu tạm thời không đọc được.'}.get(code, 'Yêu cầu bị từ chối.')})

    def reply(self, code, body, mime='application/json'):
        if mime == 'application/json':
            body = json.dumps(body, ensure_ascii=True, separators=(',', ':')).encode('ascii')
        self.send_response(code)
        self.send_header('Content-Type', mime + '; charset=utf-8')
        self.send_header('Content-Length', str(len(body)))
        self.send_header('Cache-Control', 'no-store')
        self.send_header('X-Content-Type-Options', 'nosniff')
        self.send_header('Content-Security-Policy', CSP)
        self.send_header('Connection', 'close')
        if code == 405:
            self.send_header('Allow', 'GET, HEAD')
        try:
            self.end_headers()
            if getattr(self, 'command', None) != 'HEAD':
                self.wfile.write(body)
        except OSError:
            pass
        finally:
            self.close_connection = True

    def parse_request(self):
        if not super().parse_request():
            return False
        host = f'127.0.0.1:{self.server.server_port}'
        if (self.headers.get_all('Host') != [host]
                or self.headers.get_all('Origin', []) not in ([], [f'http://{host}'])
                or self.headers.get_all('Sec-Fetch-Site', []) not in ([], ['same-origin'], ['none'])):
            self.send_error(403)
            return False
        if self.command not in ('GET', 'HEAD'):
            self.send_error(405)
            return False
        return True

    def do_GET(self):
        target = self.requestline.split()[1]
        if target in ASSETS:
            filename, mime = ASSETS[target]
            try:
                body = bounded_read(confined(WEB, filename))
            except READ_ERRORS:
                self.send_error(404)
            else:
                self.reply(200, body, mime)
            return
        observer = self.server.observer
        if target == '/api/state':
            self.reply(200, observer.state())
            return
        match = re.fullmatch(r'/api/runs/([A-Za-z0-9_-]{1,100})', target)
        if match:
            run_id = match[1]
            _, sources, warnings, registry_ready = observer.catalog(run_id)
            if not registry_ready:
                self.reply(503, {'warnings': warnings})
                return
            if run_id in sources:
                detail = observer.run(run_id, *sources[run_id])
                self.reply(503 if detail.get('unavailable') else 200, detail)
                return
        self.send_error(404)

    do_HEAD = do_GET


def make_server(repo, runs_root, legacy_root, port=0):
    observer = Observer(repo, runs_root, legacy_root)
    server = ThreadingHTTPServer(('127.0.0.1', port), Handler)
    server.observer = observer
    return server


def main():
    local = os.environ.get('LOCALAPPDATA')
    defaults = Path(local) / 'NouraAI' if local else None
    parser = argparse.ArgumentParser(description='Bảng theo dõi NOURA chỉ đọc')
    parser.add_argument('--repo', type=Path, default=WEB.parents[2])
    parser.add_argument('--runs-root', type=Path)
    parser.add_argument('--legacy-root', type=Path)
    parser.add_argument('--port', type=int, default=8767)
    args = parser.parse_args()
    if defaults is None and (args.runs_root is None or args.legacy_root is None):
        parser.error('Cần LOCALAPPDATA hoặc cả --runs-root và --legacy-root.')
    if not 0 <= args.port <= 65535:
        parser.error('Cổng phải nằm trong khoảng 0–65535.')
    runs = args.runs_root if args.runs_root is not None else defaults / 'projects' / 'noura' / 'runs'
    legacy = args.legacy_root if args.legacy_root is not None else defaults / 'runs'
    try:
        with make_server(args.repo, runs, legacy, args.port) as server:
            print(f'http://127.0.0.1:{server.server_port}/', flush=True)
            try:
                server.serve_forever()
            except KeyboardInterrupt:
                pass
    except OSError:
        parser.exit(1, 'Không thể mở cổng dashboard trên 127.0.0.1.\n')


if __name__ == '__main__':
    main()
