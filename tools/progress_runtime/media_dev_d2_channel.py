"""Prepared D2 binding, not a live launcher or grant issuer.

Reuses hidden input, fixed HTTPS observers, signed frames and exclusive/fsynced
records. Import/--check never prompts, connects, creates a claim or calls MCP.
Provider credentials exist only in PrivateWorker; they never cross IPC.
"""
from copy import deepcopy
from datetime import datetime, timedelta, timezone
import hashlib
import http.client
import json
import math
import os
from pathlib import Path
import re
import secrets
import ssl
import subprocess
import threading
import time
import uuid

import media_dev_d2_package as package
import media_dev_d2_https as https
from d1_private_input_v04_retry1 import private_keys
from d1_two_phase_worker_v01 import ParentHandle
from d1_two_phase_launcher_v01 import canonical, decode, signed, verify, peer_pid
from d1_source_pass_offline_v01 import VerifiedSources
from sr2_activation_v2 import write_new
from d1_readonly_recorder_offline_v01 import unwrap
import d1_readonly_preflight_offline_v01 as preflight

ROOT = package.ROOT
PACKET = 'docs/m3/PROGRESS_M3_DEV_D2_CHANNEL_PACKET_20261210.json'
BASE_PINS = 'docs/m3/PROGRESS_M3_DEV_D2_SOURCE_PINS_20261210.json'
BLUEPRINT = 'docs/m3/PROGRESS_M3_D1_CATALOG_BLUEPRINT_20261208.json'
SLOTS = ('PROJECT_PRE', 'NAMESPACE_PRE', 'AUDIT_PRE', 'REST_CONFIG_PRE',
         'STORAGE_CONFIG_PRE', 'BUCKET_PRE', 'APPLY_BUNDLE', 'BUCKET_CREATE',
         'PROJECT_POST', 'NAMESPACE_POST', 'AUDIT_POST', 'REST_CONFIG_POST',
         'STORAGE_CONFIG_POST', 'BUCKET_POST')
POST = SLOTS[8:]
HTTP = frozenset(SLOTS[3:6] + ('BUCKET_CREATE',) + SLOTS[11:])
FAILURES = {'OUTCOME_UNAVAILABLE', 'OBSERVATION_REJECTED', 'CHANNEL_REJECTED',
            'CANCELLED', 'EXPIRED', 'CLOCK_FAILED', 'PARENT_GONE'}
FLAGS = {'runtime_gate': False, 'automatic_retry': False, 'deployment_pass': False}


class Rejected(Exception):
    def __init__(self): super().__init__('D2_CHANNEL_REJECTED_PRESERVE_NO_RETRY')


def need(value):
    if not value: raise Rejected()


def digest(value): return hashlib.sha256(canonical(value)).hexdigest()
def stamp(value):
    need(type(value) is str)
    result = datetime.fromisoformat(value)
    need(result.utcoffset() is not None)
    return result.astimezone(timezone.utc)


def identity(value):
    need(type(value) is str and str(uuid.UUID(value)) == value and uuid.UUID(value).version == 4)
    return value


def source_check(root=ROOT):
    """New packet references old immutable pins; never repins an old document."""
    root = Path(root).resolve()
    raw = (root / PACKET).read_bytes()
    packet = decode(raw)
    need(packet['kind'] == 'D2_CHANNEL_BINDING_OFFLINE_PACKET_V01')
    need(packet['execution_authorized'] is False and packet['input_collection_authorized'] is False)
    need(packet['base_manifest_sha256'] == package.sha((root / package.MANIFEST).read_bytes()))
    need(packet['base_pins_sha256'] == package.sha((root / BASE_PINS).read_bytes()))
    old = decode((root / BASE_PINS).read_bytes())['source_sha256']
    need(all(old[n] == sha for n, sha in packet['source_sha256'].items() if n in old))
    for name, expected in {**old, **packet['source_sha256']}.items():
        p = root / name
        need(p.resolve().is_relative_to(root) and package.sha(p.read_bytes()) == expected)
    package.check(root)
    need(packet['slots'] == list(SLOTS) and packet['max_caller_slots'] == 14)
    # PIPE avoids opening Windows NUL with O_RDWR inside the read-only trace.
    state = tuple(subprocess.check_output(['git', *args], cwd=root, stderr=subprocess.PIPE).strip()
                  for args in [('branch', '--show-current'), ('rev-parse', 'HEAD'),
                               ('diff', '--cached', '--name-only')])
    need(state == (b'feat/m3-completion-20261207',
        b'baa327057527ba9c3648e0a270e02e3f05b132f7', b''))
    return packet, package.sha(raw)


