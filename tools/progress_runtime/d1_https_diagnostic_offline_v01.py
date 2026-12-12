"""Safe HTTP failure observations, OFFLINE ONLY. No credentials/live operator.

Synthetic responses or numeric loopback with fixed synthetic headers only.
Neither diagnostics nor frozen sanitize() success authorize D1 or a retry.
"""
from dataclasses import dataclass
import argparse
import http.client
import ipaddress
from pathlib import Path
import socket
import ssl
from urllib.parse import urlsplit

import d1_deployment_v03_retry1 as frozen

w = frozen.wire
s = frozen.s
ROOT = frozen.ROOT
CAPSULE = ROOT/'docs/m3/PROGRESS_M3_D1_HTTPS_DIAGNOSTIC_V01_SOURCE_CAPSULE_20261208.json'
INPUTS = {'tools/progress_runtime/d1_https_diagnostic_offline_v01.py',
          'tools/progress_runtime/test_d1_https_diagnostic_offline_v01.py',
          'docs/m3/PROGRESS_M3_D1_HTTPS_DIAGNOSTIC_V01_CONTRACT_20261208.txt'}
SLOTS = frozenset(k for k, route in w.ROUTES.items() if route[0] == 'GET')
FIELDS = frozenset({'NONE', 'db_schema', 'db_extra_search_path', 'fileSizeLimit',
                    'capabilities', 'object_versioning', 'migrationVersion', 'bucket'})
PHASES = frozenset({'ADMISSION', 'CONNECT', 'REQUEST', 'RESPONSE', 'STATUS', 'CLOSE',
                    'CONTENT_TYPE', 'BODY', 'JSON', 'PAYLOAD', 'COMPLETE'})
CODES = frozenset({'LIVE_DISABLED', 'TARGET_DENIED', 'SLOT_DENIED', 'SLOT_ALREADY_USED',
    'DNS_FAILURE', 'TIMEOUT', 'TLS_CERTIFICATE_FAILURE', 'TLS_FAILURE',
    'CONNECTION_FAILURE', 'HTTP_PROTOCOL_FAILURE', 'INCOMPLETE_BODY', 'IO_FAILURE',
    'UNCLASSIFIED_FAILURE', 'STATUS_INVALID', 'HTTP_UNAUTHORIZED', 'HTTP_FORBIDDEN',
    'HTTP_RATE_LIMITED', 'HTTP_REDIRECT', 'HTTP_NOT_FOUND', 'HTTP_SERVER_ERROR',
    'HTTP_STATUS_UNEXPECTED', 'CONTENT_TYPE_UNEXPECTED', 'BODY_TYPE_INVALID',
    'BODY_LIMIT_EXCEEDED', 'JSON_INVALID', 'PAYLOAD_NOT_OBJECT', 'FIELD_MISSING',
    'FIELD_TYPE_INVALID', 'SCHEMA_LIST_INVALID', 'MEDIA_SCHEMA_EXPOSED',
    'STORAGE_LIMIT_TOO_SMALL', 'VERSIONING_CAPABILITY_REQUIRED',
    'MIGRATION_VERSION_EMPTY', 'BUCKET_CONFIGURATION_MISMATCH',
    'FROZEN_VALIDATOR_REJECTED', 'CLOSE_FAILURE', 'ACCEPTED'})
KEYS = frozenset({'kind', 'source', 'slot', 'phase', 'code', 'field', 'status',
    'content_type', 'body_bytes', 'slot_consumed', 'connection_established',
    'request_intent', 'request_completed_locally', 'response_received', 'accepted',
    'close_code', 'live_allowed', 'retry_allowed', 'mutation_permitted',
    'raw_retained', 'runtime_gate'})
FORCED_FALSE = ('live_allowed', 'retry_allowed', 'mutation_permitted', 'raw_retained', 'runtime_gate')


