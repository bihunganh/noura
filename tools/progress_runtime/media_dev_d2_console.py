"""Prepared D2 console/operator. Default/check has no input or live side effects.

A fresh externally supplied owner authorization is mandatory. Only metadata
travels between operator and private console; provider keys stay in its RAM.
MCP dispatch remains explicit, one reviewed DTO at a time, under 14 total slots.
"""
from datetime import datetime, timezone
import getpass
import json
import os
from pathlib import Path
import secrets
import subprocess
import sys
import threading
import time

import media_dev_d2_channel as c
from media_dev_d2_config_transport import OperatingWorker
import media_dev_d2_postflight as postflight
from d1_launcher_environment_offline_v01 import safe_environment, powershell
from d1_launcher_v07_retry1 import process_start_ticks
from sr2_activation_v2 import dpapi
from multiprocessing.connection import Listener, Client
from d1_readonly_recorder_offline_v01 import strict_json

PACKET = 'docs/m3/PROGRESS_M3_DEV_D2_OPERATING_PACKET_20261210.json'
WRAPPER = c.ROOT/'tools/progress_runtime/media_dev_d2_console.ps1'
PYTHON = Path('C:/Python314/python.exe')


def read(path): return c.decode(Path(path).read_bytes())
def sha(path): return c.package.sha(Path(path).read_bytes())


def check_packet():
    c.source_check()
    packet = read(c.ROOT/PACKET)
    c.need(packet['kind'] == 'D2_OPERATING_OFFLINE_REVIEW_PACKET_V01')
    c.need(packet['execution_authorized'] is False and packet['input_collection_authorized'] is False)
    c.need(packet['channel_packet_sha256'] == sha(c.ROOT/c.PACKET) and packet['slots'] == list(c.SLOTS))
    c.need(packet['max_caller_slots'] == 14 and packet['max_mutations'] == 2 and packet['automatic_retry'] is False)
    for name, expected in packet['source_sha256'].items():
        p = (c.ROOT/name).resolve(); c.need(p.is_relative_to(c.ROOT.resolve()) and sha(p) == expected)
    for name, expected in packet['executable_sha256'].items(): c.need(sha(name) == expected)
    plan = read(c.ROOT/'docs/m3/PROGRESS_M3_DEV_D2_POSTFLIGHT_PLAN_20261210.json')
    c.need(plan['function_headers'] == postflight.source_functions() and plan['new_table_columns'] == postflight.new_columns()
           and plan['manual_required'] == list(postflight.MANUAL))
    return packet


def authorization_path(run):
    c.identity(run)
    return Path(os.environ['LOCALAPPDATA'])/'NouraAI/validation/m3-d2-authorizations'/(run+'.json')