class Journal:
    """Append-only one-shot run; torn/unknown files never free a slot for replay.

    One operator owns a run. O_EXCL event sequence arbitrates competing writers;
    a write/fsync error is fatal and leaves all bytes and the claim in place.
    """
    def __init__(self, root, grant, seal, *, source_root=ROOT, wall=None, monotonic=time.monotonic):
        need(type(seal) is bytes and len(seal) == 32)
        self.seal = seal
        need(not Path(root).is_symlink())
        self.root, self.source_root = Path(root).resolve(), Path(source_root).resolve()
        self.wall = wall or (lambda: datetime.now(timezone.utc))
        self.mono = monotonic
        self.lock = threading.RLock()
        self.guard, (self.packet, self.packet_sha) = VerifiedSources.compile(lambda: source_check(self.source_root))
        self.manifest_sha = self.packet['base_manifest_sha256']
        self.grant = deepcopy(grant)
        if self.grant.get('mode') == 'FIXED_TLS':
            need(wall is None and monotonic is time.monotonic and self.source_root == ROOT.resolve())
        self._last = self.mono()
        need(type(self._last) in (int, float) and math.isfinite(self._last))
        self._validate_grant()
        self.grant_sha = digest(self.grant)
        self._expires = self._last + min(3600, (stamp(grant['expires_at'])-self.wall()).total_seconds())

    def __repr__(self): return '<D2 Journal closed-gate one-shot>'

    def _validate_grant(self, *, post=False):
        g = self.grant
        need(type(g) is dict and set(g) == {'kind', 'run_id', 'input_id', 'packet_sha256',
            'manifest_sha256', 'target', 'mode', 'input_collection_approved',
            'execution_approved', 'm2_idle_until_postflight', 'guarded_permission_attempt_approved',
            'issued_at', 'expires_at'})
        need(g['kind'] == 'D2_EXPLICIT_OWNER_START_V01')
        need(g['mode'] in ('SYNTHETIC', 'FIXED_TLS'))
        identity(g['run_id']); identity(g['input_id'])
        need(g['run_id'] != g['input_id'] and not {g['run_id'], g['input_id']} & set(self.packet['retired_run_ids']))
        need(g['packet_sha256'] == self.packet_sha and g['manifest_sha256'] == self.manifest_sha)
        need(g['target'] == 'wuhxwgbhioooibquvbrt')
        for key in ('input_collection_approved', 'execution_approved',
                    'm2_idle_until_postflight', 'guarded_permission_attempt_approved'): need(g[key] is True)
        issued, end = stamp(g['issued_at']), stamp(g['expires_at'])
        need(timedelta(0) < end-issued <= timedelta(seconds=3600) and issued <= self.wall())
        need(post or self.wall() < end)
        need(self.root.is_absolute() and not self.root.is_symlink())
        if g['mode'] == 'SYNTHETIC':
            import tempfile
            need(self.root.is_relative_to(Path(tempfile.gettempdir()).resolve())
                 and self.root.name.startswith('noura-d2-SYNTHETIC-'))
        else:
            expected = Path(os.environ['LOCALAPPDATA'])/'NouraAI/validation/m3-d2'/g['run_id']
            need(self.root.resolve() == expected.resolve())

    def check(self, *, post=False):
        self.guard.verify()
        self._validate_grant(post=post)
        at = self.mono()
        need(type(at) in (int, float) and math.isfinite(at) and at >= self._last)
        self._last = at
        need(post or at < self._expires)
        if self.root.exists():
            need(decode((self.root/'claim.json').read_bytes()) == self.claim())
            need(verify(decode(self.input_registry().read_bytes()), self.seal) == self.input_claim())

    def input_registry(self): return self.root.parent/('input-'+self.grant['input_id']+'.json')

    def input_claim(self):
        return {'kind': 'D2_INPUT_ID_ONE_SHOT_V01', 'run_id': self.grant['run_id'],
                'input_id': self.grant['input_id'], 'grant_sha256': self.grant_sha}

    def claim(self):
        return {'kind': 'D2_ONE_SHOT_CLAIM_V01', 'run_id': self.grant['run_id'],
                'input_id': self.grant['input_id'], 'grant_sha256': self.grant_sha,
                'packet_sha256': self.packet_sha, 'manifest_sha256': self.manifest_sha,
                'mode': self.grant['mode'], **FLAGS}

    def create(self):
        self.check()
        self.root.parent.mkdir(parents=True, exist_ok=True)
        write_new(self.input_registry(), signed(self.input_claim(), self.seal))
        self.root.mkdir(exist_ok=False)
        write_new(self.root/'claim.json', self.claim())
        return self

    def events(self):
        need(self.root.is_dir())
        files = sorted(p.name for p in self.root.iterdir())
        need(set(files) == {'claim.json', *[f'event-{i:04d}.json' for i in range(len(files)-1)]})
        events, previous = [], digest(self.claim())
        seen = {name: set() for name in ('INTENT', 'DISPATCH', 'OUTCOME')}
        for index in range(len(files)-1):
            event = verify(decode((self.root/f'event-{index:04d}.json').read_bytes()), self.seal)
            need(set(event) == {'sequence', 'previous_sha256', 'claim_sha256', 'action', 'data'})
            need(type(event['sequence']) is int and event['sequence'] == index)
            need(event['previous_sha256'] == previous and event['claim_sha256'] == digest(self.claim()))
            need(event['action'] in {'INPUT_STARTED', 'INTENT', 'DISPATCH', 'OUTCOME', 'STOP', 'BOUND', 'CLOSED'})
            if event['action'] in seen:
                slot = event['data']['slot']; need(slot in SLOTS and slot not in seen[event['action']])
                seen[event['action']].add(slot)
            previous = digest(event); events.append(event)
        return events

    def append(self, action, data, *, post=False, expected=None):
        self.check(post=post)
        events = self.events()
        need(expected is None or events == expected)
        need(not any(e['action'] == 'CLOSED' for e in events))
        need(len(events) < 64)
        event = {'sequence': len(events), 'previous_sha256': digest(events[-1]) if events else digest(self.claim()),
                 'claim_sha256': digest(self.claim()), 'action': action, 'data': data}
        write_new(self.root/f'event-{len(events):04d}.json', signed(event, self.seal))
        return event

    def stop(self, code):
        need(code in FAILURES)
        events = self.events()
        if not any(x['action'] == 'STOP' for x in events):
            self.append('STOP', {'code': code}, post=True, expected=events)

    def records(self): return {x['data']['slot']: x['data'] for x in self.events() if x['action'] == 'OUTCOME'}

    def reserve(self, slot):
        with self.lock:
            need(slot in SLOTS)
            post = slot in POST
            self.check(post=post)
            events = self.events()
            need(not any(x['action'] == 'CLOSED' for x in events))
            intents = [x['data']['slot'] for x in events if x['action'] == 'INTENT']
            need(slot not in intents)
            records = self.records()
            if any(s not in records for s in intents):
                self.stop('OUTCOME_UNAVAILABLE')
                events = self.events()
                intents = [x['data']['slot'] for x in events if x['action'] == 'INTENT']
                records = {x['data']['slot']: x['data'] for x in events if x['action'] == 'OUTCOME'}
            stopped = any(x['action'] == 'STOP' for x in events)
            if stopped: need(post)
            expected = next((s for s in (POST if stopped else SLOTS) if s not in intents), None)
            need(slot == expected)
            if slot != 'PROJECT_PRE' and not post:
                need(any(x['action'] == 'BOUND' for x in self.events()))
            if slot in ('APPLY_BUNDLE', 'BUCKET_CREATE'):
                need(all(s in records and records[s]['verified_precondition'] is True for s in SLOTS[:6]))
                need(all(0 <= (self.wall()-stamp(records[s]['at'])).total_seconds() <= 300 for s in SLOTS[:6]))
                for s in ('NAMESPACE_PRE', 'AUDIT_PRE'):
                    need(0 <= (self.wall()-stamp(records[s]['summary']['observed_at'])).total_seconds() <= 300)
                if slot == 'BUCKET_CREATE': need(records['APPLY_BUNDLE']['status'] == 'CALL_COMPLETED_NOT_ACCEPTED')
            request = package.request_arguments(slot, self.source_root)
            self.append('INTENT', {'slot': slot, 'request_sha256': digest(request)}, post=post, expected=events)
            return request

    def record(self, slot, status, summary, *, verified=False):
        need(status in {'OBSERVED', 'CALL_COMPLETED_NOT_ACCEPTED', 'UNVERIFIED'})
        events = self.events()
        need(any(x['action'] == 'INTENT' and x['data']['slot'] == slot for x in events))
        need(slot not in self.records())
        # summary must come from the typed codecs below, never provider raw text.
        self.append('OUTCOME', {'slot': slot, 'status': status, 'summary': summary,
            'verified_precondition': verified, 'at': self.wall().isoformat()}, post=slot in POST, expected=events)
        if status == 'UNVERIFIED': self.stop('OBSERVATION_REJECTED')

    def mcp_outcome(self, slot, raw):
        need(slot in SLOTS and slot not in HTTP)
        try:
            value = unwrap(raw)
            if type(value) is list:
                need(len(value) == 1 and type(value[0]) is dict and len(value[0]) == 1)
                value = next(iter(value[0].values()))
            if slot.startswith('PROJECT'):
                need(type(value) is dict and all(value.get(k) == v for k, v in preflight.PROJECT.items()))
                summary = {k: value[k] for k in preflight.PROJECT}
            elif slot == 'NAMESPACE_PRE':
                summary = preflight.namespace_observation(value, stage=0, at=self.wall().isoformat())
            elif slot == 'AUDIT_PRE':
                need(value['kind'] == 'D2_READONLY_MEDIA_STATE_V01' and type(value['function_count']) is int and value['function_count'] == 0
                     and value['function_body_sha256_lf'] == {} and value['count_visibility_verified'] is False)
                need(all(value[k] is None for k in ('upload_job_rows', 'writer_fence_rows', 'erasure_job_rows')))
                summary = preflight.audit_observation(value['d1'], decode((self.source_root/BLUEPRINT).read_bytes()), at=self.wall().isoformat())
                need(summary['stage'] == 0 and not summary['bucket_present']
                     and summary['preconditions']['storage_rls'] and summary['preconditions']['client_role_graph_safe'])
            elif slot == 'APPLY_BUNDLE':
                # A successful call alone never proves exact deployed state.
                need(value is None or (type(value) is dict and set(value) == {'success'} and value['success'] is True))
                self.record(slot, 'CALL_COMPLETED_NOT_ACCEPTED', {'call_completed': True})
                return
            else:
                # Read/retain only safe, bounded postflight facts. Exact namespace,
                # ACL/history/catalog comparison remains mandatory operator review.
                need(type(value) is dict)
                summary = {'received': True, 'exact_postflight_verified': False}
                if slot == 'NAMESPACE_POST':
                    ns = deepcopy(value['snapshot']['sdk_read_metadata']['namespace'])
                    for p in ns['previews']: p.pop('expired', None)
                    summary.update(namespace_sha256=digest(ns),
                        aliases_match=value['snapshot']['aliases_match'] is True,
                        base_sha256=digest(value['snapshot']['sdk_read_metadata']['base']))
                elif slot == 'AUDIT_POST':
                    need(value['kind'] == 'D2_READONLY_MEDIA_STATE_V01')
                    for key in ('function_count', 'upload_job_rows', 'writer_fence_rows', 'erasure_job_rows'):
                        need(value[key] is None or (type(value[key]) is int and 0 <= value[key] <= 2147483647))
                        summary[key] = value[key]
                    summary['count_visibility_verified'] = value['count_visibility_verified'] is True
                    summary['function_bodies_match'] = value['function_body_sha256_lf'] == package.check(self.source_root)['expected_function_body_sha256_lf']
                    summary['catalog_sha256'] = digest(value['d1'])
                self.record(slot, 'UNVERIFIED', summary)
                return
            self.record(slot, 'OBSERVED', summary, verified=slot.endswith('_PRE'))
        except Exception:
            if slot not in self.records(): self.record(slot, 'UNVERIFIED', {'code': 'OBSERVATION_REJECTED'})


