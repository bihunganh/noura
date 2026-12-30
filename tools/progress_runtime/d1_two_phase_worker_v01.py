"""Offline child integration. Provider keys are fixed fixtures created here only.

Production/live collection is deliberately absent, not selected by a flag.
"""
from dataclasses import asdict
from datetime import timedelta
import os
import sys
import threading
import time
from multiprocessing.connection import Client

import d1_two_phase_launcher_v01 as control

model = control.model
header = control.header
need = control.need
s = control.s
SYNTHETIC_KEYS = {'management': 'sbp_SYNTHETIC', 'storage': 'sb_secret_SYNTHETIC'}


class ParentHandle:
    """Hold a handle to this parent instance; PID reuse cannot renew it."""
    def __init__(self, pid):
        import ctypes as ct
        from ctypes import wintypes as wt
        need(os.name == 'nt' and type(pid) is int and pid > 0)
        self.ct = ct
        self.k = ct.WinDLL('kernel32', use_last_error=True)
        self.k.OpenProcess.argtypes = [wt.DWORD, wt.BOOL, wt.DWORD]
        self.k.OpenProcess.restype = wt.HANDLE
        self.k.WaitForSingleObject.argtypes = [wt.HANDLE, wt.DWORD]
        self.k.WaitForSingleObject.restype = wt.DWORD
        self.k.CloseHandle.argtypes = [wt.HANDLE]
        self.handle = self.k.OpenProcess(0x1000 | 0x100000, False, pid)
        need(bool(self.handle))
        self.DWORD = wt.DWORD

    def alive(self):
        return self.k.WaitForSingleObject(self.handle, 0) == 258  # WAIT_TIMEOUT; exit259 is still dead.

    def close(self):
        self.k.CloseHandle(self.handle)


class Worker:
    def __init__(self, binding, root, scope_sha, input_seal, controller_seal, parent_pid, *, origin=None):
        need(type(parent_pid) is int and parent_pid > 0 and parent_pid != os.getpid())
        need(binding.package_sha256 == s.digest(control.CAPSULE))
        need(binding.source_sha256 == control.sha(s.read(control.CAPSULE)['source_sha256']))
        self.clock = control.Clock()
        self.proofs = control.Proofs(root, binding, scope_sha)
        scope = self.proofs.input()
        now = self.clock.wall()
        need(s.stamp(scope['created_at']) <= now < s.stamp(scope['expires_at']))
        self.flow = model.PreparedInputFlow(binding, input_seal, controller_seal, worker_pid=os.getpid(),
                                            monotonic=self.clock.mono, wall=self.clock.wall)
        # The parent's absolute input scope is authoritative; spawn time never renews it.
        self.flow._created_wall = s.stamp(scope['created_at'])
        self.flow._deadline = self.clock.mono() + (s.stamp(scope['expires_at']) - now).total_seconds()
        self.input_seal, self.controller_seal = input_seal, controller_seal
        self.binding, self.parent_pid, self.origin = binding, parent_pid, origin
        self.sequence = 0
        self.nonces = set()
        self.bound = None
        self.transport = None
        self.used = set()
        self.finished = threading.Event()
        if origin is not None:
            wire = header.frozen.wire.Wire(SYNTHETIC_KEYS, test_origin=origin)
            wire.clear()

    def envelope(self, packet, peer):
        body = control.verify(packet, self.input_seal)
        need(set(body) == {'kind', 'binding', 'controller_pid', 'sequence', 'nonce', 'command', 'payload'})
        need(body['kind'] == 'OFFLINE_CONTROL_V01' and body['binding'] == asdict(self.binding))
        need(type(body['controller_pid']) is int and body['controller_pid'] == peer == self.parent_pid)
        need(type(body['sequence']) is int and body['sequence'] == self.sequence + 1 <= 256)
        need(model.nonce32(body['nonce']) and type(body['command']) is str and type(body['payload']) is dict)
        need(body['nonce'] not in self.nonces)
        need(body['command'] in {'HELLO', 'COLLECT_SYNTHETIC', 'STATUS', 'BIND', 'DISPATCH', 'ADVANCE_SYNTHETIC', 'FINISH'})
        self.proofs.input()
        need(self.flow.poll() not in model.TERMINAL)
        self.sequence += 1  # Consume before action, including failure. No replay/retry.
        self.nonces.add(body['nonce'])
        return body

    def execute(self, body):
        command, payload = body['command'], body['payload']
        if command == 'HELLO':
            need(not payload and self.sequence == 1)
            return {'kind': 'OFFLINE_WORKER_CONNECTED', 'worker_pid': os.getpid(), **control.FLAGS}
        if command == 'COLLECT_SYNTHETIC':
            need(not payload)
            # No reader/keys/env/argv/clipboard supplied by the controller. Never getpass.
            return self.flow.submit(SYNTHETIC_KEYS)
        if command == 'STATUS':
            need(set(payload) == {'challenge'})
            return self.flow.status(payload['challenge'], self.parent_pid)
        if command == 'ADVANCE_SYNTHETIC':
            need(set(payload) == {'seconds'})
            self.clock.advance(payload['seconds'])
            return {'kind': 'SYNTHETIC_CLOCK_ADVANCED', **control.FLAGS}
        if command == 'BIND':
            need(self.bound is None)
            admission = control.verify(payload, self.controller_seal)
            permit_sha, claim_sha = admission['owner_permit_sha256'], admission['claim_sha256']
            permit, _ = self.proofs.execution(permit_sha, claim_sha, now=self.clock.wall())
            need(permit['ready_status_sha256'] == admission['ready_status_sha256'])
            need(permit['issued_at'] == admission['issued_at'] and permit['expires_at'] == admission['expires_at'])
            result = self.flow.bind_execution(payload)
            self.bound = (permit_sha, claim_sha)
            return result
        if command == 'FINISH':
            need(set(payload) == {'claim_sha256'} and self.bound is not None)
            need(payload['claim_sha256'] == self.bound[1])
            self.proofs.execution(*self.bound, now=self.clock.wall())
            self.flow.finish(self.bound[1])
            self.finished.set()
            return {'kind': 'OFFLINE_WORKER_CONSUMED', **control.FLAGS}
        need(command == 'DISPATCH')
        need(set(payload) == {'slot', 'preflight_sha256'} and self.bound is not None)
        slot = payload['slot']
        need(type(slot) is str and slot in control.SLOTS and slot not in self.used)
        need(model.hex64(payload['preflight_sha256']))
        need(s.digest(self.proofs.path('preflight')) == payload['preflight_sha256'])
        self.proofs.preflight(self.proofs.read('preflight'), *self.bound, self.controller_seal, now=self.clock.wall())
        # Recheck package/file evidence immediately before even synthetic handoff.
        control.check_sources()
        need(self.flow.poll() == 'BOUND')
        self.proofs.execution(*self.bound, now=self.clock.wall())
        self.used.add(slot)
        if self.transport is None:
            with self.flow._lock:
                need(self.flow.poll() == 'BOUND' and self.flow._keys == SYNTHETIC_KEYS)
                need(header.check_keys(self.flow._keys)['accepted'])
                self.transport = header.frozen.wire.Wire(self.flow._keys, test_origin=self.origin or 'http://127.0.0.1:1')
                self.flow._keys.clear()  # Same-process handoff; keys never returned or serialized.
        if self.origin is None:
            self.transport.test_endpoint()
            if slot == 'REST_CONFIG_PRE':
                case = header.frozen.diagnostic.FakeCase(body=control.canonical({'db_schema': 'public,noura_progress_api', 'db_extra_search_path': 'public,extensions'}))
            elif slot == 'STORAGE_CONFIG_PRE':
                case = header.frozen.diagnostic.FakeCase(body=control.canonical({'fileSizeLimit': 10485760, 'capabilities': {'object_versioning': True}, 'migrationVersion': 'synthetic-current'}))
            else:
                case = header.frozen.diagnostic.FakeCase(status=404, body=b'')
            result = header.frozen.diagnostic.simulate(slot, case)
        else:
            result = self.transport.dispatch(slot)
        need(self.flow.poll() == 'BOUND')
        self.proofs.execution(*self.bound, now=self.clock.wall())
        # No late result after permit/input expiry or preflight modification.
        need(s.digest(self.proofs.path('preflight')) == payload['preflight_sha256'])
        self.proofs.preflight(self.proofs.read('preflight'), *self.bound, self.controller_seal, now=self.clock.wall())
        result = header.frozen.diagnostic.validate_result(slot, result, 'NUMERIC_LOOPBACK' if self.origin else 'SIMULATED')
        if not result['diagnostic']['accepted']:
            self.finished.set()
        return {'kind': 'OFFLINE_HANDOFF_OUTCOME_V01', 'binding': asdict(self.binding), 'permit_sha256': self.bound[0],
                'claim_sha256': self.bound[1], 'preflight_sha256': payload['preflight_sha256'], 'slot': slot,
                'result': result, **control.FLAGS}

    def handle(self, packet, peer):
        body = self.envelope(packet, peer)
        result = self.execute(body)
        return control.signed({'kind': 'OFFLINE_CONTROL_REPLY_V01', 'request_sha256': control.sha(body),
                               'worker_pid': os.getpid(), 'result': result}, self.input_seal)

    def clear(self):
        self.flow.cancel(self.binding.input_id)
        if self.transport is not None:
            self.transport.clear()


