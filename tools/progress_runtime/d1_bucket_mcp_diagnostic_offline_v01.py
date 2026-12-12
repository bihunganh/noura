"""Closed-run diagnosis only. No live client, credential reader or execution gate."""
import json
from pathlib import Path
import tempfile
from unittest.mock import patch

import d1_https_diagnostic_v03 as frozen


class FakeResponse:
    def __init__(self, status, body):
        self.status = status
        self.body = body
        self.body_reads = 0
        self.header_reads = 0

    def getheader(self, name, default=None):
        self.header_reads += 1
        return 'application/json' if name == 'Content-Type' else default

    def read(self, size):
        self.body_reads += 1
        return self.body[:size]


class FakeConnection:
    def __init__(self, response):
        self.response = response
        self.requests = 0
        self.closed = False

    def connect(self):
        pass

    def request(self, method, path, body, headers):
        self.requests += 1

    def getresponse(self):
        return self.response

    def close(self):
        self.closed = True


def replay_frozen_status(status, body, slot='BUCKET_PRE'):
    """Exercise the actual frozen recorder with a socket-free response object."""
    if type(body) is not bytes:
        raise ValueError('Synthetic bytes required')
    response = FakeResponse(status, body)
    connection = FakeConnection(response)
    result = frozen.observe(slot, connection, 'SIMULATED', {})
    return {
        'result': result,
        'body_reads': response.body_reads,
        'header_reads': response.header_reads,
        'synthetic_requests': connection.requests,
        'closed': connection.closed,
        'DEV_requests': 0,
    }


def bucket_facts(outcome, evaluation):
    """Describe retained evidence without granting absence/write/retry authority."""
    d = outcome['body']['result']['diagnostic']
    observed = d['connection_established'] and d['response_received']
    return {
        'kind': 'CLOSED_BUCKET_DIAGNOSIS_ONLY',
        'HTTP_status': d['status'],
        'response_observed': bool(observed),
        'connection_missing_explains_this_response': False if observed else None,
        'body_available_in_retained_evidence': d['body_bytes'] is not None,
        'content_type_was_observed': d['content_type'] != 'UNKNOWN',
        'outcome_present': True,
        'evaluation': evaluation,
        'missing_outcome_label_supported': False,
        'bucket_absence_proven_by_HTTP_status_only': False,
        'key_invalid_proven': False,
        'root_cause': 'UNDETERMINED_WITHOUT_ERROR_BODY',
        'live_allowed': False,
        'mutation_allowed': False,
        'retry_allowed': False,
    }


def mcp_retained_facts(error):
    """No inference of HTTP status, token expiry, app login or network cause."""
    if type(error) is not dict or error != {
        'name': 'Error', 'message': 'Failed to check user auth status'
    }:
        raise ValueError('Expected exact retained allowlisted error')
    return {
        'kind': 'CLOSED_MCP_DIAGNOSIS_ONLY',
        'safe_code': 'MCP_AUTH_STATUS_CHECK_FAILED',
        'HTTP_status_known': False,
        'project_management_delivery_proven': False,
        'app_Auth_operation': False,
        'expired_token_proven': False,
        'network_loss_proven': False,
        'key_invalid_proven': False,
        'live_allowed': False,
        'reauth_allowed': False,
        'retry_allowed': False,
    }


def replay_rejected_outcome_branch(*, through_bridge):
    """Frozen failure branch only; fake verifier/RPC, isolated synthetic TEMP.

    This does not exercise or grant production admission/binding authority.
    """
    import d1_private_input_v04_retry1 as bridge
    d = bridge.d
    with tempfile.TemporaryDirectory(prefix='noura-d1-error-SYNTHETIC-') as value:
        root = Path(value).resolve()
        assert root.parent == Path(tempfile.gettempdir()).resolve()
        assert root.name.startswith('noura-d1-error-SYNTHETIC-')
        b = object.__new__(d.Broker)
        b.root = root
        b.key = b'SYNTHETIC_DIAG_SEAL_NOT_AUTHORITY_'
        b.http_context = lambda slot: {}
        b._packet = lambda slot, packet, freshness=False: packet['body']
        requests, rejects = [], []
        b.request = lambda slot: requests.append(slot)
        b.reject = lambda slot: rejects.append(slot)
        packet = {'body': {'result': {'diagnostic': {'accepted': False}, 'summary': None}}}
        d.write(root/'BUCKET_PRE.worker-outcome.json', packet)
        caught = None
        if through_bridge:
            with patch.object(d.Broker, 'open', return_value=b), \
                    patch.object(bridge, 'Context', return_value=object()), \
                    patch.object(bridge, 'rpc', return_value=packet) as rpc, \
                    patch.object(d, 'require_input_binding', side_effect=AssertionError('NO_REBIND')) as rebind:
                try:
                    bridge.http_slot({}, 'BUCKET_PRE')
                except Exception as error:
                    caught = error
                transport_calls = rpc.call_count
                rebind.assert_not_called()
        else:
            try:
                b.accept_http_outcome('BUCKET_PRE', packet)
            except Exception as error:
                caught = error
            transport_calls = 0
        assert caught is not None
        result = {
            'exception_class': type(caught).__name__,
            'phase': getattr(caught, 'phase', None),
            'code': getattr(caught, 'code', None),
            'evaluation': json.loads((root/'BUCKET_PRE.http-evaluation.json').read_text())['body']['code'],
            'durable_worker_outcome_exists': (root/'BUCKET_PRE.worker-outcome.json').exists(),
            'accepted_envelope_file_exists': (root/'BUCKET_PRE.http-outcome.json').exists(),
            'request_reservations': len(requests),
            'fake_RPC_calls': transport_calls,
            'rejection_calls': len(rejects),
            'real_AUTH_or_binding_proof': False,
            'DEV_requests': 0,
        }
        assert root.parent == Path(tempfile.gettempdir()).resolve()
        assert root.name.startswith('noura-d1-error-SYNTHETIC-')
        return result


def synthetic_report():
    bodies = {
        'legacy_missing': {'statusCode': '404', 'code': 'NoSuchBucket', 'error': 'Bucket not found'},
        'invalid_jwt': {'statusCode': '401', 'code': 'InvalidJWT', 'message': 'synthetic invalid token'},
        'bad_request': {'statusCode': '400', 'code': 'InvalidRequest', 'message': 'synthetic invalid request'},
    }
    replays = {name: replay_frozen_status(400, json.dumps(body).encode())
               for name, body in bodies.items()}
    retained = [json.dumps(value['result'], sort_keys=True) for value in replays.values()]
    return {
        'kind': 'SYNTHETIC_RECORDER_REPLAY_NOT_DEV_PROOF',
        'distinct_candidate_bodies': len(bodies),
        'identical_retained_observation': len(set(retained)) == 1,
        'all_error_body_reads': [value['body_reads'] for value in replays.values()],
        'all_error_header_reads': [value['header_reads'] for value in replays.values()],
        'replays': replays,
        'DEV_requests': 0,
        'Auth': 0,
        'mutation_allowed': False,
    }


if __name__ == '__main__':
    print(json.dumps(synthetic_report(), sort_keys=True))
