"""RETRY2 diagnostic harness: synthetic input, temporary roots, loopback IPC only.

No live launcher, key prompt, provider transport, TTL change or old-claim reuse.
The frozen operational modules are patched only inside isolated test fixtures.
"""
import argparse
from contextlib import contextmanager, ExitStack
import getpass
import ipaddress
import json
import multiprocessing as mp
import os
from pathlib import Path
import queue
import socket
import sys
import time
from unittest.mock import patch

import d1_private_input_v02_retry2 as bridge
import test_d1_private_input_v02 as fixture_module
import test_d1_deployment_v05 as metadata_fixture

d = bridge.d
MODE = 'SYNTHETIC_OFFLINE_ONLY'
CASES = ('fast', 'real-source', 'validator-refusal')


def plan():
    return {'kind': 'D1_RETRY2_CHANNEL_DIAGNOSTIC_OFFLINE_V01', 'mode': MODE,
            'cases': list(CASES), 'real_keys': False, 'DEV_calls': 0, 'Auth': 0,
            'SQL_apply': 0, 'Storage_calls': 0, 'runtime_gate': False,
            'frozen_RPC_receive_timeout_seconds': 30,
            'frozen_timeouts_modified': False, 'historical_files_writable': False}


def require_loopback(address):
    if not isinstance(address, tuple) or len(address) < 2:
        raise RuntimeError('OFFLINE_NETWORK_DENIED')
    try:
        valid = isinstance(address[0], str) and ipaddress.ip_address(address[0]).is_loopback
    except ValueError:
        valid = False
    if not valid:
        raise RuntimeError('OFFLINE_NETWORK_DENIED')


@contextmanager
def loopback_only():
    """Reject hosted DNS/connect/sendto before any OS network operation."""
    original_connect = socket.socket.connect
    original_connect_ex = socket.socket.connect_ex
    original_bind = socket.socket.bind
    original_getaddrinfo = socket.getaddrinfo

    def connect(sock, address):
        require_loopback(address)
        return original_connect(sock, address)

    def connect_ex(sock, address):
        require_loopback(address)
        return original_connect_ex(sock, address)

    def bind(sock, address):
        require_loopback(address)
        return original_bind(sock, address)

    def getaddrinfo(host, port, *args, **kwargs):
        require_loopback((host, port))
        return original_getaddrinfo(host, port, *args, **kwargs)

    def no_datagram(*args, **kwargs):
        raise RuntimeError('OFFLINE_DATAGRAM_DENIED')

    with ExitStack() as stack:
        for owner, name, value in [
            (socket.socket, 'connect', connect),
            (socket.socket, 'connect_ex', connect_ex),
            (socket.socket, 'bind', bind),
            (socket.socket, 'sendto', no_datagram),
            (socket, 'getaddrinfo', getaddrinfo),
        ]:
            stack.enter_context(patch.object(owner, name, value))
        yield


def synthetic_root(value):
    import tempfile
    root = Path(value).resolve()
    if root.parent != Path(tempfile.gettempdir()).resolve() or not root.name.startswith('noura-d1v05-SYNTHETIC-'):
        raise RuntimeError('OFFLINE_ROOT_DENIED')
    return root


def child_worker(p, root_value, case, armed, events):
    """Use the frozen worker/RPC/broker with fake input and a fake TLS factory."""
    root = synthetic_root(root_value)
    original_validator = d.check_package
    calls = 0
    values = iter(fixture_module.KEYS.values())  # Synthetic constants, never input.
    output = open(os.devnull, 'w')
    sys.stdout = sys.stderr = output

    def source_check():
        nonlocal calls
        if armed.is_set():
            calls += 1
            caller = sys._getframe(1).f_code.co_name  # No locals/args/stack dump.
            events.put({'event': 'SOURCE_START', 'call': calls, 'caller': caller})
            started = time.perf_counter()
            if case == 'validator-refusal':
                events.put({'event': 'SOURCE_REFUSED', 'call': calls})
                raise bridge.header.SafeError()
            if case == 'real-source':
                actual = original_validator()  # Read-only; no old permit/prompt.
                if actual['planned_run_id'] == p['planned_run_id']:
                    raise RuntimeError('SYNTHETIC_ID_REQUIRED')
            events.put({'event': 'SOURCE_END', 'call': calls,
                        'seconds': time.perf_counter() - started})
        return p

    def fake_connection(*args, **kwargs):
        events.put({'event': 'FAKE_TLS_FACTORY'})
        from d1_https_diagnostic_offline_v01 import _FakeConnection
        body = d.canonical({'db_schema': 'public,noura_progress_api',
                            'db_extra_search_path': 'public,extensions'})
        return _FakeConnection(d.diagnostic.FakeCase(status=200, body=body))

    try:
        with ExitStack() as stack:
            for owner, name, value in [
                (bridge, 'input_root', lambda _: root / 'input'),
                (bridge, 'grant_path', lambda _: root / 'owner.json'),
                (d, 'root_for', lambda _: root / 'deployment'),
                (d, 'permit_path', lambda _: root / 'execution.json'),
                (d, 'check_package', source_check),
                (sys.stdin, 'isatty', lambda: True),
                (getpass, 'getpass', lambda _: next(values)),
                (d.wire.http.client, 'HTTPSConnection', fake_connection),
            ]:
                stack.enter_context(patch.object(owner, name, value))
            stack.enter_context(loopback_only())
            bridge.worker(p)
        events.put({'event': 'WORKER_RETURNED'})
    except BaseException:
        events.put({'event': 'WORKER_STOPPED_REDACTED'})
        raise SystemExit(73) from None
    finally:
        output.close()