class PrivateWorker:
    """Input/HTTPS in one process; no secret-bearing IPC, logging or default UI."""
    def __init__(self, journal, controller_pid, seal, *, parent_alive, connection_factory=None):
        need(type(journal) is Journal and type(controller_pid) is int and controller_pid > 0)
        need(type(seal) is bytes and len(seal) == 32 and callable(parent_alive))
        self.j, self.controller_pid, self.seal = journal, controller_pid, seal
        self.parent_alive = parent_alive
        self.factory = connection_factory
        need(journal.grant['mode'] != 'SYNTHETIC' or callable(connection_factory))
        need(journal.grant['mode'] != 'FIXED_TLS' or connection_factory is None)
        self.keys, self.nonces = {}, set()
        self.state, self.latest, self.bound_deadline = 'WAITING_INPUT', None, None
        self.lock = threading.RLock()

    def __repr__(self): return '<D2 PrivateWorker credentials redacted>'

    def clear(self):
        with self.lock:
            self.keys.clear(); self.latest = None; self.state = 'CLOSED'

    def admission(self, *, post=False):
        need(self.state != 'CLOSED' and self.parent_alive() is True)
        self.j.check(post=post)
        need(self.j._last < self.j._expires)  # Input lifetime never extended for postflight.
        if self.bound_deadline is not None: need(post or self.j._last < self.bound_deadline)

    def local_liveness(self):
        """Idle watchdog checks clocks/parent only; no repeated full source walk."""
        at = self.j.mono()
        need(self.state != 'CLOSED' and self.parent_alive() is True)
        need(type(at) in (float, int) and math.isfinite(at) and self.j._last <= at < self.j._expires)

    def collect(self, reader, *, tty):
        keys = {}
        try:
            with self.lock:
                need(self.state == 'WAITING_INPUT' and callable(reader))
                self.admission()
                events = self.j.events()
                need(not any(e['action'] == 'INPUT_STARTED' for e in events))
                self.j.append('INPUT_STARTED', {'input_id': self.j.grant['input_id']}, expected=events)
                self.state = 'COLLECTING'
            keys = private_keys(reader, tty, self.admission)
            with self.lock:
                self.admission(); need(self.state == 'COLLECTING')
                if self.j.grant['mode'] == 'SYNTHETIC':
                    need(keys == {'management': 'sbp_SYNTHETIC_D2_CANARY', 'storage': 'sb_secret_SYNTHETIC_D2_CANARY'})
                self.keys = dict(keys); self.state = 'READY'
        except BaseException:
            try: self.j.stop('CHANNEL_REJECTED')
            except Exception: pass
            self.clear()
            raise Rejected() from None
        finally: keys.clear()

    def handle(self, packet, observed_peer_pid):
        with self.lock:
            try:
                body = verify(packet, self.seal)
                need(set(body) == {'kind', 'claim_sha256', 'controller_pid', 'nonce', 'command', 'payload'})
                need(body['kind'] == 'D2_PRIVATE_CONTROL_V01' and body['claim_sha256'] == digest(self.j.claim()))
                need(type(observed_peer_pid) is int and observed_peer_pid == self.controller_pid == body['controller_pid'])
                need(type(body['nonce']) is str and re.fullmatch('[0-9a-f]{32}', body['nonce'])
                     and body['nonce'] not in self.nonces and len(self.nonces) < 64)
                command, payload = body['command'], body['payload']
                need(command in ('STATUS', 'BIND', 'HTTP', 'CLOSE') and type(payload) is dict)
                self.nonces.add(body['nonce'])
                if command == 'CLOSE':
                    need(not payload)
                    if all(s in self.j.records() for s in POST): self.j.append('CLOSED', {}, post=True)
                    else: self.j.stop('CANCELLED')
                    self.clear()
                    return self.reply(body, {'state': 'CLOSED', **FLAGS})
                slot = payload.get('slot')
                self.admission(post=command == 'HTTP' and slot in POST)
                if command == 'STATUS':
                    need(not payload)
                    result = {'state': self.state, 'worker_pid': os.getpid(),
                              'claim_sha256': digest(self.j.claim()), 'nonce': body['nonce'], **FLAGS}
                    if self.state == 'READY': self.latest = (digest(result), self.j._last)
                elif command == 'BIND':
                    need(self.state == 'READY' and self.latest is not None and set(payload) == {'ready_sha256'})
                    need(payload['ready_sha256'] == self.latest[0] and 0 <= self.j._last-self.latest[1] <= 30)
                    project = self.j.records()['PROJECT_PRE']
                    need(project['verified_precondition'] is True and 0 <= (self.j.wall()-stamp(project['at'])).total_seconds() <= 300)
                    self.j.append('BOUND', {'ready_sha256': payload['ready_sha256']})
                    self.bound_deadline = min(self.j._expires, self.j._last+1800)
                    self.state, self.latest = 'BOUND', None
                    result = {'state': 'BOUND', **FLAGS}
                else:
                    post_only = slot in POST and any(e['action'] == 'STOP' for e in self.j.events())
                    need((self.state == 'BOUND' or (self.state == 'READY' and post_only))
                         and set(payload) == {'slot'} and slot in HTTP)
                    request = package.request_arguments(slot, self.j.source_root)
                    need(slot not in self.j.records())
                    def admit(sha, selected):
                        self.admission(post=slot in POST)
                        if slot not in POST:
                            need(not any(e['action'] == 'STOP' for e in self.j.events()))
                        if slot == 'BUCKET_CREATE':
                            records = self.j.records()
                            need(all(0 <= (self.j.wall()-stamp(records[s]['at'])).total_seconds() <= 300 for s in SLOTS[:6]))
                            for s in ('NAMESPACE_PRE', 'AUDIT_PRE'):
                                need(0 <= (self.j.wall()-stamp(records[s]['summary']['observed_at'])).total_seconds() <= 300)
                        return sha == self.j.manifest_sha and selected == slot
                    def record(sha, selected, actual):
                        events = self.j.events()
                        need(any(e['action'] == 'INTENT' and e['data'] == {'slot': slot, 'request_sha256': digest(request)} for e in events))
                        need(not any(e['action'] == 'DISPATCH' and e['data']['slot'] == slot for e in events))
                        need(actual == request and admit(sha, selected))
                        self.j.append('DISPATCH', {'slot': slot, 'request_sha256': digest(request)}, post=slot in POST, expected=events)
                        return True
                    args = request['arguments']
                    headers = {'Cache-Control': 'no-store', 'Content-Type': 'application/json'}
                    headers.update({'Authorization': 'Bearer '+self.keys['management']} if args['host'] == 'api.supabase.com' else {'apikey': self.keys['storage']})
                    if self.j.grant['mode'] == 'SYNTHETIC':
                        connection, source = self.factory(slot), 'SIMULATED'
                    else:
                        need(self.factory is None)
                        connection = http.client.HTTPSConnection(args['host'], 443, timeout=15, context=ssl.create_default_context())
                        source = 'FIXED_TLS'
                    try:
                        observation = https.observe(slot, connection, headers, source=source, admit=admit,
                                                    record_intent=record, root=self.j.source_root)
                    finally: headers.clear()
                    self.admission(post=slot in POST)
                    existing = observation['existing_observation']
                    o = existing['transport'] if slot.startswith('BUCKET_') and slot != 'BUCKET_CREATE' else existing
                    accepted = o['diagnostic']['accepted'] is True
                    if slot == 'BUCKET_PRE': accepted = observation['D2_missing_bucket_prerequisite'] is True
                    self.j.record(slot, 'OBSERVED' if accepted else 'UNVERIFIED', observation,
                                  verified=slot.endswith('_PRE') and accepted)
                    result = {'state': self.state, 'slot': slot, 'outcome_durable': True, **FLAGS}
                return self.reply(body, result)
            except BaseException:
                # No exception text, key repr, raw output or retry. Preserve intent.
                try: self.j.stop('CHANNEL_REJECTED')
                except Exception: pass
                self.clear()
                raise Rejected() from None

    def reply(self, request, result):
        return signed({'kind': 'D2_PRIVATE_REPLY_V01', 'request_sha256': digest(request),
            'claim_sha256': digest(self.j.claim()), 'worker_pid': os.getpid(), 'result': result}, self.seal)


