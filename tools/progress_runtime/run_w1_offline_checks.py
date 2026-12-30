"""Run frozen R0/W1 plus diagnostic tests with a temporary locked W1 fixture.

The real consumed wrapper stays byte-identical. Frozen preparation tests require
a live-disabled wrapper; this fixture models that original contract explicitly.
All socket DNS/connect attempts are restricted to literal loopback during tests.
No credentials/environment discovery, CLI live dispatch, or remote database.
"""
import copy
from contextlib import ExitStack
import json
from pathlib import Path
import socket
import tempfile
import unittest
from unittest.mock import patch

import w1_runner as runner
import w1_protocol as protocol


def main():
    _, actual = runner.validate_package()
    validate = runner.validate_package
    dns, connect, connect_ex = socket.getaddrinfo, socket.socket.connect, socket.socket.connect_ex

    def loopback(address):
        if not isinstance(address, tuple) or address[0] not in {"127.0.0.1", "::1"}:
            raise RuntimeError("OFFLINE_SUITE_NON_LOOPBACK_BLOCKED")

    def safe_dns(host, *args, **kwargs):
        loopback((host, 0))
        return dns(host, *args, **kwargs)

    def safe_connect(sock, address):
        loopback(address)
        return connect(sock, address)

    def safe_connect_ex(sock, address):
        loopback(address)
        return connect_ex(sock, address)

    with tempfile.TemporaryDirectory(prefix="noura-w1-offline-wrapper-") as temp, ExitStack() as stack:
        locked = copy.deepcopy(actual)
        locked.update(live_permitted=False, auth_start_approved=False, start_authorization_file="")
        fixture = Path(temp) / "locked-preparation-wrapper.json"
        fixture.write_text(json.dumps(locked), encoding="utf-8")
        def validate_fixture(wrapper=None, *, git=True):
            return validate(fixture if wrapper is None else wrapper, git=git)
        stack.enter_context(patch.object(runner, "WRAPPER", fixture))
        stack.enter_context(patch.object(runner, "validate_package", side_effect=validate_fixture))
        stack.enter_context(patch.object(socket, "getaddrinfo", safe_dns))
        stack.enter_context(patch.object(socket.socket, "connect", safe_connect))
        stack.enter_context(patch.object(socket.socket, "connect_ex", safe_connect_ex))
        suite = unittest.defaultTestLoader.discover(str(Path(__file__).parent), pattern="test_*.py")
        result = unittest.TextTestRunner(verbosity=2).run(suite)
    runner.validate_package()
    print("OFFLINE_LOCKED_FIXTURE_ONLY_REAL_WRAPPER_UNCHANGED")
    return 0 if result.wasSuccessful() else 1


if __name__ == "__main__":
    raise SystemExit(main())