class State:
    def __init__(self, authorization, *, synthetic_directory=None, historical=False):
        self.guard, self.packet = c.VerifiedSources.compile(check_packet)
        self.packet_sha = sha(c.ROOT/PACKET)
        self.authorization = Path(authorization).resolve()
        self.grant = read(self.authorization)
        self.auth_sha = sha(self.authorization)
        self.base = self.grant['base_grant']; self.run = c.identity(self.base['run_id'])
        self.synthetic = self.base['mode'] == 'SYNTHETIC'
        if self.synthetic:
            import tempfile
            self.root = Path(synthetic_directory).resolve()
            c.need(self.root.is_relative_to(Path(tempfile.gettempdir()).resolve()) and self.root.name.startswith('noura-d2-ops-SYNTHETIC-'))
            c.need(self.authorization.parent == self.root.parent)
            self.run_root = self.root.parent/('noura-d2-SYNTHETIC-'+self.run)
        else:
            c.need(synthetic_directory is None and self.authorization == authorization_path(self.run).resolve())
            self.root = Path(os.environ['LOCALAPPDATA'])/'NouraAI/validation/m3-d2-console'/self.run
            self.run_root = Path(os.environ['LOCALAPPDATA'])/'NouraAI/validation/m3-d2'/self.run
        self.seal = self.pipe_auth = None
        self.check(historical=historical)

    def check(self, *, historical=False):
        self.guard.verify()
        c.need(sha(self.authorization) == self.auth_sha)
        g = self.grant
        c.need(set(g) == {'kind', 'operating_packet_sha256', 'console_approved', 'execution_approved', 'base_grant'})
        c.need(g['operating_packet_sha256'] == self.packet_sha)
        c.need(g['kind'] == ('D2_OPERATING_SYNTHETIC_ONLY_V01' if self.synthetic else 'D2_OPERATING_EXPLICIT_OWNER_START_V01'))
        c.need(g['console_approved'] is (not self.synthetic) and g['execution_approved'] is (not self.synthetic))
        c.need(self.base['packet_sha256'] == sha(c.ROOT/c.PACKET) and self.base['manifest_sha256'] == sha(c.ROOT/c.package.MANIFEST))
        end, issued = c.stamp(self.base['expires_at']), c.stamp(self.base['issued_at'])
        now = datetime.now(timezone.utc)
        c.need(issued <= now and 0 < (end-issued).total_seconds() <= 3600 and (historical or now < end))
        if self.root.exists():
            claim = read(self.root/'operating-claim.json')
            c.need(claim == {'kind': 'D2_OPERATING_ONE_SHOT_V01', 'run_id': self.run,
                'authorization_sha256': self.auth_sha, 'operating_packet_sha256': self.packet_sha,
                'caps_sha256': sha(self.root/'control-caps.dpapi')})

    def prepare(self):
        self.check(); self.root.mkdir(parents=True, exist_ok=False)
        self.seal, self.pipe_auth = secrets.token_bytes(32), secrets.token_bytes(32)
        raw = c.canonical({'seal': self.seal.hex(), 'pipe_auth': self.pipe_auth.hex()})
        with (self.root/'control-caps.dpapi').open('xb') as out:
            out.write(dpapi(raw, True)); out.flush(); os.fsync(out.fileno())
        c.write_new(self.root/'operating-claim.json', {'kind': 'D2_OPERATING_ONE_SHOT_V01', 'run_id': self.run,
            'authorization_sha256': self.auth_sha, 'operating_packet_sha256': self.packet_sha,
            'caps_sha256': sha(self.root/'control-caps.dpapi')})
        self.journal = c.Journal(self.run_root, self.base, self.seal).create()
        return self

    def open(self, *, historical=False):
        self.check(historical=historical)
        caps = c.decode(dpapi((self.root/'control-caps.dpapi').read_bytes(), False))
        c.need(set(caps) == {'seal', 'pipe_auth'})
        self.seal, self.pipe_auth = bytes.fromhex(caps['seal']), bytes.fromhex(caps['pipe_auth'])
        c.need(len(self.seal) == len(self.pipe_auth) == 32 and self.seal != self.pipe_auth)
        if not historical: self.journal = c.Journal(self.run_root, self.base, self.seal)
        return self

    def write(self, name, body):
        c.need(name in {'launch-intent', 'spawn-claimed', 'console-launched', 'worker-endpoint',
                       'connection-intent', 'controller-connected', 'worker-exit', 'manual-signoff', 'assessment'} or name in {'projection-'+s for s in ('NAMESPACE_PRE', 'NAMESPACE_POST', 'AUDIT_PRE', 'AUDIT_POST')})
        self.check(historical=True)
        c.write_new(self.root/(name+'.json'), c.signed(body, self.seal))

    def read(self, name): return c.verify(read(self.root/(name+'.json')), self.seal)

    def binding(self):
        claim = postflight.expected_claim(self.base)
        c.need(read(self.run_root/'claim.json') == claim)
        return {'run_id': self.run, 'claim_sha256': c.digest(claim),
                'operating_packet_sha256': self.packet_sha}


def claim_spawn(state):
    state.check(); intent = state.read('launch-intent')
    c.need(intent['run_id'] == state.run and intent['operating_packet_sha256'] == state.packet_sha)
    c.need(intent['wrapper_sha256'] == sha(WRAPPER) and intent['controller_pid'] > 0)
    c.need(intent['controller_start_ticks'] == process_start_ticks(intent['controller_pid']))
    state.write('spawn-claimed', {'launch_intent_sha256': c.digest(intent)})


def open_console(state):
    c.need(not state.synthetic)
    environment = safe_environment(); executable = powershell(environment).resolve(strict=True)
    c.need(str(executable) in state.packet['executable_sha256'])
    state.write('launch-intent', {'run_id': state.run, 'controller_pid': os.getpid(),
        'controller_start_ticks': process_start_ticks(os.getpid()), 'operating_packet_sha256': state.packet_sha,
        'wrapper_sha256': sha(WRAPPER)})
    completed = subprocess.run([str(executable), '-NoLogo', '-NoProfile', '-NonInteractive', '-File', str(WRAPPER),
        '-LaunchConsole', '-RunId', state.run], cwd=c.ROOT, env=environment,
        stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=30)
    c.need(completed.returncode == 0 and 0 < len(completed.stdout) <= 16384)
    metadata = c.decode(completed.stdout)
    c.need(set(metadata) == {'console_pid', 'start_ticks', 'executable'} and type(metadata['console_pid']) is int)
    c.need(Path(metadata['executable']).resolve() == executable and metadata['start_ticks'] == process_start_ticks(metadata['console_pid']))
    c.need(state.read('spawn-claimed')['launch_intent_sha256'] == c.digest(state.read('launch-intent')))
    state.write('console-launched', metadata)