class SafeError(Exception):
    def __init__(self):
        super().__init__('D1_HTTPS_DIAGNOSTIC_REJECTED_REDACTED')


def need(value):
    if not value:
        raise SafeError()


def encode(observation):
    """Strict projection: never serialize arbitrary objects/strings/exceptions."""
    need(type(observation) is dict and set(observation) == KEYS)
    o = observation
    need(type(o['kind']) is str and o['kind'] == 'D1_HTTPS_DIAGNOSTIC_OFFLINE_V01')
    need(type(o['source']) is str and o['source'] in ('SIMULATED', 'NUMERIC_LOOPBACK', 'NONE'))
    for key, values in [('slot', SLOTS | {'DENIED'}), ('phase', PHASES),
                        ('code', CODES), ('field', FIELDS),
                        ('content_type', {'UNKNOWN', 'JSON', 'MISSING', 'OTHER'}),
                        ('close_code', {'NOT_OPENED', 'CLOSED', 'CLOSE_FAILED'})]:
        need(type(o[key]) is str and o[key] in values)
    need(o['status'] is None or (type(o['status']) is int and 100 <= o['status'] <= 599))
    need(o['body_bytes'] is None or (type(o['body_bytes']) is int and 0 <= o['body_bytes'] <= 65537))
    for key in ('slot_consumed', 'connection_established', 'request_intent',
                'request_completed_locally', 'response_received', 'accepted', *FORCED_FALSE):
        need(type(o[key]) is bool)
    need(all(o[k] is False for k in FORCED_FALSE))
    need(o['accepted'] is (o['code'] == 'ACCEPTED'))
    need((o['phase'] == 'COMPLETE') is o['accepted'])
    need(not o['accepted'] or (o['response_received'] and o['request_completed_locally']))
    need(not o['response_received'] or o['request_completed_locally'])
    need(not o['request_completed_locally'] or o['request_intent'])
    need(not o['request_intent'] or o['connection_established'])
    need(not o['connection_established'] or o['slot_consumed'])
    need(o['status'] is None or o['response_received'])
    need(o['body_bytes'] is None or (o['status'] == 200 and o['content_type'] == 'JSON'))
    if o['accepted']:
        need(o['close_code'] == 'CLOSED')
        if o['slot'] == 'BUCKET_PRE' and o['status'] == 404:
            need(o['body_bytes'] is None and o['content_type'] == 'UNKNOWN')
        else:
            need(o['status'] == 200 and o['content_type'] == 'JSON' and o['body_bytes'] is not None)
    if o['slot'] == 'DENIED':
        need(o['phase'] == 'ADMISSION' and o['code'] == 'SLOT_DENIED' and not o['slot_consumed'])
    return s.canonical(o)


def observation(slot, source):
    return {'kind': 'D1_HTTPS_DIAGNOSTIC_OFFLINE_V01', 'source': source,
        'slot': slot if type(slot) is str and slot in SLOTS else 'DENIED',
        'phase': 'ADMISSION', 'code': 'LIVE_DISABLED', 'field': 'NONE', 'status': None,
        'content_type': 'UNKNOWN', 'body_bytes': None, 'slot_consumed': False,
        'connection_established': False, 'request_intent': False,
        'request_completed_locally': False, 'response_received': False,
        'accepted': False, 'close_code': 'NOT_OPENED', **{k: False for k in FORCED_FALSE}}


def exception_code(error):
    # Deliberately never access str/repr/args/errno/reason/headers/partial body.
    if isinstance(error, ssl.SSLCertVerificationError):
        return 'TLS_CERTIFICATE_FAILURE'
    if isinstance(error, ssl.SSLError):
        return 'TLS_FAILURE'
    if isinstance(error, socket.gaierror):
        return 'DNS_FAILURE'
    if isinstance(error, TimeoutError):
        return 'TIMEOUT'
    if isinstance(error, http.client.IncompleteRead):
        return 'INCOMPLETE_BODY'
    if isinstance(error, http.client.HTTPException):
        return 'HTTP_PROTOCOL_FAILURE'
    if isinstance(error, ConnectionError):
        return 'CONNECTION_FAILURE'
    if isinstance(error, OSError):
        return 'IO_FAILURE'
    return 'UNCLASSIFIED_FAILURE'


