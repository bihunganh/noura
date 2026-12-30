"""Versioned safe outcome codec/observer; never provides deployment authority."""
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
SLOTS = frozenset(w.ROUTES)
FIELDS = frozenset({'NONE', 'db_schema', 'db_extra_search_path', 'fileSizeLimit',
                    'capabilities', 'object_versioning', 'migrationVersion', 'bucket'})
PHASES = frozenset({'ADMISSION', 'CONNECT', 'REQUEST', 'RESPONSE', 'STATUS', 'CLOSE',
                    'CONTENT_TYPE', 'BODY', 'JSON', 'PAYLOAD', 'COMPLETE'})
CODES = frozenset({'LIVE_DISABLED', 'TARGET_DENIED', 'SLOT_DENIED', 'SLOT_ALREADY_USED',
    'DNS_FAILURE', 'TIMEOUT', 'TLS_CERTIFICATE_FAILURE', 'TLS_FAILURE',
    'CONNECTION_FAILURE', 'HTTP_PROTOCOL_FAILURE', 'INCOMPLETE_BODY', 'IO_FAILURE',
    'UNCLASSIFIED_FAILURE', 'HEADER_ENCODING_FAILURE', 'REQUEST_TARGET_REJECTED', 'REQUEST_STATE_REJECTED', 'REQUEST_VALUE_REJECTED', 'REQUEST_TYPE_REJECTED', 'STATUS_INVALID', 'HTTP_UNAUTHORIZED', 'HTTP_FORBIDDEN',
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
    need(type(o['kind']) is str and o['kind'] == 'D1_HTTPS_DIAGNOSTIC_V03')
    need(type(o['source']) is str and o['source'] in ('SIMULATED', 'NUMERIC_LOOPBACK', 'FIXED_TLS', 'NONE'))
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
    statuses={'HTTP_UNAUTHORIZED':{401},'HTTP_FORBIDDEN':{403},'HTTP_NOT_FOUND':{404},'HTTP_RATE_LIMITED':{429}}
    if o['code'] in statuses:
        need(o['phase']=='STATUS' and o['status'] in statuses[o['code']])
    if o['code']=='HTTP_REDIRECT':need(o['phase']=='STATUS' and type(o['status']) is int and 300<=o['status']<=399)
    if o['code']=='HTTP_SERVER_ERROR':need(o['phase']=='STATUS' and type(o['status']) is int and 500<=o['status']<=599)
    if o['code'] in {'HEADER_ENCODING_FAILURE','REQUEST_TARGET_REJECTED','REQUEST_STATE_REJECTED','REQUEST_VALUE_REJECTED','REQUEST_TYPE_REJECTED'}:
        need(o['phase']=='REQUEST' and o['request_intent'] and not o['request_completed_locally'] and not o['response_received'] and o['status'] is None)
    return s.canonical(o)


def observation(slot, source):
    return {'kind': 'D1_HTTPS_DIAGNOSTIC_V03', 'source': source,
        'slot': slot if type(slot) is str and slot in SLOTS else 'DENIED',
        'phase': 'ADMISSION', 'code': 'LIVE_DISABLED', 'field': 'NONE', 'status': None,
        'content_type': 'UNKNOWN', 'body_bytes': None, 'slot_consumed': False,
        'connection_established': False, 'request_intent': False,
        'request_completed_locally': False, 'response_received': False,
        'accepted': False, 'close_code': 'NOT_OPENED', **{k: False for k in FORCED_FALSE}}


def exception_code(error,phase=None):
    if phase=='REQUEST':
        import d1_header_input_offline_v01 as header
        code=header.classify_request_error(error,phase)['code']
        if code in ('HEADER_ENCODING_FAILURE','REQUEST_TARGET_REJECTED','REQUEST_STATE_REJECTED','REQUEST_VALUE_REJECTED','REQUEST_TYPE_REJECTED'):return code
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


from d1_https_diagnostic_offline_v01 import FakeCase, _FakeConnection


def validate_result(slot, result, source):
    need(slot in SLOTS and type(result) is dict and set(result)=={'diagnostic','summary'})
    diagnostic=result['diagnostic'];encode(diagnostic)
    need(diagnostic['slot']==slot and diagnostic['source']==source)
    if diagnostic['accepted']:
        need(type(result['summary']) is dict)
        frozen.validate_http(slot,result['summary'])
    else:
        need(result['summary'] is None)
    return result


def observe(slot, connection, source, headers, body=None):
    """Private fixed-route caller supplies RAM-only headers, never recorded."""
    need(slot in SLOTS and source in ('SIMULATED','NUMERIC_LOOPBACK','FIXED_TLS'))
    o=observation(slot,source);o['slot_consumed']=True;summary=None
    def read_once():
        nonlocal summary
        o['phase']='CONNECT';connection.connect();o['connection_established']=True
        o['phase']='REQUEST';o['request_intent']=True
        method,_,path=w.ROUTES[slot]
        connection.request(method,path,body,headers);o['request_completed_locally']=True
        o['phase']='RESPONSE';response=connection.getresponse();o['response_received']=True
        o['phase']='STATUS';status=response.status
        if type(status) is not int or not 100<=status<=599:
            o['code']='STATUS_INVALID';return
        o['status']=status
        if slot=='BUCKET_PRE' and status==404:
            summary=w.sanitize(slot,status,None);o.update(phase='COMPLETE',code='ACCEPTED',accepted=True);return
        if status!=200:
            o['code']={401:'HTTP_UNAUTHORIZED',403:'HTTP_FORBIDDEN',404:'HTTP_NOT_FOUND',429:'HTTP_RATE_LIMITED'}.get(status,
                'HTTP_REDIRECT' if 300<=status<=399 else 'HTTP_SERVER_ERROR' if status>=500 else 'HTTP_STATUS_UNEXPECTED');return
        o['phase']='CONTENT_TYPE';content_type=response.getheader('Content-Type','')
        o['content_type']='MISSING' if content_type=='' or content_type is None else 'JSON' if type(content_type) is str and content_type.split(';')[0].strip()=='application/json' else 'OTHER'
        if o['content_type']!='JSON':o['code']='CONTENT_TYPE_UNEXPECTED';return
        o['phase']='BODY';data=response.read(65537)
        if type(data) is not bytes:o['code']='BODY_TYPE_INVALID';return
        o['body_bytes']=min(len(data),65537)
        if len(data)>65536:o['code']='BODY_LIMIT_EXCEEDED';return
        o['phase']='JSON'
        try:raw=s.decode(data)
        except Exception:o['code']='JSON_INVALID';return
        o['phase']='PAYLOAD';issue=payload_diagnostic(slot,raw)
        if issue is not None:o['code'],o['field']=issue;return
        summary=w.sanitize(slot,status,raw)
        o.update(phase='COMPLETE',code='ACCEPTED',accepted=True)
    try:read_once()
    except Exception as error:o['code']=exception_code(error,o['phase'])
    finally:
        try:connection.close();o['close_code']='CLOSED'
        except Exception:
            o['close_code']='CLOSE_FAILED'
            if o['accepted']:o.update(phase='CLOSE',code='CLOSE_FAILURE',accepted=False)
    result={'diagnostic':o,'summary':summary if o['accepted'] else None}
    return validate_result(slot,result,source)


def simulate(slot,case):
    need(type(case) is FakeCase and slot in SLOTS)
    return observe(slot,_FakeConnection(case),'SIMULATED',{},s.canonical(w.BUCKET) if slot=='BUCKET_CREATE' else None)