def worker(state):
    c.need(not state.synthetic and sys.stdin.isatty())
    deadline = time.monotonic()+10
    while not (state.root/'console-launched.json').exists() and time.monotonic() < deadline: time.sleep(0.05)
    state.check()
    console = state.read('console-launched'); intent = state.read('launch-intent')
    c.need(console['console_pid'] == os.getppid() and console['start_ticks'] == process_start_ticks(os.getppid()))
    c.need(Path(console['executable']).resolve() == powershell(safe_environment()).resolve())
    c.need(intent['controller_start_ticks'] == process_start_ticks(intent['controller_pid']))
    address = r'\\.\pipe\NouraD2Private-'+secrets.token_hex(16)
    def ready_check():
        state.check()
        end = time.monotonic()+5
        while not (state.root/'controller-connected.json').exists() and time.monotonic() < end: time.sleep(0.05)
        connected = state.read('controller-connected')
        c.need(connected == {'worker_pid': os.getpid(), 'controller_pid': intent['controller_pid'],
            'endpoint_sha256': c.digest(state.read('worker-endpoint'))})
    private = OperatingWorker(state.journal, intent['controller_pid'], state.seal,
        parent_alive=lambda: True, operating_check=ready_check)
    try:
        with Listener(address, family='AF_PIPE', authkey=state.pipe_auth) as listener:
            state.write('worker-endpoint', {'address': address, 'worker_pid': os.getpid(),
                'controller_pid': intent['controller_pid'], 'claim_sha256': c.digest(state.journal.claim())})
            # Accept can block; parent/input-lifetime watcher owns child termination.
            parent = c.ParentHandle(intent['controller_pid']); finished = threading.Event()
            def monitor():
                while not finished.wait(0.2):
                    if not parent.alive() or time.monotonic() >= state.journal._expires:
                        # Do not wait on an in-flight HTTP lock after the input
                        # lifetime/parent ends. Intent is already durable.
                        os._exit(74)
            threading.Thread(target=monitor, daemon=True).start()
            try:
                print('D2 private worker ready. Wait for each hidden prompt; no automatic DEV requests.', flush=True)
                connection = listener.accept()
                c.serve_connection(connection, private, reader=getpass.getpass, tty=True)
            finally: finished.set(); parent.close()
    finally: private.clear()


