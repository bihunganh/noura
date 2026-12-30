"""Bounded Storage error projection. No HTTP client, key reader or live gate.

Future transport must retain its own socket timeout/connection cleanup. The
monotonic budget rejects late results; it cannot interrupt a blocking reader.
"""
from dataclasses import asdict, dataclass
import json
import math
import re
import time

MAX_BYTES = 4096
MAX_READS = 16
BUDGET_SECONDS = 15
SLOTS = frozenset({'BUCKET_PRE', 'BUCKET_POST', 'BUCKET_VERIFY', 'BUCKET_CREATE'})
ERROR_CODES = frozenset({'UNKNOWN', 'NoSuchBucket', 'InvalidJWT', 'AccessDenied',
                         'InvalidRequest', 'InvalidArgument', 'TenantNotFound',
                         'InternalError', 'ResourceAlreadyExists'})
PARSE_CODES = frozenset({'PARSED_CODE', 'UNKNOWN_CODE', 'STATUS_INVALID',
    'NOT_HTTP_ERROR', 'REDIRECT_REJECTED', 'CONTENT_TYPE_REJECTED',
    'ENCODING_REJECTED', 'BODY_LIMIT', 'READ_LIMIT', 'READ_FAILED',
    'DEADLINE_EXCEEDED', 'CLOCK_INVALID', 'JSON_INVALID', 'SCHEMA_INVALID',
    'FIELDS_CONFLICT'})
FLAGS = {'live_allowed': False, 'mutation_allowed': False,
         'retry_allowed': False, 'runtime_gate': False, 'raw_retained': False}
EXPECTED_STATUS = {'NoSuchBucket': 404, 'InvalidJWT': 401, 'AccessDenied': 403,
    'InvalidRequest': 400, 'InvalidArgument': 400, 'TenantNotFound': 404,
    'InternalError': 500, 'ResourceAlreadyExists': 409}


def need(value):
    if not value:
        raise ValueError('BUCKET_ERROR_RECORD_REJECTED')


@dataclass(frozen=True)
class BucketError:
    slot: str
    http_status: int | None = None
    semantic_status: int | None = None
    error_code: str = 'UNKNOWN'
    code_source: str = 'NONE'
    parse_status: str = 'STATUS_INVALID'
    body_bytes: int = 0
    read_count: int = 0
    elapsed_ms: int = 0

    def __post_init__(self):
        need(type(self.slot) is str and self.slot in SLOTS)
        for value in (self.http_status, self.semantic_status):
            need(value is None or type(value) is int and 100 <= value <= 599)
        need(type(self.error_code) is str and self.error_code in ERROR_CODES)
        need(type(self.parse_status) is str and self.parse_status in PARSE_CODES)
        need(type(self.code_source) is str and self.code_source in {'NONE', 'CODE', 'LEGACY_ERROR'})
        for value, maximum in ((self.body_bytes, MAX_BYTES+1),
                               (self.read_count, MAX_READS), (self.elapsed_ms, 15001)):
            need(type(value) is int and 0 <= value <= maximum)
        if self.error_code != 'UNKNOWN':
            need(self.parse_status in {'PARSED_CODE', 'FIELDS_CONFLICT'})
            need(self.code_source in {'CODE', 'LEGACY_ERROR'})
        if self.parse_status == 'PARSED_CODE':
            need(self.error_code in EXPECTED_STATUS)
            need(self.http_status == 400 or self.http_status == EXPECTED_STATUS[self.error_code])
            need(self.semantic_status in {None, EXPECTED_STATUS[self.error_code]})
        if self.code_source == 'LEGACY_ERROR':
            need(self.error_code == 'NoSuchBucket' and self.semantic_status == 404)

    @property
    def absence_signal(self):
        # Diagnostic signal only. No permission, key-validity or create proof.
        return (self.slot in {'BUCKET_PRE', 'BUCKET_POST'} and
                self.parse_status == 'PARSED_CODE' and self.error_code == 'NoSuchBucket' and
                ((self.http_status == 400 and self.semantic_status == 404) or
                 (self.http_status == 404 and self.semantic_status in {None, 404})))

    def record(self):
        return {'kind': 'NOURA_BUCKET_ERROR_PROJECTION_V01', **asdict(self),
                'absence_signal': self.absence_signal, **FLAGS}

    @classmethod
    def from_record(cls, value):
        need(type(value) is dict)
        fields = set(cls.__dataclass_fields__)
        need(set(value) == fields | set(FLAGS) | {'kind', 'absence_signal'})
        need(value['kind'] == 'NOURA_BUCKET_ERROR_PROJECTION_V01')
        need(all(value[k] is False for k in FLAGS))
        result = cls(**{k: value[k] for k in fields})
        need(value['absence_signal'] is result.absence_signal)
        return result