def payload_diagnostic(slot, raw):
    """Explain rejection without loosening the immutable acceptance oracle."""
    if type(raw) is not dict:
        return 'PAYLOAD_NOT_OBJECT', 'NONE'
    if slot.startswith('REST_CONFIG'):
        if 'db_schema' not in raw:
            return 'FIELD_MISSING', 'db_schema'
        for field in ('db_schema', 'db_extra_search_path'):
            value = raw.get(field, '')
            if type(value) is not str:
                return 'FIELD_TYPE_INVALID', field
            if field == 'db_extra_search_path' and not value.strip():
                continue
            try:
                w.schemas(value)
            except Exception:
                code = 'MEDIA_SCHEMA_EXPOSED' if {'noura_media_api', 'noura_media_private'} & {v.strip() for v in value.split(',')} else 'SCHEMA_LIST_INVALID'
                return code, field
    elif slot.startswith('STORAGE_CONFIG'):
        for field, kind in [('fileSizeLimit', int), ('capabilities', dict), ('migrationVersion', str)]:
            if field not in raw:
                return 'FIELD_MISSING', field
            if type(raw[field]) is not kind:
                return 'FIELD_TYPE_INVALID', field
        if raw['fileSizeLimit'] < 5242880:
            return 'STORAGE_LIMIT_TOO_SMALL', 'fileSizeLimit'
        if 'object_versioning' not in raw['capabilities']:
            return 'FIELD_MISSING', 'object_versioning'
        if type(raw['capabilities']['object_versioning']) is not bool:
            return 'FIELD_TYPE_INVALID', 'object_versioning'
        if raw['capabilities']['object_versioning'] is not True:
            return 'VERSIONING_CAPABILITY_REQUIRED', 'object_versioning'
        if not raw['migrationVersion']:
            return 'MIGRATION_VERSION_EMPTY', 'migrationVersion'
    try:
        w.sanitize(slot, 200, raw)  # Discard its schema names/config hash as well.
    except Exception:
        return ('BUCKET_CONFIGURATION_MISMATCH', 'bucket') if slot.startswith('BUCKET') else ('FROZEN_VALIDATOR_REJECTED', 'NONE')
    return None


@dataclass(repr=False, frozen=True)
class FakeCase:
    status: object = 200
    content_type: object = 'application/json'
    body: bytes = b'{"db_schema":"public","db_extra_search_path":"extensions"}'
    fault_phase: str | None = None
    fault: str = 'TIMEOUT'
    close_fails: bool = False

    def __repr__(self):
        return '<FakeCase payload redacted>'


class _FakeConnection:
    def __init__(self, case):
        self.case = case
        self.status = case.status

    def fail(self, phase):
        if self.case.fault_phase == phase:
            errors = {'TIMEOUT': TimeoutError, 'DNS_FAILURE': socket.gaierror,
                'TLS_CERTIFICATE_FAILURE': ssl.SSLCertVerificationError,
                'TLS_FAILURE': ssl.SSLError, 'CONNECTION_FAILURE': ConnectionResetError,
                'HTTP_PROTOCOL_FAILURE': http.client.RemoteDisconnected,
                'IO_FAILURE': OSError, 'UNCLASSIFIED_FAILURE': ValueError}
            if self.case.fault == 'INCOMPLETE_BODY':
                raise http.client.IncompleteRead(self.case.body)
            raise errors.get(self.case.fault, ValueError)('SYNTHETIC_SENSITIVE_ERROR_DO_NOT_COPY')

    def connect(self): self.fail('CONNECT')
    def request(self, *_args): self.fail('REQUEST')
    def getresponse(self): self.fail('RESPONSE'); return self
    def getheader(self, *_args): self.fail('CONTENT_TYPE'); return self.case.content_type
    def read(self, limit): self.fail('BODY'); return self.case.body[:limit]
    def close(self):
        if self.case.close_fails:
            raise ValueError('SYNTHETIC_CLOSE_SECRET_DO_NOT_COPY')


