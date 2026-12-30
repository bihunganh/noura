"""Small D2 binding to EXISTING fixed-route HTTPS observers. No key UI/launcher.

Caller owns exact-project TLS, fresh D2 owner admission and durable single-use
claim/slot recording. Mandatory callbacks have no permissive default. Importing
or checking this adapter creates no socket, credential prompt or DEV operation.
"""
import http.client
import json
import math
import re
import ssl
import d1_https_diagnostic_v03 as observer
from d1_bucket_error_observer_adapter import observe_bucket_read
import media_dev_d2_package as package


def observe(slot, connection, headers, *, source, admit, record_intent, root=package.ROOT):
    try:
        value = package.check(root)
        request = package.request_arguments(slot, root)
        if request['tool'] != 'private_https' or not callable(admit) or not callable(record_intent):
            raise ValueError()
        args = request['arguments']
        if observer.w.ROUTES[slot] != (args['method'], args['host'], args['path']):
            raise ValueError()
        if source not in ('SIMULATED', 'FIXED_TLS'):
            raise ValueError()
        if source == 'FIXED_TLS':
            context = getattr(connection, '_context', None)
            if (not isinstance(connection, http.client.HTTPSConnection)
                    or connection.host != args['host'] or connection.port != 443
                    or context is None or not context.check_hostname
                    or context.verify_mode != ssl.CERT_REQUIRED
                    or getattr(connection, '_tunnel_host', None) is not None
                    or not isinstance(connection.timeout, (float,int))
                    or not math.isfinite(connection.timeout) or not 0<connection.timeout<=15):
                raise ValueError()
        if not isinstance(headers, dict) or not headers or any(
                not isinstance(v, str) or len(v)>4096 or '\r' in v or '\n' in v
                for v in headers.values()):
            raise ValueError()
        headers = dict(headers)
        normalized = {k.lower():v for k,v in headers.items()}
        if len(normalized)!=len(headers) or set(normalized)-{'authorization','apikey','content-type','cache-control'}:
            raise ValueError()
        if args['host']=='api.supabase.com':
            if 'apikey' in normalized or not re.fullmatch(r'Bearer sbp_[A-Za-z0-9_-]+',normalized.get('authorization','')):
                raise ValueError()
        elif 'authorization' in normalized or not re.fullmatch(r'sb_secret_[A-Za-z0-9_-]+',normalized.get('apikey','')):
            raise ValueError()
        if slot=='BUCKET_CREATE' and normalized.get('content-type')!='application/json':
            raise ValueError()
        manifest_sha = package.sha((root / package.MANIFEST).read_bytes())
        # Admission must bind a NEW owner grant/claim to this immutable D2
        # manifest/slot, never an old D1 capability or decoded caller assertion.
        if admit(manifest_sha, slot) is not True:
            raise ValueError()
        if record_intent(manifest_sha, slot, request) is not True:
            raise ValueError()
    except Exception:
        raise ValueError('D2_PRIVATE_ADMISSION_REJECTED_NO_REQUEST') from None
    body = None if args['body'] is None else json.dumps(args['body'], separators=(',', ':'))
    if slot in ('BUCKET_PRE', 'BUCKET_POST'):
        observed = observe_bucket_read(slot, connection, source, headers)
        projection = observed['bucket_error']
        # Keep old transport verdict and actual HTTP status. A NEW D2 decision
        # may use the typed projection; it never rewrites old D1 observations.
        missing = bool(slot == 'BUCKET_PRE' and projection
            and projection.get('parse_status') == 'PARSED_CODE'
            and projection.get('error_code') == 'NoSuchBucket'
            and projection.get('semantic_status') == 404
            and projection.get('http_status') in (400,404)
            and projection.get('raw_retained') is False)
        return {'existing_observation': observed, 'D2_missing_bucket_prerequisite': missing,
                'deployment_authorized_by_observation': False, 'automatic_retry': False}
    return {'existing_observation': observer.observe(slot, connection, source, headers, body),
            'deployment_authorized_by_observation': False, 'automatic_retry': False}
