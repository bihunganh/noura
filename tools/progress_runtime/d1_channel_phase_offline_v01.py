"""Small allowlisted channel diagnostics; no exception messages or authority."""
import json
import time

PHASES = {'SOURCE', 'CONNECT', 'FRAME', 'BINDING', 'TRANSPORT', 'OUTCOME', 'CLOSE'}
CODES = {'OK', 'SOURCE_REJECTED', 'RPC_CONNECT_TIMEOUT', 'RPC_CONNECT_FAILED',
         'RPC_READ_TIMEOUT', 'FRAME_REJECTED', 'PEER_REJECTED', 'BINDING_REJECTED',
         'TRANSPORT_UNAVAILABLE', 'OUTCOME_RECORDED', 'OUTCOME_RECOVERED',
         'OUTCOME_UNAVAILABLE', 'CLOSE_ACK', 'INTERNAL_REJECTED'}


class ChannelRejected(Exception):
    def __init__(self, phase, code):
        self.phase, self.code = phase, code
        super().__init__('D1_CHANNEL_REJECTED')


def record(phase, code, started):
    if type(phase) is not str or type(code) is not str or phase not in PHASES or code not in CODES:
        raise ChannelRejected('FRAME', 'FRAME_REJECTED')
    value = {'kind': 'D1_CHANNEL_PHASE_V01', 'phase': phase, 'code': code,
             'elapsed_ms': max(0, min(86400000, int((time.monotonic() - started) * 1000))),
             'provider_verified': False, 'mutation_permitted': False, 'runtime_gate': False}
    return validate(value)


def validate(value):
    keys = {'kind', 'phase', 'code', 'elapsed_ms', 'provider_verified', 'mutation_permitted', 'runtime_gate'}
    if (type(value) is not dict or set(value) != keys or value['kind'] != 'D1_CHANNEL_PHASE_V01'
            or type(value['phase']) is not str or type(value['code']) is not str
            or value['phase'] not in PHASES or value['code'] not in CODES
            or type(value['elapsed_ms']) is not int or not 0 <= value['elapsed_ms'] <= 86400000
            or any(value[k] is not False for k in ('provider_verified', 'mutation_permitted', 'runtime_gate'))):
        raise ChannelRejected('FRAME', 'FRAME_REJECTED')
    return value


def encode(value):
    return json.dumps(validate(value), sort_keys=True, separators=(',', ':'), allow_nan=False).encode()