def _observe(slot, connection, source):
    o = observation(slot, source)
    o['slot_consumed'] = True
    try:
        o['phase'] = 'CONNECT'; connection.connect(); o['connection_established'] = True
        o['phase'] = 'REQUEST'; o['request_intent'] = True
        method, host, path = w.ROUTES[slot]
        headers = {'Cache-Control': 'no-store', 'X-Synthetic-Upstream': host}
        headers.update({'Authorization': 'Bearer sbp_SYNTHETIC'} if host == w.MGMT else {'apikey': 'sb_secret_SYNTHETIC'})
        connection.request(method, path, None, headers); o['request_completed_locally'] = True
        o['phase'] = 'RESPONSE'; response = connection.getresponse(); o['response_received'] = True
        o['phase'] = 'STATUS'; status = response.status
        if type(status) is not int or not 100 <= status <= 599:
            o['code'] = 'STATUS_INVALID'; return o
        o['status'] = status
        if slot == 'BUCKET_PRE' and status == 404:
            o.update(phase='COMPLETE', code='ACCEPTED', accepted=True); return o
        if status != 200:
            o['code'] = {401: 'HTTP_UNAUTHORIZED', 403: 'HTTP_FORBIDDEN', 404: 'HTTP_NOT_FOUND', 429: 'HTTP_RATE_LIMITED'}.get(status,
                'HTTP_REDIRECT' if 300 <= status <= 399 else 'HTTP_SERVER_ERROR' if status >= 500 else 'HTTP_STATUS_UNEXPECTED')
            return o
        o['phase'] = 'CONTENT_TYPE'; content_type = response.getheader('Content-Type', '')
        o['content_type'] = 'MISSING' if content_type == '' or content_type is None else 'JSON' if type(content_type) is str and content_type.split(';')[0].strip() == 'application/json' else 'OTHER'
        if o['content_type'] != 'JSON':
            o['code'] = 'CONTENT_TYPE_UNEXPECTED'; return o
        o['phase'] = 'BODY'; data = response.read(65537)
        if type(data) is not bytes:
            o['code'] = 'BODY_TYPE_INVALID'; return o
        o['body_bytes'] = min(len(data), 65537)
        if len(data) > 65536:
            o['code'] = 'BODY_LIMIT_EXCEEDED'; return o
        o['phase'] = 'JSON'
        try:
            raw = s.decode(data)
        except Exception:
            o['code'] = 'JSON_INVALID'; return o
        o['phase'] = 'PAYLOAD'; issue = payload_diagnostic(slot, raw)
        if issue is not None:
            o['code'], o['field'] = issue; return o
        o.update(phase='COMPLETE', code='ACCEPTED', accepted=True)
    except Exception as error:
        o['code'] = exception_code(error)
    finally:
        try:
            connection.close(); o['close_code'] = 'CLOSED'
        except Exception:
            o['close_code'] = 'CLOSE_FAILED'
            if o['accepted']:
                o.update(accepted=False, phase='CLOSE', code='CLOSE_FAILURE')
    return o