def validate_reply(packet, request, journal, worker_pid, seal):
    body = verify(packet, seal)
    need(set(body) == {'kind', 'request_sha256', 'claim_sha256', 'worker_pid', 'result'})
    need(body['kind'] == 'D2_PRIVATE_REPLY_V01' and body['request_sha256'] == digest(verify(request, seal)))
    need(body['claim_sha256'] == digest(journal.claim()) and type(body['worker_pid']) is int
         and body['worker_pid'] == worker_pid and type(body['result']) is dict)
    return body['result']


def serve_connection(connection, worker, *, reader=None, tty=False):
    """Existing authenticated Windows pipe frame/peer seam; no new coordinator.

    Caller creates the console/pipe after a separately approved start. This
    function neither spawns a process nor opens a listener or credential prompt.
    """
    parent = ParentHandle(worker.controller_pid)
    try:
        need(peer_pid(connection, server=True) == worker.controller_pid)
        if reader is not None:
            need(callable(reader) and worker.state == 'WAITING_INPUT')
            def collect():
                try: worker.collect(reader, tty=tty)
                except Rejected: pass  # Fixed failure only; never print child output.
            threading.Thread(target=collect, daemon=True).start()
        while worker.state != 'CLOSED':
            need(parent.alive())
            worker.local_liveness()
            if not connection.poll(0.2): continue
            packet = decode(connection.recv_bytes(131072))
            reply = worker.handle(packet, peer_pid(connection, server=True))
            connection.send_bytes(canonical(reply))
    except BaseException:
        try: worker.j.stop('CHANNEL_REJECTED')
        except Exception: pass
        raise Rejected() from None
    finally:
        worker.clear(); connection.close(); parent.close()


if __name__ == '__main__':
    import sys
    try:
        need(sys.argv[1:] == ['--check'])
        source_check()
        print('{"status":"D2_CHANNEL_SOURCE_CHECK_ONLY","key_input":false,"DEV_calls":0}')
    except Exception:
        print('D2_CHANNEL_CHECK_REJECTED_NO_INPUT_NO_REQUEST'); raise SystemExit(2)