def worker_main(address, auth, input_seal, controller_seal, binding, root, scope_sha, parent_pid, origin):
    """Spawn target; fatal errors/EOF clear references and exit, never auto-restart."""
    sys.stdin = open(os.devnull, 'r')
    sys.stdout = sys.stderr = open(os.devnull, 'w')
    worker = connection = parent = None
    stop_monitor = threading.Event()
    try:
        control.check_sources()
        parent = ParentHandle(parent_pid)
        need(parent.alive())
        worker = Worker(model.Binding(**binding), root, scope_sha, input_seal, controller_seal, parent_pid, origin=origin)
        def monitor():
            terminal_at = None
            while not stop_monitor.wait(0.05):
                if not parent.alive():
                    worker.clear()
                    os._exit(75)  # Owned child only; no external PID kill.
                if worker.flow.poll() in model.TERMINAL:
                    terminal_at = terminal_at or time.monotonic()
                    if time.monotonic() - terminal_at > 0.2:
                        worker.clear()
                        os._exit(74)
        threading.Thread(target=monitor, daemon=True).start()
        connection = Client(address, family='AF_PIPE', authkey=auth)
        need(control.peer_pid(connection, server=False) == parent_pid)
        while not worker.finished.is_set():
            if not connection.poll(0.1):
                continue
            try:
                packet = control.decode(connection.recv_bytes(control.MAX_FRAME))
                response = worker.handle(packet, control.peer_pid(connection, server=False))
                connection.send_bytes(control.canonical(response))
            except Exception:
                # No arbitrary exception/input/result content persisted or sent.
                break
    except BaseException:
        pass
    finally:
        stop_monitor.set()
        if worker is not None:
            worker.clear()
        if connection is not None:
            connection.close()
        if parent is not None:
            parent.close()
