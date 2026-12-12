"""Separate OFFLINE launcher: real child/Windows IPC, fixed synthetic keys only.

No real-key reader, hosted transport, SQL, Auth or Storage creation entrypoint.
Input/control sealing capabilities cross the spawn channel; provider keys do not.
"""
import argparse
from dataclasses import asdict
from datetime import datetime, timezone, timedelta
import hashlib
import hmac
import json
import multiprocessing as mp
from multiprocessing.connection import Listener
import os
from pathlib import Path
import secrets
import tempfile
import time

import d1_input_stage_offline_v01 as model

header = model.header
s = model.s
need = header.need
ROOT = header.ROOT
CAPSULE = ROOT / 'docs/m3/PROGRESS_M3_D1_TWO_PHASE_LAUNCHER_V01_SOURCE_CAPSULE_20261208.json'
INPUTS = {
    'tools/progress_runtime/d1_two_phase_launcher_v01.py',
    'tools/progress_runtime/d1_two_phase_worker_v01.py',
    'tools/progress_runtime/test_d1_two_phase_launcher_v01.py',
    'tools/progress_runtime/test_d1_two_phase_worker_v01.py',
    'docs/m3/PROGRESS_M3_D1_TWO_PHASE_LAUNCHER_V01_CONTRACT_20261208.txt',
}
MODE = 'SYNTHETIC_OFFLINE_ONLY'
PREFIX = 'noura-m3-two-phase-SYNTHETIC-'
SLOTS = ('REST_CONFIG_PRE', 'STORAGE_CONFIG_PRE', 'BUCKET_PRE')
FLAGS = {'live_allowed': False, 'provider_verified': False,
         'mutation_permitted': False, 'runtime_gate': False}
MAX_FRAME = 131072


def check_sources():
    old = header.check_sources()
    c = s.read(CAPSULE)
    need(c['kind'] == 'NOURA_TWO_PHASE_LAUNCHER_V01_OFFLINE_CAPSULE')
    need(c['live_allowed'] is False and c['input_collection_approved'] is False)
    need(c['runtime_gate'] is False and c['new_timing_live_approved'] is False)
    need(set(c['source_sha256']) == INPUTS and len(c['protected_source_sha256']) == 761)
    need(INPUTS.isdisjoint(c['protected_source_sha256']))
    prior_rel = 'docs/m3/PROGRESS_M3_D1_INPUT_STAGE_V01_OFFLINE_20261208.receipt.json'
    prior = s.read(ROOT / prior_rel)
    expected = {**old['protected_source_sha256'], **prior['outputs_sha256'], prior_rel: s.digest(ROOT / prior_rel)}
    need(c['protected_source_sha256'] == expected)
    need(c['D1v04_run_files_sha256'] == old['D1v04_run_files_sha256'])
    need(c['D1v04_run_root'] == old['D1v04_run_root'])
    for rel, value in {**c['source_sha256'], **c['protected_source_sha256']}.items():
        path = (ROOT / rel).resolve()
        need(path.is_relative_to(ROOT.resolve()) and s.digest(path) == value)
    return c


def canonical(value):
    return json.dumps(value, sort_keys=True, separators=(',', ':'), allow_nan=False).encode('utf-8')


def decode(raw):
    def pairs(items):
        out = {}
        for key, value in items:
            need(key not in out)
            out[key] = value
        return out
    need(type(raw) is bytes and 0 < len(raw) <= MAX_FRAME)
    try:
        return json.loads(raw, object_pairs_hook=pairs,
                          parse_constant=lambda _: need(False))
    except Exception:
        raise header.SafeError() from None


def sha(value):
    return hashlib.sha256(canonical(value)).hexdigest()


def signed(body, seal):
    return {'body': body, 'seal': hmac.new(seal, canonical(body), 'sha256').hexdigest()}


def verify(packet, seal):
    need(type(packet) is dict and set(packet) == {'body', 'seal'})
    need(type(packet['body']) is dict and type(packet['seal']) is str)
    need(len(canonical(packet)) <= MAX_FRAME)
    need(hmac.compare_digest(packet['seal'], hmac.new(seal, canonical(packet['body']), 'sha256').hexdigest()))
    return packet['body']


