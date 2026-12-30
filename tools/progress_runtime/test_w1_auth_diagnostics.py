"""Offline-only classifier/security/wire regressions. Synthetic credentials only."""
import io
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import tempfile
import threading
import unittest
from unittest.mock import patch

import w1_auth_diagnostics as diag
import w1_protocol as frozen
from test_w1_protocol import Backend, FakeClock


class AuthDiagnosticTests(unittest.TestCase):
    def raw(self, value):
        return json.dumps(value).encode()

    def test_initial_error_code_reproduces_old_diagnostic_gap_without_real_body_claim(self):
        clock = FakeClock()
        class Failure(Backend):
            def send(self, q, headers, payload, discard=False):
                self.calls.append(q["id"])
                return frozen.Response(400, b'{"code":400,"error_code":"invalid_credentials","msg":"SENSITIVE"}')
        creds = {"A": frozen.Credential("a@example.invalid", "SYNTHETIC-password"),
                 "B": frozen.Credential("b@example.invalid", "SYNTHETIC-password-B")}
        with tempfile.TemporaryDirectory() as folder:
            backend = Failure(clock)
            old = frozen.Engine.for_testing(backend, folder, clock=clock).run(creds)
        with tempfile.TemporaryDirectory() as folder:
            backend = Failure(FakeClock())
            new = diag.observe_synthetic_run(backend, folder, creds, clock=backend.clock)
            self.assertEqual(list(Path(folder).iterdir()), [])
        self.assertEqual(old["diagnostic"]["reason"], "HTTP")
        self.assertEqual(new["diagnostic"]["reason"], "HTTP")  # Existing semantics unchanged.
        error = new["auth_error_diagnostics"][0]
        self.assertEqual(error["error_code"], "INVALID_CREDENTIALS")
        self.assertEqual(error["code_source"], "ERROR_CODE")
        self.assertEqual(backend.calls, ["Q001"])
        self.assertEqual(set(new["cases"].values()), {"NOT_RUN"})
        self.assertEqual(new["cleanup"], {"A": "NOT_CONFIRMED", "B": "NOT_ATTEMPTED"})
        self.assertNotIn("SENSITIVE", json.dumps(new))

    def test_modern_code_and_initial_numeric_status_are_equivalent(self):
        for body in [{"code": "invalid_credentials"}, {"code": 400, "error_code": "invalid_credentials"},
                     {"error_code": "invalid_credentials"}, {"code": "invalid_credentials", "error_code": "invalid_credentials"}]:
            with self.subTest(body=body):
                self.assertEqual(diag.classify_auth_failure(400, self.raw(body))["error_code"], "INVALID_CREDENTIALS")

    def test_oauth_invalid_grant_is_not_asserted_as_wrong_password(self):
        result = diag.classify_auth_failure(400, self.raw({"error": "invalid_grant", "error_description": "PRIVATE"}))
        self.assertEqual(result["classification"], "OAUTH_ERROR_CODE")
        self.assertEqual(result["error_code"], "INVALID_GRANT")
        self.assertNotIn("PRIVATE", json.dumps(result))

    def test_login_error_allowlist_including_validation_confirmation_captcha_and_throttling(self):
        for code in diag._CODES:
            with self.subTest(code=code):
                result = diag.classify_auth_failure(400, self.raw({"error_code": code, "code": 400, "msg": "PRIVATE"}))
                self.assertEqual(result["error_code"], code.upper())
                self.assertEqual(result["classification"], "AUTH_ERROR_CODE")
        for status in (401, 403, 422, 429, 500, 503):
            self.assertEqual(diag.classify_auth_failure(status, self.raw({"code": "captcha_failed"}))["http_status"], status)

    def test_unknown_codes_and_all_message_fields_are_never_exported_or_inferred(self):
        private = "PRIVATE-password-token-email@example.invalid"
        for body in [{"error_code": private}, {"code": private}, {"error": private},
                     {"msg": "Invalid login credentials"}, {"message": "Invalid login credentials"},
                     {"error_description": "Invalid login credentials"}, {"code": 400, "msg": private}]:
            with self.subTest(body=body):
                result = diag.classify_auth_failure(400, self.raw(body))
                exported = json.dumps(result)
                self.assertNotIn(private, exported)
                self.assertNotIn("INVALID_CREDENTIALS", exported)

    def test_conflicting_code_fields_do_not_pick_a_credential_verdict(self):
        for body in [{"code": "bad_json", "error_code": "invalid_credentials"},
                     {"error_code": "invalid_credentials", "error": "invalid_grant"}]:
            result = diag.classify_auth_failure(400, self.raw(body))
            self.assertEqual(result["classification"], "CONFLICTING_CODES")
            self.assertEqual(result["error_code"], "UNKNOWN")

    def test_numeric_http_status_mismatch_bool_null_and_empty_code_are_ambiguous(self):
        for body, expected in [({"code": 401, "error_code": "invalid_credentials"}, "STATUS_CONFLICT"),
                               ({"code": True}, "INVALID_CODE_FIELD"), ({"error_code": None}, "INVALID_CODE_FIELD"),
                               ({"error_code": []}, "INVALID_CODE_FIELD"), ({"code": ""}, "INVALID_CODE_FIELD"),
                               ({"code": "X" * 129}, "INVALID_CODE_FIELD")]:
            self.assertEqual(diag.classify_auth_failure(400, self.raw(body))["classification"], expected)

    def test_absent_empty_html_invalid_utf8_oversize_are_bounded_and_redacted(self):
        for raw, state in [(None, "ABSENT"), (b"", "EMPTY"), ("secret", "INVALID_TYPE"),
                           (b"<html>secret</html>", "INVALID_JSON_OBJECT"), (b"\xff", "INVALID_UTF8"),
                           (b"x" * (diag.MAX_ERROR_BODY + 1), "TOO_LARGE")]:
            with self.subTest(state=state):
                self.assertEqual(diag.classify_auth_failure(400, raw)["body_state"], state)

    def test_duplicate_keys_nan_deep_json_arrays_and_scalars_fail_closed(self):
        for raw in [b'{"code":"bad_json","code":"invalid_credentials"}', b'{"code":NaN}',
                    b'[]', b'null', b'"secret"', b'{"x":' + b'[' * 2000 + b'0' + b']' * 2000 + b'}']:
            result = diag.classify_auth_failure(400, raw)
            self.assertEqual(result["body_state"], "INVALID_JSON_OBJECT")
            self.assertEqual(result["classification"], "UNCLASSIFIED_HTTP_ERROR")

    def test_output_contains_only_fixed_keys_enums_and_status_no_body_hash_or_length(self):
        allowed_keys = {"version", "http_status", "body_state", "code_source", "error_code", "classification"}
        for key in ("code", "error_code", "error", "message", "msg", "error_description", "access_token", "refresh_token"):
            body = {key: "PRIVATE", "nested": {"secret": "PRIVATE"}}
            result = diag.classify_auth_failure(400, self.raw(body))
            self.assertEqual(set(result), allowed_keys)
            self.assertNotIn("PRIVATE", json.dumps(result))

    def test_non_error_or_non_int_status_rejected_without_echo(self):
        for status in (200, 302, 399, 600, True, "PRIVATE"):
            with self.assertRaisesRegex(ValueError, "^Expected Auth error HTTP status$"):
                diag.classify_auth_failure(status, b"PRIVATE")

    def test_candidate_refuses_real_transport_before_io(self):
        with tempfile.TemporaryDirectory() as folder, patch.object(frozen.HttpTransport, "send") as send:
            with self.assertRaises(frozen.Stop):
                diag.observe_synthetic_run(frozen.HttpTransport(), folder, {})
            send.assert_not_called()

    def test_default_check_has_no_input_transport_or_auth_and_live_flags_rejected(self):
        with patch.object(frozen, "HttpTransport") as transport, patch("getpass.getpass") as prompt, patch("sys.stdout", new=io.StringIO()):
            self.assertEqual(diag.main([]), 0)
            self.assertEqual(diag.main(["--check"]), 0)
            with patch("sys.stderr", new=io.StringIO()), self.assertRaises(SystemExit) as error:
                diag.main(["--live"])
            self.assertEqual(error.exception.code, 2)
            errors = io.StringIO()
            with patch("sys.stderr", new=errors), self.assertRaises(SystemExit):
                diag.main(["--credentials=PRIVATE"])
            self.assertNotIn("PRIVATE", errors.getvalue())
            transport.assert_not_called()
            prompt.assert_not_called()

    def test_live_evidence_directories_refused_before_creation_or_io(self):
        with tempfile.TemporaryDirectory() as root:
            for name in ("m3-w1-live", "M3-R0-LIVE"):
                path = Path(root) / name / "synthetic-run"
                backend = Backend(FakeClock())
                with self.assertRaises(frozen.Stop):
                    diag.observe_synthetic_run(backend, path, {})
                self.assertFalse(path.exists())
                self.assertEqual(backend.calls, [])

    def test_nonempty_directory_preserved_without_dispatch(self):
        with tempfile.TemporaryDirectory() as root:
            marker = Path(root) / "claim.json"
            marker.write_text("immutable synthetic marker")
            backend = Backend(FakeClock())
            with self.assertRaises(frozen.Stop):
                diag.observe_synthetic_run(backend, root, {})
            self.assertEqual(marker.read_text(), "immutable synthetic marker")
            self.assertEqual(backend.calls, [])

    def test_full_synthetic_73_request_flow_and_core_result_unchanged(self):
        creds = {"A": frozen.Credential("a@example.invalid", "secret-A"),
                 "B": frozen.Credential("b@example.invalid", "secret-B")}
        with tempfile.TemporaryDirectory() as old_folder, tempfile.TemporaryDirectory() as new_folder:
            old_clock, new_clock = FakeClock(), FakeClock()
            old_backend, new_backend = Backend(old_clock), Backend(new_clock)
            old = frozen.Engine.for_testing(old_backend, old_folder, clock=old_clock).run(creds)
            new = diag.observe_synthetic_run(new_backend, new_folder, creds, clock=new_clock)
            self.assertEqual({k: new[k] for k in old}, old)
            self.assertEqual(new_backend.calls, old_backend.calls)
            self.assertEqual(len(new_backend.calls), 73)
            self.assertEqual(new["auth_error_diagnostics"], [])
            self.assertFalse(new["candidate_live_permitted"])
            self.assertEqual(new["evidence_scope"], "SYNTHETIC_NOT_LIVE_W1")

    def test_non_auth_errors_are_not_misclassified(self):
        clock = FakeClock()
        backend = Backend(clock)
        original = backend.send
        def send(q, headers, payload, discard=False):
            if q["channel"] == "postgrest":
                backend.calls.append(q["id"])
                return frozen.Response(400, b'{"code":"invalid_credentials"}')
            return original(q, headers, payload, discard)
        backend.send = send
        creds = {"A": frozen.Credential("a@example.invalid", "secret-A"),
                 "B": frozen.Credential("b@example.invalid", "secret-B")}
        with tempfile.TemporaryDirectory() as folder:
            result = diag.observe_synthetic_run(backend, folder, creds, clock=clock)
        self.assertEqual(result["auth_error_diagnostics"], [])

    def test_loopback_actual_wire_preserves_login_route_json_unicode_and_no_retry(self):
        calls = []
        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *_):
                pass
            def do_POST(self):
                body = self.rfile.read(int(self.headers["content-length"]))
                calls.append((self.path, self.headers.get("content-type"), json.loads(body)))
                self.send_response(400)
                self.send_header("content-type", "application/json")
                self.end_headers()
                self.wfile.write(b'{"code":400,"error_code":"bad_json","msg":"PRIVATE"}')
        server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            with tempfile.TemporaryDirectory() as folder:
                transport = frozen.HttpTransport.for_testing(server.server_port)
                creds = {"A": frozen.Credential("a@example.invalid", "Unicode-\u0111\u1eb7c-bi\u1ec7t- +&=  "),
                         "B": frozen.Credential("b@example.invalid", "synthetic-unused")}
                result = diag.observe_synthetic_run(transport, folder, creds, clock=FakeClock())
                files = "".join(p.read_text() for p in Path(folder).glob("*") if p.is_file())
            self.assertEqual(calls, [("/auth/v1/token?grant_type=password", "application/json",
                                     {"email": creds["A"].email, "password": creds["A"].password})])
            self.assertEqual(result["auth_error_diagnostics"][0]["error_code"], "BAD_JSON")
            self.assertNotIn("PRIVATE", json.dumps(result) + files)
            self.assertNotIn(creds["A"].password, json.dumps(result) + files)
            self.assertEqual(result["journal"], "ABSENT")
        finally:
            server.shutdown()
            server.server_close()
            thread.join(timeout=5)


if __name__ == "__main__":
    unittest.main()

