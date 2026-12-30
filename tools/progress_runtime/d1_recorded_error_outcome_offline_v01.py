"""Write-once synthetic error recorder. No live capability/claim compatibility."""
from dataclasses import dataclass
import hashlib
import hmac
import json
import os
from pathlib import Path
import re
import stat
import tempfile
from uuid import UUID

from d1_bucket_error_codec_offline_v01 import BucketError

SYNTHETIC_KEY = b'SYNTHETIC_ERROR_RECORDER_ONLY_NO_LIVE_AUTHORITY'
MAX_RECORD = 8192


def need(value):
    if not value:
        raise ValueError('OFFLINE_OUTCOME_REJECTED')


def canonical(value):
    return json.dumps(value, sort_keys=True, separators=(',', ':'), allow_nan=False).encode()


@dataclass(frozen=True)
class Binding:
    run_id: str
    slot: str
    request_sha256: str

    def __post_init__(self):
        need(type(self.run_id) is str and str(UUID(self.run_id)) == self.run_id)
        need(type(self.slot) is str and self.slot in {'BUCKET_PRE', 'BUCKET_POST', 'BUCKET_VERIFY', 'BUCKET_CREATE'})
        need(type(self.request_sha256) is str and re.fullmatch('[0-9a-f]{64}', self.request_sha256))

    def record(self):
        return {'run_id': self.run_id, 'slot': self.slot, 'request_sha256': self.request_sha256}


def decision(code, *, present=True, recorded=False, projection=None):
    return {'kind': 'NOURA_OFFLINE_ERROR_OUTCOME_DECISION_V01', 'code': code,
            'present': present, 'recorded': recorded, 'projection': projection, 'stop_normal': True,
            'live_allowed': False, 'mutation_allowed': False, 'retry_allowed': False,
            'runtime_gate': False}


def envelope(binding, projection):
    need(type(binding) is Binding and type(projection) is BucketError)
    need(binding.slot == projection.slot)
    body = {'kind': 'SYNTHETIC_BUCKET_ERROR_OUTCOME_V01',
            'binding': binding.record(), 'projection': projection.record()}
    return {'body': body, 'seal': hmac.new(SYNTHETIC_KEY, canonical(body), 'sha256').hexdigest()}


def classify(packet, binding):
    need(type(binding) is Binding)
    if packet is None: return decision('OUTCOME_MISSING', present=False)
    try:
        need(type(packet) is dict and set(packet) == {'body', 'seal'})
        body = packet['body']
        need(type(body) is dict and set(body) == {'kind', 'binding', 'projection'})
        need(body['kind'] == 'SYNTHETIC_BUCKET_ERROR_OUTCOME_V01')
        need(body['binding'] == binding.record())
        expected = hmac.new(SYNTHETIC_KEY, canonical(body), 'sha256').hexdigest()
        need(type(packet['seal']) is str and hmac.compare_digest(packet['seal'], expected))
        projection = BucketError.from_record(body['projection'])
        need(projection.slot == binding.slot)
        code = ('OUTCOME_RECORDED_HTTP_ERROR' if projection.http_status is not None and
                projection.http_status >= 400 else 'OUTCOME_RECORDED_PROTOCOL_REJECTION')
        return decision(code, recorded=True, projection=projection.record())
    except Exception:
        return decision('OUTCOME_INVALID')


class SyntheticRecorder:
    """Only accepts direct TEMP synthetic roots. Never old run/claim paths."""
    def __init__(self, directory, binding):
        self.root = Path(directory).resolve(strict=True)
        need(self.root.is_dir() and self.root.parent == Path(tempfile.gettempdir()).resolve())
        need(self.root.name.startswith('noura-d1-error-fix-SYNTHETIC-'))
        need(type(binding) is Binding)
        self.binding = binding
        self.path = self.root/'error-outcome.json'

    def persist(self, packet):
        result = classify(packet, self.binding)
        need(result['recorded'] is True)
        data = canonical(packet)
        need(len(data) <= MAX_RECORD)
        need(not self.path.is_symlink())
        # Exclusive creation: even a partial write is never silently removed.
        with self.path.open('xb') as stream:
            need(stream.write(data) == len(data))
            stream.flush()
            os.fsync(stream.fileno())
        return result  # Caller may ACK only after durable write, never before.

    def recover(self):
        if self.path.is_symlink(): return decision('OUTCOME_INVALID')
        if not self.path.exists(): return classify(None, self.binding)
        try:
            attributes = self.path.lstat()
            need(stat.S_ISREG(attributes.st_mode) and attributes.st_nlink == 1)
            with self.path.open('rb') as stream: data = stream.read(MAX_RECORD+1)
            need(len(data) <= MAX_RECORD)
            def pairs(items):
                result = {}
                for key, value in items:
                    need(key not in result)
                    result[key] = value
                return result
            packet = json.loads(data, object_pairs_hook=pairs,
                                parse_constant=lambda _: need(False))
            return classify(packet, self.binding)
        except Exception:
            return decision('OUTCOME_INVALID')