def peer_pid(connection, *, server):
    """Kernel pipe peer PID, never the self-reported PID in JSON."""
    need(os.name == 'nt')
    import ctypes as ct
    from ctypes import wintypes as wt
    kernel = ct.WinDLL('kernel32', use_last_error=True)
    fn = getattr(kernel, 'GetNamedPipeClientProcessId' if server else 'GetNamedPipeServerProcessId')
    fn.argtypes = [wt.HANDLE, ct.POINTER(wt.ULONG)]
    fn.restype = wt.BOOL
    pid = wt.ULONG()
    need(fn(connection.fileno(), ct.byref(pid)) and pid.value > 0)
    return pid.value


class Clock:
    """Real monotonic clock plus explicit synthetic offset; never edits OS clock."""
    def __init__(self):
        self.offset = 0

    def mono(self):
        return time.monotonic() + self.offset

    def wall(self):
        return datetime.now(timezone.utc) + timedelta(seconds=self.offset)

    def advance(self, seconds):
        need(type(seconds) is int and 0 <= seconds <= 7200)
        self.offset += seconds


def checked_root(path):
    path = Path(path)
    need(path.is_absolute() and not path.is_symlink())
    resolved = path.resolve()
    need(resolved.parent == Path(tempfile.gettempdir()).resolve())
    need(resolved.name.startswith(PREFIX))
    return resolved


class Proofs:
    """Only labeled synthetic metadata; exclusive fsynced one-shot artifacts."""
    def __init__(self, root, binding, scope_sha):
        self.root = checked_root(root)
        need(type(binding) is model.Binding and model.hex64(scope_sha))
        self.binding, self.scope_sha = binding, scope_sha

    def path(self, name):
        need(name in {'input', 'permit', 'claim', 'preflight', *SLOTS})
        return self.root / ('SYNTHETIC-' + name + '.json')

    def write(self, name, value):
        raw = canonical(value)
        need(len(raw) <= MAX_FRAME)
        with self.path(name).open('xb') as out:
            out.write(raw)
            out.flush()
            os.fsync(out.fileno())
        return s.digest(self.path(name))

    def read(self, name):
        with self.path(name).open('rb') as stream:
            return decode(stream.read(MAX_FRAME + 1))

    def context(self):
        return {'binding': asdict(self.binding), 'mode': MODE, **FLAGS}

    def input(self):
        value = self.read('input')
        need(s.digest(self.path('input')) == self.scope_sha)
        need(set(value) == {'kind', 'created_at', 'expires_at', *self.context()})
        need(value == {'kind': 'SYNTHETIC_INPUT_ONLY_SCOPE', **self.context(),
                       'created_at': value['created_at'], 'expires_at': value['expires_at']})
        start, end = s.stamp(value['created_at']), s.stamp(value['expires_at'])
        need(timedelta(0) < end - start <= timedelta(seconds=model.INPUT_HOLD_SECONDS))
        return value

    def execution(self, permit_sha, claim_sha, *, now):
        scope = self.input()
        need(model.hex64(permit_sha) and model.hex64(claim_sha))
        need(s.digest(self.path('permit')) == permit_sha and s.digest(self.path('claim')) == claim_sha)
        permit, claim = self.read('permit'), self.read('claim')
        base = self.context()
        need(set(permit) == {'kind', 'input_sha256', 'issued_at', 'expires_at', 'ready_status_sha256', *base})
        need(permit == {'kind': 'SYNTHETIC_EXECUTION_PERMIT_NOT_OWNER_START', **base,
                       'input_sha256': self.scope_sha, 'issued_at': permit['issued_at'],
                       'expires_at': permit['expires_at'], 'ready_status_sha256': permit['ready_status_sha256']})
        need(model.hex64(permit['ready_status_sha256']))
        issued, end = s.stamp(permit['issued_at']), s.stamp(permit['expires_at'])
        need(s.stamp(scope['created_at']) <= issued <= now < end <= s.stamp(scope['expires_at']))
        need(timedelta(0) < end - issued <= timedelta(seconds=model.EXECUTION_MAX_SECONDS))
        need(set(claim) == {'kind', 'input_sha256', 'permit_sha256', 'nonce', *base})
        need(claim == {'kind': 'SYNTHETIC_EXECUTION_CLAIM_NOT_LIVE', **base,
                       'input_sha256': self.scope_sha, 'permit_sha256': permit_sha, 'nonce': claim['nonce']})
        need(model.nonce32(claim['nonce']))
        return permit, claim

    def preflight(self, packet, permit_sha, claim_sha, seal, *, now):
        self.execution(permit_sha, claim_sha, now=now)
        value = verify(packet, seal)
        need(set(value) == {'kind', 'permit_sha256', 'claim_sha256', 'observed_at', *self.context()})
        need(value == {'kind': 'SYNTHETIC_IPC_PRECONDITIONS_NOT_D1_AUDIT', **self.context(),
                       'permit_sha256': permit_sha, 'claim_sha256': claim_sha, 'observed_at': value['observed_at']})
        need(timedelta(0) <= now - s.stamp(value['observed_at']) <= timedelta(seconds=model.PREFLIGHT_MAX_SECONDS))
        permit, _ = self.execution(permit_sha, claim_sha, now=now)
        need(s.stamp(value['observed_at']) >= s.stamp(permit['issued_at']))
        return value