def _strict_json(data):
    def pairs(items):
        result = {}
        for key, value in items:
            need(key not in result)
            result[key] = value
        return result
    return json.loads(data.decode('utf-8'), object_pairs_hook=pairs,
                      parse_constant=lambda _: need(False))


def observe_bucket_error(response, slot, *, monotonic=time.monotonic):
    """Read only a bounded error body. Never returns a success/commit decision."""
    need(type(slot) is str and slot in SLOTS)
    fields = {'slot': slot}
    buffer = bytearray()
    try:
        started = monotonic()
    except Exception:
        return BucketError(slot=slot, parse_status='CLOCK_INVALID')

    def finish(code):
        return BucketError(**fields, parse_status=code)

    def tick():
        current = monotonic()
        if (type(started) not in (int, float) or type(current) not in (int, float) or
                not math.isfinite(started) or not math.isfinite(current) or current < started):
            return 'CLOCK_INVALID'
        fields['elapsed_ms'] = min(15001, int((current-started)*1000))
        return 'DEADLINE_EXCEEDED' if current-started >= BUDGET_SECONDS else None

    try:
        if issue := tick(): return finish(issue)
        status = response.status
        if type(status) is not int or not 100 <= status <= 599:
            return finish('STATUS_INVALID')
        fields['http_status'] = status
        if 300 <= status <= 399: return finish('REDIRECT_REJECTED')
        if not 400 <= status <= 599: return finish('NOT_HTTP_ERROR')
        content_type = response.getheader('Content-Type', '')
        if type(content_type) is not str or len(content_type) > 128:
            return finish('CONTENT_TYPE_REJECTED')
        parts = [part.strip().lower() for part in content_type.split(';')]
        if parts[0] != 'application/json' or any(
            part not in {'charset=utf-8', 'charset="utf-8"'} for part in parts[1:]
        ): return finish('CONTENT_TYPE_REJECTED')
        encoding = response.getheader('Content-Encoding', '')
        if encoding not in ('', None, 'identity'): return finish('ENCODING_REJECTED')
        for n in range(MAX_READS):
            if issue := tick(): return finish(issue)
            chunk = response.read(min(1024, MAX_BYTES+1-len(buffer)))
            fields['read_count'] = n+1
            if type(chunk) is not bytes: return finish('READ_FAILED')
            fields['body_bytes'] = min(MAX_BYTES+1, len(buffer)+len(chunk))
            if issue := tick(): return finish(issue)
            if len(chunk) > MAX_BYTES-len(buffer): return finish('BODY_LIMIT')
            if not chunk: break
            buffer.extend(chunk)
        else:
            return finish('READ_LIMIT')
        try:
            body = _strict_json(bytes(buffer))
        except (ValueError, UnicodeError, RecursionError):
            return finish('JSON_INVALID')
        if type(body) is not dict: return finish('SCHEMA_INVALID')
        semantic = body.get('statusCode')
        if semantic is not None:
            if type(semantic) is str and re.fullmatch(r'[1-5][0-9]{2}', semantic):
                semantic = int(semantic)
            if type(semantic) is not int or not 100 <= semantic <= 599:
                return finish('SCHEMA_INVALID')
            fields['semantic_status'] = semantic
        if 'code' in body:
            code = body['code']
            if type(code) is not str: return finish('SCHEMA_INVALID')
            if code not in ERROR_CODES or code == 'UNKNOWN': return finish('UNKNOWN_CODE')
            fields.update(error_code=code, code_source='CODE')
            if body.get('error') == 'Bucket not found' and code != 'NoSuchBucket':
                return finish('FIELDS_CONFLICT')
        elif body.get('error') == 'Bucket not found' and semantic == 404:
            fields.update(error_code='NoSuchBucket', code_source='LEGACY_ERROR')
        else:
            return finish('UNKNOWN_CODE')
        expected = EXPECTED_STATUS[fields['error_code']]
        if semantic is not None and semantic != expected:
            return finish('FIELDS_CONFLICT')
        if status != 400 and status != expected:
            return finish('FIELDS_CONFLICT')
        return finish('PARSED_CODE')
    except Exception:
        # Never return exception messages, response headers, raw body or hashes.
        return BucketError(slot=slot, http_status=fields.get('http_status'),
                           body_bytes=fields.get('body_bytes', 0),
                           read_count=fields.get('read_count', 0),
                           elapsed_ms=fields.get('elapsed_ms', 0), parse_status='READ_FAILED')
    finally:
        buffer[:] = b'\0'*len(buffer)
        buffer.clear()