class OfflineWire:
    def __init__(self, *, test_origin=None):
        self.used = set(); self.endpoint = None; self.target_denied = False
        if test_origin is not None:
            try:
                need(type(test_origin) is str)
                url = urlsplit(test_origin)
                need(url.scheme == 'http' and url.username is None and url.password is None)
                need(not url.path and not url.query and not url.fragment and url.port)
                need(str(ipaddress.ip_address(url.hostname)) in ('127.0.0.1', '::1'))
                self.endpoint = (url.hostname, url.port)
            except Exception:
                self.target_denied = True

    def dispatch(self, slot, *, case=None):
        source = 'SIMULATED' if type(case) is FakeCase else 'NUMERIC_LOOPBACK' if self.endpoint else 'NONE'
        o = observation(slot, source)
        if o['slot'] == 'DENIED':
            o['code'] = 'SLOT_DENIED'; return o
        if slot in self.used:
            o['code'] = 'SLOT_ALREADY_USED'; return o
        self.used.add(slot); o['slot_consumed'] = True
        if self.target_denied:
            o['code'] = 'TARGET_DENIED'; return o
        if case is not None and type(case) is not FakeCase:
            o['code'] = 'TARGET_DENIED'; return o
        if type(case) is FakeCase:
            return _observe(slot, _FakeConnection(case), 'SIMULATED')
        if self.endpoint:
            # Revalidate at the socket boundary, including post-init tampering.
            try:
                need(type(self.endpoint) is tuple and len(self.endpoint) == 2)
                host, port = self.endpoint
                need(type(host) is str and type(port) is int and 1 <= port <= 65535)
                need(str(ipaddress.ip_address(host)) in ('127.0.0.1', '::1'))
            except Exception:
                o.update(source='NONE', code='TARGET_DENIED')
                return o
            # All headers fixed synthetic; no key arguments, env, keychain or files.
            try:
                conn = http.client.HTTPConnection(*self.endpoint, timeout=2)
            except Exception as error:
                o.update(phase='CONNECT', code=exception_code(error))
                return o
            return _observe(slot, conn, 'NUMERIC_LOOPBACK')
        return o


def check_sources():
    frozen.check_package()  # Only source checks, never old permit/run execution.
    c = s.read(CAPSULE)
    need(c['kind'] == 'NOURA_D1_HTTPS_DIAGNOSTIC_OFFLINE_V01_CAPSULE')
    need(c['live_allowed'] is False and c['runtime_gate'] is False)
    need(set(c['source_sha256']) == INPUTS and len(c['protected_source_sha256']) == 731)
    need(INPUTS.isdisjoint(c['protected_source_sha256']))
    for rel, value in {**c['source_sha256'], **c['protected_source_sha256']}.items():
        path = (ROOT/rel).resolve(); need(path.is_relative_to(ROOT.resolve()) and s.digest(path) == value)
    rec = s.read(ROOT/'docs/m3/PROGRESS_M3_D1_V03_RETRY1_RESULT_20261208.receipt.json')
    need(len(rec['root_file_sha256']) == 44)
    need(c['retry1_run_file_sha256'] == rec['root_file_sha256'])
    need(c['retry1_run_root'] == rec['run_root'] and c['retry1_authorization_sha256'] == rec['authorization_sha256'])
    run = Path(rec['run_root'])
    need({x.relative_to(run).as_posix(): s.digest(x) for x in run.rglob('*') if x.is_file()} == rec['root_file_sha256'])
    need(rec['SQL_apply'] == rec['Storage_create'] == rec['Auth'] == rec['fixture'] == 0)
    need(s.digest(frozen.permit_path(s.read(frozen.PACKAGE))) == rec['authorization_sha256'])
    return c


def main(argv=None):
    class Quiet(argparse.ArgumentParser):
        def error(self, _): self.exit(2, 'D1_DIAGNOSTIC_INPUT_REJECTED_REDACTED\n')
    parser = Quiet(); parser.add_argument('--check', action='store_true'); parser.parse_args(argv)
    try:
        check_sources()
        print(s.canonical({'status': 'OFFLINE_SOURCE_CHECK_PASS', 'live_allowed': False, 'runtime_gate': False, 'DEV_calls': 0}).decode())
        return 0
    except Exception:
        print('D1_DIAGNOSTIC_SOURCE_STOP_REDACTED')
        return 2


if __name__ == '__main__':
    raise SystemExit(main())