class OfflineLauncher:
    """One worker per fixture scope. Does not collect keys or retry a worker."""
    def __init__(self, *, test_origin=None):
        need(os.name == 'nt')
        check_sources()
        if test_origin is not None:
            # Frozen numeric-loopback parser, fixed synthetic keys checked again in child.
            w = header.frozen.wire.Wire({'management': 'sbp_SYNTHETIC', 'storage': 'sb_secret_SYNTHETIC'}, test_origin=test_origin)
            w.clear()
        self.clock = Clock()
        self._origin = test_origin
        self.binding = model.Binding(str(s.uuid.uuid4()), str(s.uuid.uuid4()), s.digest(CAPSULE), sha(s.read(CAPSULE)['source_sha256']))
        self._temporary = tempfile.TemporaryDirectory(prefix=PREFIX)
        self.root = checked_root(self._temporary.name)
        self._input_seal, self._controller_seal, self._auth = (secrets.token_bytes(32) for _ in range(3))
        self.sequence, self._latest, self._bound = 0, None, None
        self._closed = False
        self.connection, self.child = None, None
        created = self.clock.wall()
        scope = {'kind': 'SYNTHETIC_INPUT_ONLY_SCOPE', 'binding': asdict(self.binding), 'mode': MODE,
                 'created_at': created.isoformat(), 'expires_at': (created + timedelta(seconds=model.INPUT_HOLD_SECONDS)).isoformat(), **FLAGS}
        raw = canonical(scope)
        self.proofs = Proofs(self.root, self.binding, hashlib.sha256(raw).hexdigest())
        self.proofs.write('input', scope)
        address = r'\\.\pipe\NouraM3Offline-' + secrets.token_hex(16)
        self._listener = Listener(address, family='AF_PIPE', authkey=self._auth)
        from d1_two_phase_worker_v01 import worker_main
        self.child = mp.get_context('spawn').Process(target=worker_main, args=(address, self._auth,
            self._input_seal, self._controller_seal, asdict(self.binding), str(self.root), self.proofs.scope_sha, os.getpid(), test_origin), daemon=True)
        try:
            self.child.start()
            # Accept/auth can block: keep it off the caller and bound startup.
            import threading
            import queue
            completed = queue.Queue(maxsize=1)
            def accept():
                try:completed.put(self._listener.accept())
                except BaseException:completed.put(None)
            threading.Thread(target=accept, daemon=True).start()
            try:
                self.connection = completed.get(timeout=15)
                need(self.connection is not None)
            finally:
                self._listener.close()
            need(peer_pid(self.connection, server=True) == self.child.pid)
            hello = self._exchange('HELLO', {})
            need(hello == {'kind': 'OFFLINE_WORKER_CONNECTED', 'worker_pid': self.child.pid, **FLAGS})
        except Exception:
            self.close()
            raise header.SafeError() from None

    def __repr__(self):
        return '<OfflineLauncher SYNTHETIC_ONLY no provider credentials in controller>'

    def _exchange(self, command, payload):
        try:
            need(not self._closed and self.child.is_alive())
            need(peer_pid(self.connection, server=True) == self.child.pid)
            self.sequence += 1
            body = {'kind': 'OFFLINE_CONTROL_V01', 'binding': asdict(self.binding), 'controller_pid': os.getpid(),
                    'sequence': self.sequence, 'nonce': secrets.token_hex(16), 'command': command, 'payload': payload}
            packet = signed(body, self._input_seal)
            self.connection.send_bytes(canonical(packet))
            need(self.connection.poll(20))
            response = verify(decode(self.connection.recv_bytes(MAX_FRAME)), self._input_seal)
            need(set(response) == {'kind', 'request_sha256', 'worker_pid', 'result'})
            need(response['kind'] == 'OFFLINE_CONTROL_REPLY_V01' and response['request_sha256'] == sha(body))
            need(type(response['worker_pid']) is int and response['worker_pid'] == self.child.pid)
            result = response['result']
            need(type(result) is dict and result.get('kind') != 'OFFLINE_CHANNEL_REJECTED')
            return result
        except Exception:
            self.close()
            raise header.SafeError() from None

    def collect_synthetic(self):
        try:
            value = self._exchange('COLLECT_SYNTHETIC', {})
            header.encode(value)
            need(value['accepted'] is True)
            return value
        except Exception:
            self.close()
            raise header.SafeError() from None

    def status(self):
        try:
            nonce = secrets.token_hex(16)
            packet = self._exchange('STATUS', {'challenge': nonce})
            verified = model.verify_status(packet, self.binding, nonce, worker_pid=self.child.pid,
                                          controller_pid=os.getpid(), input_seal=self._input_seal, now=self.clock.wall())
            self._latest = (packet, verified, self.clock.mono()) if verified['ready'] else None
            return packet
        except Exception:
            self.close()
            raise header.SafeError() from None

    def bind_execution(self):
        try:
            check_sources()
            need(self._latest is not None and self._bound is None)
            status, verified, at = self._latest
            need(0 <= self.clock.mono() - at <= model.LOCAL_READY_MAX_SECONDS)
            now = self.clock.wall()
            end = min(now + timedelta(seconds=model.EXECUTION_MAX_SECONDS), s.stamp(verified['input_expires_at']))
            permit = {'kind': 'SYNTHETIC_EXECUTION_PERMIT_NOT_OWNER_START', **self.proofs.context(),
                      'input_sha256': self.proofs.scope_sha, 'issued_at': now.isoformat(), 'expires_at': end.isoformat(),
                      'ready_status_sha256': verified['ready_status_sha256']}
            need(now < end)
            permit_sha = self.proofs.write('permit', permit)
            claim_sha = self.proofs.write('claim', {'kind': 'SYNTHETIC_EXECUTION_CLAIM_NOT_LIVE', **self.proofs.context(),
                'input_sha256': self.proofs.scope_sha, 'permit_sha256': permit_sha, 'nonce': secrets.token_hex(16)})
            admission = {'kind': 'D1_EXECUTION_BINDING_OFFLINE_MODEL_V01', 'binding': asdict(self.binding),
                'worker_pid': self.child.pid, 'controller_pid': os.getpid(), 'challenge': status['body']['challenge'],
                'ready_status_sha256': verified['ready_status_sha256'], 'claim_sha256': claim_sha, 'owner_permit_sha256': permit_sha,
                'issued_at': now.isoformat(), 'expires_at': end.isoformat(), 'source': 'SYNTHETIC_OFFLINE', 'live_allowed': False, 'runtime_gate': False}
            result = self._exchange('BIND', signed(admission, self._controller_seal))
            need(result == {'kind': 'D1_EXECUTION_BINDING_MODEL_RESULT_V01', 'bound': True, 'backend_read_allowed': False, **FLAGS})
            self._bound = (permit_sha, claim_sha)
            self._latest = None
            return result
        except Exception:
            self.close()
            raise header.SafeError() from None

    def preflight(self):
        try:
            need(self._bound is not None)
            permit_sha, claim_sha = self._bound
            body = {'kind': 'SYNTHETIC_IPC_PRECONDITIONS_NOT_D1_AUDIT', **self.proofs.context(),
                    'permit_sha256': permit_sha, 'claim_sha256': claim_sha, 'observed_at': self.clock.wall().isoformat()}
            packet = signed(body, self._controller_seal)
            self.proofs.preflight(packet, *self._bound, self._controller_seal, now=self.clock.wall())
            return self.proofs.write('preflight', packet)
        except Exception:
            self.close()
            raise header.SafeError() from None

    def dispatch(self, slot):
        try:
            check_sources()
            need(slot in SLOTS and self._bound is not None)
            pre_sha = s.digest(self.proofs.path('preflight'))
            value = self._exchange('DISPATCH', {'slot': slot, 'preflight_sha256': pre_sha})
            need(set(value) == {'kind', 'binding', 'permit_sha256', 'claim_sha256', 'preflight_sha256', 'slot', 'result', *FLAGS})
            need(value == {'kind': 'OFFLINE_HANDOFF_OUTCOME_V01', 'binding': asdict(self.binding),
                          'permit_sha256': self._bound[0], 'claim_sha256': self._bound[1], 'preflight_sha256': pre_sha,
                          'slot': slot, 'result': value['result'], **FLAGS})
            source = value['result']['diagnostic']['source']
            need(source == ('NUMERIC_LOOPBACK' if self._origin else 'SIMULATED'))
            header.frozen.diagnostic.validate_result(slot, value['result'], source)
            self.proofs.write(slot, value)
            if not value['result']['diagnostic']['accepted']:
                self.close()
            return value
        except Exception:
            self.close()
            raise header.SafeError() from None

    def advance_synthetic_clock(self, seconds):
        try:
            value = self._exchange('ADVANCE_SYNTHETIC', {'seconds': seconds})
            need(value == {'kind': 'SYNTHETIC_CLOCK_ADVANCED', **FLAGS})
            self.clock.advance(seconds)
        except Exception:
            self.close()
            raise header.SafeError() from None

    def finish(self):
        try:
            need(self._bound is not None)
            result = self._exchange('FINISH', {'claim_sha256': self._bound[1]})
            need(result == {'kind': 'OFFLINE_WORKER_CONSUMED', **FLAGS})
            self.child.join(2)
            need(not self.child.is_alive() and self.child.exitcode == 0)
        finally:
            self.close()

    def close(self):
        if self._closed:
            return
        self._closed = True
        if self.connection is not None:
            self.connection.close()
        if self.child is not None and self.child.pid is not None:
            self.child.join(2)
            if self.child.is_alive():
                self.child.terminate()
                self.child.join(2)
            need(not self.child.is_alive())
        if hasattr(self, '_listener'):
            self._listener.close()
        if hasattr(self, '_temporary'):
            checked_root(self.root)  # Verify exact owned temporary target before recursive cleanup.
            self._temporary.cleanup()

    def __enter__(self):
        return self

    def __exit__(self, *_):
        self.close()


def main(argv=None):
    class Quiet(argparse.ArgumentParser):
        def error(self, _):
            self.exit(2, 'TWO_PHASE_OFFLINE_ARGUMENT_REJECTED_REDACTED\n')
    parser = Quiet()
    parser.add_argument('--check', action='store_true')
    parser.parse_args(argv)
    try:
        check_sources()
        print(canonical({'status': 'TWO_PHASE_OFFLINE_SOURCE_CHECK_PASS', 'DEV_calls': 0,
                         'real_input_enabled': False, **FLAGS}).decode())
        return 0
    except Exception:
        print('TWO_PHASE_OFFLINE_STOP_REDACTED_NO_RETRY')
        return 2


if __name__ == '__main__':
    raise SystemExit(main())