class Operator:
    def __init__(self, state): self.state, self.journal, self.connection, self.endpoint, self.latest = state, state.journal, None, None, None

    def connect(self):
        self.state.check()
        endpoint = self.state.read('worker-endpoint')
        c.need(set(endpoint) == {'address', 'worker_pid', 'controller_pid', 'claim_sha256'})
        c.need(endpoint['controller_pid'] == os.getpid() and endpoint['claim_sha256'] == c.digest(self.journal.claim()))
        c.need(type(endpoint['address']) is str and __import__('re').fullmatch(r'\\\\\.\\pipe\\NouraD2Private-[0-9a-f]{32}', endpoint['address']))
        self.state.write('connection-intent', {'endpoint_sha256': c.digest(endpoint), 'controller_pid': os.getpid()})
        import queue
        completed, abandoned = queue.Queue(maxsize=1), threading.Event()
        def attempt():
            try:
                connection = Client(endpoint['address'], family='AF_PIPE', authkey=self.state.pipe_auth)
                if abandoned.is_set(): connection.close()
                else: completed.put(connection)
            except Exception: completed.put(None)
        threading.Thread(target=attempt, daemon=True).start()
        try: self.connection = completed.get(timeout=10)
        except queue.Empty:
            abandoned.set(); self.journal.stop('CHANNEL_REJECTED'); raise c.Rejected() from None
        c.need(self.connection is not None)
        c.need(c.peer_pid(self.connection, server=False) == endpoint['worker_pid'])
        self.state.check(); c.need(not any(e['action'] == 'STOP' for e in self.journal.events()))
        self.state.write('controller-connected', {'worker_pid': endpoint['worker_pid'], 'controller_pid': os.getpid(), 'endpoint_sha256': c.digest(endpoint)})
        self.endpoint = endpoint

    def rpc(self, command, payload=None):
        self.state.check()
        c.need(self.connection is not None)
        packet = c.signed({'kind': 'D2_PRIVATE_CONTROL_V01', 'claim_sha256': c.digest(self.journal.claim()),
            'controller_pid': os.getpid(), 'nonce': secrets.token_hex(16), 'command': command, 'payload': payload or {}}, self.state.seal)
        self.connection.send_bytes(c.canonical(packet)); c.need(self.connection.poll(30))
        response = c.decode(self.connection.recv_bytes(131072))
        return c.validate_reply(response, packet, self.journal, self.endpoint['worker_pid'], self.state.seal)

    def status(self):
        value = self.rpc('STATUS')
        if value['state'] == 'READY': self.latest = c.digest(value)
        return value

    def bind(self):
        c.need(self.latest is not None)
        # Fresh LOCAL attestation after the single PROJECT_PRE returned; never
        # extend input/grant lifetimes or repeat a provider request.
        c.need(self.status()['state'] == 'READY')
        return self.rpc('BIND', {'ready_sha256': self.latest})

    def request(self, slot):
        c.need(slot in c.SLOTS and slot not in c.HTTP)
        self.state.check(); request = self.journal.reserve(slot)
        # A DTO is a single invocation intent, never a command/tool response to execute.
        return request

    def http(self, slot):
        c.need(slot in c.HTTP); self.state.check(); self.journal.reserve(slot)
        value = self.rpc('HTTP', {'slot': slot})
        return {**value, 'status': self.journal.records()[slot]['status'],
                'postflight_only': any(e['action'] == 'STOP' for e in self.journal.events())}

    def mcp_outcome(self, slot, raw):
        self.state.check()
        if slot.startswith(('NAMESPACE_', 'AUDIT_')):
            try:
                projection = postflight.namespace(raw) if slot.startswith('NAMESPACE_') else postflight.audit(raw)
                self.state.write('projection-'+slot, {'slot': slot, 'binding': self.state.binding(), 'projection': projection})
            except Exception: self.state.write('projection-'+slot, {'slot': slot, 'binding': self.state.binding(), 'projection': None})
        self.journal.mcp_outcome(slot, raw)
        return {'slot': slot, 'recorded': True, 'raw_retained': False,
            'status': self.journal.records()[slot]['status'], 'postflight_only': any(e['action'] == 'STOP' for e in self.journal.events())}

    def assess(self, signoff=None):
        self.state.check(historical=True)
        projections = {}
        for slot in ('NAMESPACE_PRE', 'NAMESPACE_POST', 'AUDIT_PRE', 'AUDIT_POST'):
            try:
                item = self.state.read('projection-'+slot)
                c.need(item['binding'] == self.state.binding() and item['slot'] == slot)
                projections[slot] = item['projection']
            except Exception: pass
        supplied = signoff is not None
        if signoff is None and (self.state.root/'manual-signoff.json').exists(): signoff = self.state.read('manual-signoff')
        result = postflight.assess(projections, self.journal.records(), self.state.binding(), signoff)
        if supplied:
            c.need(result['infrastructure_verified_disabled'] is True)
            if (self.state.root/'manual-signoff.json').exists(): c.need(self.state.read('manual-signoff') == signoff)
            else: self.state.write('manual-signoff', signoff)
        return result

    def close(self):
        try:
            if self.connection is not None: return self.rpc('CLOSE')
        finally:
            if self.connection is not None: self.connection.close(); self.connection = None

    def finish(self, signoff=None):
        result = self.assess(signoff)
        self.state.write('assessment', {'binding': self.state.binding(), 'result': result})
        return result


def command(operator, cmd):
    """Bounded control vocabulary; failed steps never become automatic retries."""
    c.need(type(cmd) is dict and type(cmd.get('action')) is str)
    action = cmd['action']
    fields = {'connect': set(), 'status': set(), 'bind': set(), 'request': {'slot'},
              'mcp-outcome': {'slot', 'observation'}, 'http': {'slot'},
              'assess': set(), 'finish': set(), 'close': set()}
    c.need(action in fields and (set(cmd) == {'action'}|fields[action]
        or (action in ('assess', 'finish') and set(cmd) == {'action', 'manual_signoff'})))
    if action == 'connect': operator.connect(); return {'connected': True}
    if action == 'status': return operator.status()
    if action == 'bind': return operator.bind()
    if action == 'request':
        dto = operator.request(cmd['slot']); arguments = dict(dto['arguments'])
        if 'query' in arguments:
            arguments['query_sha256'] = c.package.sha(arguments.pop('query').encode())
            arguments['query_file'] = ('supabase/proposals/progress_media_dev_d2_bundle.sql' if cmd['slot'] == 'APPLY_BUNDLE'
                else 'tools/progress_runtime/media_dev_d2_audit.READONLY.sql' if cmd['slot'].startswith('AUDIT_')
                else 'tools/progress_runtime/d1_readonly_namespace_v01.READONLY.sql')
        return {'tool': dto['tool'], 'arguments': arguments, 'slot': cmd['slot']}
    if action == 'mcp-outcome': return operator.mcp_outcome(cmd['slot'], cmd['observation'])
    if action == 'http': return operator.http(cmd['slot'])
    if action == 'assess': return operator.assess(cmd.get('manual_signoff'))
    if action == 'finish': return operator.finish(cmd.get('manual_signoff'))
    return operator.close()