def drain_events(events):
    result = []
    while True:
        try:
            result.append(events.get_nowait())
        except queue.Empty:
            return result


def run_case(case, package=None):
    if case not in CASES:
        raise RuntimeError('OFFLINE_CASE_DENIED')
    p = d.check_package() if package is None else package
    d.baseline.reader()  # Immutable pure metadata oracles only.
    spawned = mp.get_context('spawn')
    armed, events = spawned.Event(), spawned.Queue()
    child = None
    observations = []
    result = plan()
    result.update(case=case, source_checks_in_worker=[], fake_TLS_constructors=0)
    with ExitStack() as stack:
        stack.enter_context(patch.object(fixture_module, 'bridge', bridge))
        stack.enter_context(patch.object(fixture_module, 'd', d))
        stack.enter_context(patch.object(metadata_fixture, 'd', d))
        fixture = fixture_module.Fixture(p)
        synthetic_root(fixture.root)
        try:
            fixture.prepare()
            child = spawned.Process(target=child_worker,
                                    args=(fixture.p, str(fixture.root), case, armed, events),
                                    daemon=True)
            with loopback_only():
                child.start()
                limit = time.monotonic() + 15
                endpoint = fixture.input / 'worker-endpoint.json'
                while not endpoint.exists() and time.monotonic() < limit:
                    if not child.is_alive():
                        raise RuntimeError('SYNTHETIC_START_FAILED')
                    armed.wait(0.05)
                if not endpoint.exists():
                    raise RuntimeError('SYNTHETIC_START_DEADLINE')
                ready = bridge.status(fixture.p)
                if ready['body']['state'] != 'READY':
                    raise RuntimeError('SYNTHETIC_NOT_READY')
                bridge.begin(fixture.p)
                fixture.prefix()  # Entire PRE prefix generated from fake oracles.
                armed.set()
                started = time.perf_counter()
                try:
                    accepted = bridge.http_slot(fixture.p, 'REST_CONFIG_PRE')
                    result['controller_result'] = 'ACCEPTED'
                    result['HTTP_status_from_fake_connection'] = accepted['status']
                except Exception:
                    result['controller_result'] = 'CHANNEL_REJECTED'
                result['controller_RPC_wall_seconds'] = time.perf_counter() - started
                # Observe the worker's remaining admission checks after RPC timeout.
                limit = time.monotonic() + 65
                while time.monotonic() < limit:
                    observations.extend(drain_events(events))
                    ended = [x for x in observations if x['event'] == 'SOURCE_END']
                    stopped = any(x['event'] == 'WORKER_STOPPED_REDACTED' for x in observations)
                    if (result['controller_result'] == 'ACCEPTED' or stopped or
                            (case == 'real-source' and len(ended) >= 3)):
                        break
                    try:
                        observations.append(events.get(timeout=0.1))
                    except queue.Empty:
                        pass
                broker = d.Broker.open(fixture.p, postflight=True)
                record = broker.http_record('REST_CONFIG_PRE')
                result.update(
                    http_evaluation=record['evaluation'],
                    valid_HTTP_outcome=record['packet'] is not None,
                    https_send_intent=(fixture.deploy / 'REST_CONFIG_PRE.https-sent.json').exists(),
                    rejection_preserved=(fixture.deploy / 'REST_CONFIG_PRE.rejected.json').exists(),
                    mutations_reserved=any((fixture.deploy / (x + '.reserved.json')).exists() for x in d.MUTATIONS),
                )
                try:
                    bridge.close_worker(fixture.p)
                    result['close_ack'] = True
                except Exception:
                    result['close_ack'] = False
                child.join(3)
                if child.is_alive():
                    # Only this held, synthetic child handle; never a live PID lookup.
                    child.terminate()
                    child.join(3)
                    result['synthetic_child_terminated'] = True
                else:
                    result['synthetic_child_terminated'] = False
                result['synthetic_child_exit_observed'] = not child.is_alive()
                fixture.assert_private(_LeakAssertions())
                result['synthetic_key_canary_absent_from_JSON'] = True
        finally:
            if child is not None and child.is_alive():
                child.terminate()
                child.join(3)
            observations.extend(drain_events(events))
            fixture.close()  # Frozen fixture verifies its exact temp target.
            events.close()
            events.join_thread()
    result['source_checks_in_worker'] = observations
    result['fake_TLS_constructors'] = sum(x['event'] == 'FAKE_TLS_FACTORY' for x in observations)
    result['production_files_changed'] = False
    return result


class _LeakAssertions:
    def assertNotIn(self, needle, haystack, label):
        if needle in haystack:
            raise RuntimeError('SYNTHETIC_SECRET_LEAK')


def main(argv=None):
    class Quiet(argparse.ArgumentParser):
        def error(self, _):
            self.exit(2, 'OFFLINE_ARGUMENTS_REJECTED\n')
    parser = Quiet()
    parser.add_argument('--synthetic-only', action='store_true')
    parser.add_argument('--case', choices=CASES)
    args = parser.parse_args(argv)
    if args.case is None:
        result = plan()
    elif not args.synthetic_only:
        parser.error(None)
    else:
        result = run_case(args.case)
    print(json.dumps(result, sort_keys=True, separators=(',', ':')))
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
