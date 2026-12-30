"""RETRY1 offline integration/guard/result tests; no DEV/Auth/SQL fixture calls."""
import copy
from datetime import timedelta
import io
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import tempfile
import threading
from types import SimpleNamespace
import unittest
from unittest.mock import patch

import r0_runner as common
import w1_protocol as frozen
import w1_retry1_protocol as protocol
import w1_retry1_runner as runner
from test_w1_protocol import Backend, FakeClock
from test_w1_runner import meta_fixture


class Retry1Tests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="noura-w1-retry1-synthetic-")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.creds = {"A": protocol.Credential("a@example.invalid", "PRIVATE-A"),
                      "B": protocol.Credential("b@example.invalid", "PRIVATE-B")}

    def put(self, name, value):
        path = self.root / name
        common.write_new(path, value)
        return path

    def engine(self, backend=None):
        clock = FakeClock()
        backend = backend or Backend(clock)
        engine = protocol.Engine.for_testing(backend, self.root / "engine", clock=backend.clock)
        return engine, backend

    def result(self):
        engine, backend = self.engine()
        return engine.run(self.creds), backend

    def test_package_pins_and_live_locked_default(self):
        m, w = runner.validate_package()
        self.assertEqual(m["run_id"], protocol.RETRY_RUN_ID)
        self.assertFalse(w["live_permitted"])
        self.assertFalse(w["auth_start_approved"])
        self.assertFalse(w["flutter_write_gate"])
        self.assertFalse(w["storage_allowed"])

    def test_scope_changes_attempt_identity_only(self):
        effective = protocol.scope()
        self.assertNotEqual(effective["run_id"], frozen.scope()["run_id"])
        effective["run_id"] = protocol.PARENT_RUN_ID
        self.assertEqual(effective, frozen.scope())

    def test_default_and_bootstrap_never_auth(self):
        package = runner.validate_package()
        with patch.object(runner, "validate_package", return_value=package), patch("getpass.getpass") as prompt, \
             patch.object(protocol.Engine, "_live") as engine, patch("sys.stdout", new=io.StringIO()):
            self.assertEqual(runner.main([]), 0)
            prompt.assert_not_called()
            engine.assert_not_called()
        runner.bootstrap(runner.WRAPPER)

    def test_locked_live_child_finalize_and_factory_refuse_before_prompt_or_transport(self):
        m, w = runner.validate_package()
        with patch("getpass.getpass") as prompt, patch.object(frozen, "HttpTransport") as transport:
            for action in ("live", "child"):
                with self.subTest(action=action), self.assertRaises(protocol.Stop):
                    getattr(runner, action)(SimpleNamespace(), m, w)
            with self.assertRaises(protocol.Stop):
                runner.finalize(None, None, None, None, runner.WRAPPER)
            with self.assertRaises(protocol.Stop):
                protocol.Engine._live(self.root, "sb_publishable_synthetic", runner.WRAPPER)
            prompt.assert_not_called()
            transport.assert_not_called()

    def test_direct_live_make_cannot_skip_authorization(self):
        with self.assertRaises(protocol.Stop):
            protocol.Engine._make(SimpleNamespace(synthetic=False), self.root, "sb_publishable_synthetic", FakeClock(), True)

    def test_package_tamper_and_old_start_file_cannot_open_retry(self):
        original = common.read(runner.WRAPPER)
        for mode in ("pin", "parent", "run", "scope", "gate", "old_start", "null_start", "missing_runtime"):
            bad = copy.deepcopy(original)
            if mode == "pin":
                bad["source_sha256"]["tools/progress_runtime/w1_auth_diagnostics.py"] = "0" * 64
            elif mode == "parent":
                bad["parent_run_id"] = protocol.RETRY_RUN_ID
            elif mode == "run":
                bad["run_id"] = protocol.PARENT_RUN_ID
            elif mode == "scope":
                bad["scope_sha256"] = "0" * 64
            elif mode == "gate":
                bad["flutter_write_gate"] = True
            elif mode == "missing_runtime":
                del bad["source_sha256"]["tools/progress_runtime/w1_retry1_protocol.py"]
            else:
                bad.update(live_permitted=True, auth_start_approved=True, runner_review="SELF_REVIEW_PASS_OFFLINE")
                bad["start_authorization_file"] = ("docs/m3/PROGRESS_M3_W1_START_20261207.json" if mode == "old_start" else None)
            with self.subTest(mode=mode), self.assertRaises(protocol.Stop):
                runner.validate_package(self.put(mode + ".json", bad))

    def test_old_run_directory_never_selected_and_claim_exclusive(self):
        with self.assertRaises(protocol.Stop):
            runner.run_directory(protocol.PARENT_RUN_ID)
        self.assertEqual(runner.run_directory(protocol.RETRY_RUN_ID).name, protocol.RETRY_RUN_ID)
        pre = self.put("pre.json", meta_fixture("pre"))
        directory = self.root / "claim"
        runner._claim(directory, runner.WRAPPER, pre)
        claim = common.read(directory / "claim.json")
        self.assertEqual(claim["run_id"], protocol.RETRY_RUN_ID)
        self.assertEqual(claim["parent_run_id"], protocol.PARENT_RUN_ID)
        self.assertEqual(claim["attempt"], "RETRY1")
        with self.assertRaises(FileExistsError):
            runner._claim(directory, runner.WRAPPER, pre)

    def test_synthetic_factory_refuses_nonempty_live_directory_and_real_transport(self):
        for name in ("m3-w1-live", "m3-r0-live"):
            with self.subTest(name=name), self.assertRaises(protocol.Stop):
                protocol.Engine.for_testing(Backend(FakeClock()), self.root / name)
        self.assertFalse((self.root / "m3-w1-live").exists())
        (self.root / "immutable-marker.txt").write_text("synthetic existing evidence")
        with self.assertRaises(protocol.Stop):
            protocol.Engine.for_testing(Backend(FakeClock()), self.root)
        with self.assertRaises(protocol.Stop):
            protocol.Engine.for_testing(frozen.HttpTransport(), self.root / "unused")

    def test_full73_flow_new_identity_same_commands_and_synthetic_kind(self):
        result, backend = self.result()
        self.assertEqual(result["status"], "AWAITING_ADMIN_POSTFLIGHT")
        self.assertEqual(result["run_id"], protocol.RETRY_RUN_ID)
        self.assertEqual(result["parent_run_id"], protocol.PARENT_RUN_ID)
        self.assertEqual(result["attempt"], "RETRY1")
        self.assertEqual(result["evidence_scope"], "SYNTHETIC_NOT_LIVE_W1")
        self.assertEqual(result["auth_error_diagnostics"], [])
        self.assertEqual(len(backend.calls), 73)
        self.assertEqual(len(set(backend.calls)), 73)
        self.assertEqual(backend.state, frozen.scope()["disposition"]["expected_final_state"])
        journal = common.read(self.root / "engine/resolved-A_PATCH.json")
        self.assertEqual(journal["run_id"], protocol.RETRY_RUN_ID)
        self.assertEqual(set(result["cases"].values()), {"PASS"})

    def test_legacy_modern_oauth_unknown_and_malformed_auth400_integrated(self):
        bodies = [(b'{"code":400,"error_code":"invalid_credentials","msg":"PRIVATE"}', "INVALID_CREDENTIALS"),
                  (b'{"code":"bad_json","message":"PRIVATE"}', "BAD_JSON"),
                  (b'{"error":"invalid_grant","error_description":"PRIVATE"}', "INVALID_GRANT"),
                  (b'{"error_code":"PRIVATE"}', "UNKNOWN"), (b'<html>PRIVATE</html>', "ABSENT")]
        for i, (body, expected) in enumerate(bodies):
            class Failure(Backend):
                def send(self, q, headers, payload, discard=False):
                    self.calls.append(q["id"])
                    return frozen.Response(400, body)
            backend = Failure(FakeClock())
            engine = protocol.Engine.for_testing(backend, self.root / str(i), clock=backend.clock)
            result = engine.run(self.creds)
            self.assertEqual(result["auth_error_diagnostics"][0]["error_code"], expected)
            self.assertEqual(result["diagnostic"]["reason"], "HTTP")
            self.assertEqual(backend.calls, ["Q001"])
            self.assertEqual(set(result["cases"].values()), {"NOT_RUN"})
            self.assertEqual(result["cleanup"], {"A": "NOT_CONFIRMED", "B": "NOT_ATTEMPTED"})
            self.assertNotIn("PRIVATE", json.dumps(result))

    def test_error_summary_is_bound_to_B_and_stops_before_rpc(self):
        backend = Backend(FakeClock())
        send = backend.send
        def fail(q, headers, payload, discard=False):
            if q["id"] == "Q003":
                backend.calls.append(q["id"])
                return frozen.Response(400, b'{"code":400,"error_code":"validation_failed"}')
            return send(q, headers, payload, discard=discard)
        backend.send = fail
        engine, _ = self.engine(backend)
        result = engine.run(self.creds)
        self.assertEqual(backend.calls, ["Q001", "Q002", "Q003", "Q072"])
        self.assertEqual(result["auth_error_diagnostics"][0]["actor"], "B")
        self.assertEqual(result["auth_error_diagnostics"][0]["request_id"], "Q003")
        self.assertEqual(result["journal"], "ABSENT")

    def test_cleanup_auth_failure_also_gets_diagnostic_and_does_not_revoke_others(self):
        backend = Backend(FakeClock())
        original = backend.send
        def send(q, headers, payload, discard=False):
            if q["id"] == "Q072":
                backend.calls.append(q["id"])
                return frozen.Response(403, b'{"error_code":"no_authorization","msg":"PRIVATE"}')
            return original(q, headers, payload, discard=discard)
        backend.send = send
        engine, _ = self.engine(backend)
        result = engine.run(self.creds)
        self.assertEqual(result["diagnostic"]["reason"], "CLEANUP")
        self.assertEqual(result["auth_error_diagnostics"][0]["request_id"], "Q072")
        self.assertEqual(result["cleanup"]["A"], "NOT_CONFIRMED")
        self.assertFalse(result["session_revocation_proven"])
        self.assertEqual(len(backend.calls), 73)

    def test_diagnostic_validation_rejects_unbound_extra_raw_or_unknown_output(self):
        result, _ = self.result()
        for mode in ("missing", "extra", "code", "wrong_actor", "duplicate"):
            bad = copy.deepcopy(result)
            item = {"request_id":"Q001","actor":"A","operation":"password","version":"w1-auth-diagnostic-v1",
                    "http_status":400,"body_state":"JSON_OBJECT","code_source":"ERROR_CODE",
                    "error_code":"BAD_JSON","classification":"AUTH_ERROR_CODE"}
            bad["request_trace"][0]["http_status"] = 400
            bad["auth_error_diagnostics"] = [item]
            if mode == "missing":
                bad["auth_error_diagnostics"] = []
            elif mode == "extra":
                item["message"] = "PRIVATE"
            elif mode == "code":
                item["error_code"] = "PRIVATE"
            elif mode == "wrong_actor":
                item["actor"] = "B"
            else:
                bad["auth_error_diagnostics"].append(item)
            with self.subTest(mode=mode), self.assertRaises(protocol.Stop):
                protocol.validate_diagnostics(bad)

    def test_strict_success_contract_rejects_synthetic_old_run_error_and_tamper(self):
        result, _ = self.result()
        with self.assertRaises(protocol.Stop):
            runner.verify_result({**result, "wrapper_sha256":"unit"}, "unit")
        live = {**result, "evidence_scope":"LIVE_JWT_POSTGREST_W1_RAW_HTTP", "wrapper_sha256":"unit"}
        runner.verify_result(live, "unit")  # In-RAM contract unit only, not live evidence.
        for mode in ("old_run", "old_parent", "attempt", "trace", "raw", "diagnostics"):
            bad = copy.deepcopy(live)
            if mode == "old_run": bad["run_id"] = protocol.PARENT_RUN_ID
            elif mode == "old_parent": bad["parent_run_id"] = protocol.RETRY_RUN_ID
            elif mode == "attempt": bad["attempt"] = "RETRY2"
            elif mode == "trace": bad["request_trace"][4]["http_status"] = 400
            elif mode == "raw": bad["message"] = "PRIVATE"
            else: bad["auth_error_diagnostics"] = [{"raw":"PRIVATE"}]
            with self.subTest(mode=mode), self.assertRaises(protocol.Stop):
                runner.verify_result(bad, "unit")

    def test_child_writes_sanitized_diagnostic_result_without_claim_reset(self):
        pre = self.put("child-pre.json", meta_fixture("pre"))
        directory = self.root / "child"
        runner._claim(directory, runner.WRAPPER, pre)
        before = common.sha(directory / "claim.json")
        class Failure(Backend):
            def send(self, q, headers, payload, discard=False):
                self.calls.append(q["id"])
                return frozen.Response(400, b'{"code":400,"error_code":"invalid_credentials","msg":"PRIVATE"}')
        engine, backend = self.engine(Failure(FakeClock()))
        env = {"NOURA_PROGRESS_W1_RETRY1_LIVE":"approved","NOURA_W1_RETRY1_RUN_ID":protocol.RETRY_RUN_ID,
               "NOURA_W1_RETRY1_M2_IDLE":"confirmed","NOURA_W1_RETRY1_WRAPPER":str(runner.WRAPPER),
               "NOURA_W1_RETRY1_PREFLIGHT":str(pre),"NOURA_W1_RETRY1_PUBLIC_KEY":"sb_publishable_synthetic",
               **{"NOURA_W1_RETRY1_"+a+"_"+k:v for a,c in self.creds.items() for k,v in (("EMAIL",c.email),("PASSWORD",c.password))}}
        m, w = runner.validate_package()
        with patch.dict(os.environ, env), patch.object(runner, "run_directory", return_value=directory), \
             patch.object(protocol.Engine, "_live", return_value=engine):
            code = runner.child(SimpleNamespace(wrapper=runner.WRAPPER), m, {**w,"live_permitted":True,"auth_start_approved":True})
        self.assertEqual(code, 1)
        saved = common.read(directory / "result.json")
        self.assertEqual(saved["auth_error_diagnostics"][0]["error_code"], "INVALID_CREDENTIALS")
        self.assertEqual(saved["evidence_scope"], "SYNTHETIC_NOT_LIVE_W1")
        self.assertEqual(before, common.sha(directory / "claim.json"))
        self.assertNotIn("PRIVATE", (directory / "result.json").read_text())
        self.assertEqual(backend.calls, ["Q001"])

    def test_child_old_environment_and_old_wrapper_cannot_construct_transport(self):
        m, w = runner.validate_package()
        env = {"NOURA_PROGRESS_W1_LIVE":"approved","NOURA_W1_RUN_ID":protocol.PARENT_RUN_ID}
        with patch.dict(os.environ, env, clear=True), patch.object(protocol.Engine, "_live") as engine:
            with self.assertRaises(protocol.Stop):
                runner.child(SimpleNamespace(wrapper=runner.WRAPPER), m, {**w,"live_permitted":True,"auth_start_approved":True})
            engine.assert_not_called()

    def test_factory_rechecks_preflight_hash_age_and_pid_before_transport(self):
        # Actual wrapper stays locked; synthetic permission/root mocks isolate factory guards.
        for mode in ("age", "hash", "pid"):
            directory = self.root / mode
            pre = self.put(mode+"-pre.json", meta_fixture("pre", common.utcnow()-timedelta(minutes=6) if mode=="age" else None))
            runner._claim(directory, runner.WRAPPER, pre)
            self.put(mode+"-unused.json", {})
            common.write_new(directory/"started.json", {"run_id":protocol.RETRY_RUN_ID,"pid":os.getpid()+(1 if mode=="pid" else 0)})
            if mode=="hash":
                pre.write_text(pre.read_text()+" ")
            m, w = runner.validate_package()
            with patch.dict(os.environ, {"NOURA_W1_RETRY1_PREFLIGHT":str(pre)}), \
                 patch.object(runner,"validate_package",return_value=(m,{**w,"live_permitted":True,"auth_start_approved":True})), \
                 patch.object(runner,"run_directory",return_value=directory), patch.object(frozen,"HttpTransport") as transport:
                with self.assertRaises(protocol.Stop):
                    protocol.Engine._live(directory,"sb_publishable_synthetic",runner.WRAPPER)
                transport.assert_not_called()

    def test_finalizer_unit_binding_raw_preservation_and_exclusive_output(self):
        result, _ = self.result()
        result.update(evidence_scope="LIVE_JWT_POSTGREST_W1_RAW_HTTP",wrapper_sha256=common.sha(runner.WRAPPER))
        directory = (self.root / "finalizer").resolve()
        directory.mkdir()
        raw = directory/"result.json"
        common.write_new(raw,result)
        pre = self.put("unit-pre.json",meta_fixture("pre",common.stamp(result["started_at"])-timedelta(seconds=20)))
        now = common.stamp(result["finished_at"])+timedelta(seconds=10)
        post = self.put("unit-post.json",meta_fixture("post",now))
        runner._claim(directory,runner.WRAPPER,pre)
        common.write_new(directory/"started.json",{"run_id":protocol.RETRY_RUN_ID})
        common.write_new(directory/"launcher-status.json",{"run_id":protocol.RETRY_RUN_ID,"child_exit":0})
        old_hash=common.sha(raw)
        m,w=runner.validate_package()
        with patch.object(runner,"validate_package",return_value=(m,{**w,"live_permitted":True,"auth_start_approved":True})), \
             patch.object(runner,"run_directory",return_value=directory), patch.object(common,"utcnow",return_value=now):
            final=runner.finalize(raw,pre,post,directory/"finalized.json",runner.WRAPPER)
            self.assertEqual(final["status"],"PASS_W1_RETRY1_RAW_HTTP_18_CASES")
            self.assertEqual(common.sha(raw),old_hash)
            with self.assertRaises(FileExistsError):
                runner.finalize(raw,pre,post,directory/"finalized.json",runner.WRAPPER)

    def test_sensitive_unknown_arguments_are_redacted(self):
        output=io.StringIO()
        with patch("sys.stderr",new=output),self.assertRaises(SystemExit) as error:
            runner.main(["--credentials=PRIVATE"])
        self.assertEqual(error.exception.code,2)
        self.assertNotIn("PRIVATE",output.getvalue())

    def test_actual_loopback73_requests_with_retry_engine_and_no_live_evidence(self):
        backend = Backend(FakeClock())
        by_nonce = {q["parameters"]["p_request_nonce"]: q for q in protocol.scope()["request_schedule"] if q["channel"] == "postgrest"}
        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *_):
                pass
            def handle_request(self):
                length = int(self.headers.get("content-length", 0))
                payload = json.loads(self.rfile.read(length)) if length else None
                headers = {k.lower():v for k,v in self.headers.items()}
                if self.path.startswith("/rest/"):
                    q = by_nonce[payload["p_request_nonce"]]
                else:
                    actor = ("A" if payload["email"] == "a@example.invalid" else "B") if payload else backend.role(headers)
                    operation = "password" if "/token?" in self.path else "getUser" if self.command == "GET" else "logout_local"
                    q = next(q for q in protocol.scope()["request_schedule"] if q["channel"] == "auth" and q["actor"] == actor and q["operation"] == operation)
                response = backend.send(q, headers, payload)
                self.send_response(response.status)
                self.send_header("content-type", "application/json")
                self.end_headers()
                if response.body:
                    self.wfile.write(response.body)
            do_GET = do_POST = handle_request
        server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            engine = protocol.Engine.for_testing(frozen.HttpTransport.for_testing(server.server_port), self.root / "wire", clock=backend.clock)
            result = engine.run(self.creds)
            self.assertEqual(result["status"], "AWAITING_ADMIN_POSTFLIGHT")
            self.assertEqual(result["evidence_scope"], "SYNTHETIC_NOT_LIVE_W1")
            self.assertEqual(result["run_id"], protocol.RETRY_RUN_ID)
            self.assertEqual(result["auth_error_diagnostics"], [])
            self.assertEqual(len(backend.calls), 73)
            self.assertEqual(result["journal"], "RESOLVED_APPLIED")
            for secret in backend.secrets + ["PRIVATE-A", "PRIVATE-B", "private-refresh"]:
                self.assertNotIn(secret, json.dumps(result))
        finally:
            server.shutdown()
            server.server_close()
            thread.join(timeout=5)

    def test_retry_engine_timeout_after_commit_reconciles_once_then_stops(self):
        backend = Backend(FakeClock())
        backend.fault, backend.fail_case = "after_commit_timeout", "W03"
        engine, _ = self.engine(backend)
        result = engine.run(self.creds)
        self.assertEqual(result["status"], "STOPPED_NOT_PASS_W1")
        self.assertEqual(result["recovery"]["outcome"], "applied")
        self.assertEqual(result["cases"]["D01"], "NOT_RUN")
        self.assertEqual(len(backend.calls), len(set(backend.calls)))
        self.assertEqual(result["auth_error_diagnostics"], [])

    def test_tampered_previous_run_or_postflight_digest_rejected(self):
        for field in ("previous_run_files", "previous_postflight"):
            wrapper = common.read(runner.WRAPPER)
            if field == "previous_run_files":
                wrapper[field]["result.json"] = "0" * 64
            else:
                wrapper[field]["sha256"] = "0" * 64
            with self.subTest(field=field), self.assertRaises(protocol.Stop):
                runner.validate_package(self.put(field+".json",wrapper))


if __name__ == "__main__":
    unittest.main()