def archive_assessment(state):
    state.check(historical=True)
    projections = {}
    for slot in ('NAMESPACE_PRE', 'NAMESPACE_POST', 'AUDIT_PRE', 'AUDIT_POST'):
        try:
            packet = state.read('projection-'+slot)
            c.need(packet['binding'] == state.binding() and packet['slot'] == slot)
            projections[slot] = packet['projection']
        except Exception: pass
    try: signoff = state.read('manual-signoff')
    except Exception: signoff = None
    records = postflight.archive_records(state.run_root, state.base, state.seal)
    return postflight.assess(projections, records, state.binding(), signoff)


def record_exit(state, code, parent_pid):
    c.need(type(code) is int and 0 <= code <= 255)
    console = state.read('console-launched')
    c.need(console['console_pid'] == parent_pid and console['start_ticks'] == process_start_ticks(parent_pid))
    state.write('worker-exit', {'worker_exit_code': code, 'automatic_retry': False})


def main(argv=None):
    import argparse
    class Quiet(argparse.ArgumentParser):
        def error(self, _): raise c.Rejected()
    try:
        parser = Quiet(); modes = parser.add_mutually_exclusive_group()
        for flag in ('check', 'operate', 'worker', 'claim-launch', 'record-exit', 'archive-assess', 'probe'): modes.add_argument('--'+flag, action='store_true')
        parser.add_argument('--run-id'); parser.add_argument('--exit-code', type=int); parser.add_argument('--probe-root')
        args = parser.parse_args(argv)
        if args.probe:
            import tempfile
            p = Path(args.probe_root).resolve(strict=True)
            c.need(p.parent == Path(tempfile.gettempdir()).resolve() and p.name.startswith('noura-d2-console-SYNTHETIC-'))
            check_packet(); print(c.canonical({'status': 'SYNTHETIC_CONSOLE_ENVIRONMENT_ONLY', 'key_input': False, 'DEV_calls': 0,
                'SystemDrive': safe_environment()['SystemDrive'], 'wrapper_sha256': sha(WRAPPER)}).decode()); return 0
        if args.check or not any((args.operate, args.worker, args.claim_launch, args.record_exit, args.archive_assess)):
            check_packet(); print('{"status":"D2_OPERATING_CHECK_ONLY","key_input":false,"DEV_calls":0}'); return 0
        historical = args.record_exit or args.archive_assess
        c.identity(args.run_id); state = State(authorization_path(args.run_id), historical=historical)
        if args.operate:
            state.prepare(); open_console(state); operator = Operator(state)
            print('{"status":"D2_CONSOLE_OPENED_INPUT_ONLY","automatic_DEV_requests":false}', flush=True)
            # Private worker output is never captured or forwarded. This control
            # stream accepts bounded metadata/MCP observations, never credentials.
            try:
                while True:
                    line = sys.stdin.buffer.readline(2097153)
                    if not line: break
                    c.need(0 < len(line) <= 2097152); cmd = strict_json(line)
                    try: value = command(operator, cmd)
                    except Exception:
                        try: operator.journal.stop('CHANNEL_REJECTED')
                        except Exception: pass
                        value = {'status': 'COMMAND_REJECTED_PRESERVE_POSTFLIGHT_ONLY', 'automatic_retry': False}
                    print(c.canonical(value).decode(), flush=True)
                    if cmd.get('action') == 'close': break
            finally: operator.close()
            return 0
        state.open(historical=historical)
        if args.archive_assess: print(c.canonical(archive_assessment(state)).decode()); return 0
        if args.claim_launch: claim_spawn(state)
        elif args.worker: worker(state)
        else:
            record_exit(state, args.exit_code, os.getppid())
        return 0
    except BaseException:
        print('D2_OPERATING_STOP_PRESERVE_NO_RETRY', file=sys.stderr); return 2


if __name__ == '__main__': raise SystemExit(main())
