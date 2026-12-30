"""Synthetic W1 backend/transport tests; never real Supabase/Auth."""
import base64
import copy
from datetime import datetime, timedelta, timezone
from decimal import Decimal
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import tempfile
import threading
import time
import unittest
import uuid
from unittest.mock import patch

import r0_runner as common
import w1_protocol as w1


class FakeClock(w1.Clock):
    def __init__(self):
        self.base = datetime(2026, 12, 7, 0, 0, tzinfo=timezone.utc)
        self.tick = 0.0
        self.hook = None

    def now(self):
        return self.base + timedelta(seconds=self.tick)

    def monotonic(self):
        return self.tick

    def sleep(self, seconds):
        self.tick += seconds
        if self.hook:
            self.hook(self.tick)


def token(owner, sid, exp):
    enc = lambda x: base64.urlsafe_b64encode(json.dumps(x).encode()).decode().rstrip("=")
    return enc({"alg": "HS256"}) + "." + enc({"sub": owner, "session_id": sid, "exp": exp}) + ".synthetic-signature"


class Backend:
    synthetic = True

    def __init__(self, clock):
        self.clock = clock
        self.m = w1.scope()
        self.state = {a: {"preference": None, "phases": {}, "metrics": {}} for a in common.OWNERS}
        self.receipts, self.previews, self.tokens = {}, {}, {}
        self.calls = []
        self.fault = None
        self.fail_case = None
        self.secrets = []

    def role(self, headers):
        bearer = headers.get("authorization")
        return next((a for a, t in self.tokens.items() if bearer == "Bearer " + t), None)

    def _reply(self, status, body=None, discard=False):
        return w1.Response(status, None if discard else json.dumps(body).encode())

    def _context(self, actor):
        p = self.state[actor]["preference"]
        now = self.clock.now()
        return {"timezone": None if p is None else "UTC", "preference_version": 0 if p is None else p["version"],
                "calendar": None if p is None else {"today": now.date().isoformat(),
                  "issued_at": now.isoformat(), "valid_until": (now + timedelta(seconds=299)).isoformat()}}

    def _snapshot(self, actor, params):
        rows = self.state[actor]
        value = {"from": params["p_from"], "to": params["p_to"],
                 "phases": sorted(rows["phases"].values(), key=lambda x: (x["start_date"], x["id"])),
                 "metrics": sorted([x for x in rows["metrics"].values() if params["p_from"] <= x["date"] <= params["p_to"]], key=lambda x: (x["date"], x["id"])), "photos": []}
        return {**copy.deepcopy(value), "revision": __import__("hashlib").sha256(common.canonical(value).encode()).hexdigest()}

    def _prepare(self, actor, env):
        state = self.state[actor]
        op, data, version = env["operation"], env["data"], env["expected_version"]
        pref = state["preference"]
        if env["context"] != {"timezone": None if pref is None else "UTC", "preference_version": 0 if pref is None else pref["version"]}:
            return None
        if op == "preference_set":
            return {"timezone": data["timezone"], "version": version + 1} if version == (0 if pref is None else pref["version"]) else None
        metric = op.startswith("metric_")
        rows = state["metrics" if metric else "phases"]
        old = rows.get(data["id"])
        if version != (0 if old is None else old["version"]):
            return None
        if op.endswith("_create") and old is not None:
            return None
        if (op.endswith("_patch") or op.endswith("_delete")) and (old is None or old["deleted"]):
            return None
        if op.endswith("_restore") and (old is None or not old["deleted"]):
            return None
        deleting = op.endswith("_delete")
        if metric:
            if any(x["date"] == data["date"] and x["id"] != data["id"] for x in rows.values()):
                return None
            if old and old["date"] != data["date"]:
                return None
            if not deleting and data["date"] > self.clock.now().date().isoformat():
                return None
            target = {"id": data["id"], "owner_id": common.OWNERS[actor], "date": data["date"],
                      "timezone_snapshot": "UTC" if old is None else old["timezone_snapshot"],
                      "version": version + 1, "deleted": deleting}
            for k in ["weight_kg", "waist_cm"]:
                target[k] = None if deleting else data.get(k, None if old is None else old[k])
            if not deleting and all(target[k] is None for k in ["weight_kg", "waist_cm"]):
                return None
            return target
        content = {k: old[k] if deleting else data[k] for k in ["start_date", "end_date", "name", "objective", "note"]}
        if not deleting and any(not x["deleted"] and x["id"] != data["id"] and
               x["start_date"] <= content["end_date"] and content["start_date"] <= x["end_date"] for x in rows.values()):
            return None
        return {"id": data["id"], "owner_id": common.OWNERS[actor], **content, "version": version + 1, "deleted": deleting}

    def _rpc(self, actor, action, params):
        if action == "context":
            return self._context(actor)
        if action == "snapshot":
            return {"context": self._context(actor), "snapshot": self._snapshot(actor, params)}
        key = (actor, params["p_command_key"])
        envelope = params["p_canonical_envelope"]
        old = self.receipts.get(key)
        if old:
            if old["envelope"] != envelope or (action == "execute" and old["proof"] != params["p_confirmation"]):
                return {"outcome": "unknown", "known_not_applied": False}
            return {"outcome": "applied", "replayed": True, "saved": copy.deepcopy(old["saved"])}
        if action == "lookup":
            return {"outcome": "not_found", "known_not_applied": False}
        env = json.loads(envelope)
        target = self._prepare(actor, env)
        if target is None:
            return {"outcome": "rejected", "known_not_applied": True, "stale": True}
        preview = self.previews.get(key)
        if action == "preview":
            if not preview or preview["expires"] <= self.clock.now():
                wire = {"preview_id": str(uuid.uuid4()), "secret": str(uuid.uuid4())}
                self.secrets += list(wire.values())
                preview = {"wire": wire, "issued": self.clock.now(), "expires": self.clock.now() + timedelta(seconds=300)}
                self.previews[key] = preview
            return {"outcome": "preview", "target": target, "warnings": [], "confirmation": dict(preview["wire"]),
                    "issued_at": preview["issued"].isoformat(), "expires_at": preview["expires"].isoformat()}
        if not preview or preview["expires"] <= self.clock.now() or params["p_confirmation"] != preview["wire"]:
            return {"outcome": "rejected", "known_not_applied": True, "stale": False}
        group = "preference" if env["operation"] == "preference_set" else "metrics" if env["operation"].startswith("metric_") else "phases"
        if group == "preference":
            self.state[actor][group] = copy.deepcopy(target)
        else:
            self.state[actor][group][target["id"]] = copy.deepcopy(target)
        self.receipts[key] = {"envelope": envelope, "proof": dict(preview["wire"]), "saved": copy.deepcopy(target)}
        return {"outcome": "applied", "replayed": False, "saved": target}

    def send(self, q, headers, payload, discard=False):
        self.calls.append(q["id"])
        actor = self.role(headers)
        if q["channel"] == "auth":
            op = q["operation"]
            if op == "password":
                actor = "A" if payload["email"] == "a@example.invalid" else "B"
                if self.fault == "credentials":
                    return self._reply(400, {"code": "invalid_credentials", "message": "private-password-error"})
                actual = "B" if self.fault == "wrong_owner" else actor
                sid = "10000000-0000-0000-0000-00000000000" + ("1" if actor == "A" else "2")
                t = token(common.OWNERS[actual], sid, int(self.clock.now().timestamp()) + (100 if self.fault == "short_token" else 3600))
                self.tokens[actor] = t
                self.secrets.append(t)
                return self._reply(200, {"access_token": t, "refresh_token": "private-refresh", "user": {"id": common.OWNERS[actual]}})
            if op == "getUser":
                return self._reply(200, {"id": common.OWNERS[actor]})
            return self._reply(503 if self.fault == "cleanup" else 204)
        if actor is None:
            return self._reply(401, {"message": "private-denial"})
        if self.fail_case == q["case"] and self.fault == "timeout" and q["action"] in {"preview", "execute"}:
            raise w1.Stop(w1.Reason.TIMEOUT)
        action = q["action"]
        body = self._rpc(actor, action, payload)
        value = {"protocol": "noura-progress-api-v1", "action": "read" if action == "snapshot" else action,
                 "owner_id": common.OWNERS[actor], "request_nonce": payload["p_request_nonce"], "body": body}
        if q["command"]:
            value.update(command_key=payload["p_command_key"], canonical_envelope=payload["p_canonical_envelope"])
        if self.fail_case == q["case"]:
            if self.fault == "nonce":
                value["request_nonce"] = str(uuid.uuid4())
            elif self.fault == "owner":
                value["owner_id"] = common.OWNERS["B"]
            elif self.fault == "target" and body.get("outcome") == "preview":
                body["target"]["version"] += 1
            elif self.fault == "proof" and q["expected"].get("reuse_same_challenge_as"):
                body["confirmation"]["secret"] = str(uuid.uuid4())
            elif self.fault == "receipt" and body.get("outcome") == "applied":
                body["saved"]["version"] += 1
            elif self.fault == "lookup_absent" and action == "lookup":
                value["body"] = {"outcome": "not_found", "known_not_applied": False}
            elif self.fault == "after_commit_timeout" and action == "execute":
                raise w1.Stop(w1.Reason.TIMEOUT)
        return self._reply(200, value, discard)


class ProtocolTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="noura-w1-synthetic-")
        self.addCleanup(self.temp.cleanup)
        self.clock = FakeClock()
        self.backend = Backend(self.clock)
        self.engine = w1.Engine.for_testing(self.backend, self.temp.name, clock=self.clock)
        self.creds = {"A": w1.Credential("a@example.invalid", "private-password-A"),
                      "B": w1.Credential("b@example.invalid", "private-password-B")}

    def run_engine(self):
        return self.engine.run(self.creds)

    def test_full_73_raw_flow_reuse_discard_replay_expiry_and_footprint(self):
        result = self.run_engine()
        self.assertEqual(result["status"], "AWAITING_ADMIN_POSTFLIGHT")
        self.assertEqual(result["evidence_scope"], "SYNTHETIC_NOT_LIVE_W1")
        self.assertEqual(len(result["request_trace"]), 73)
        self.assertEqual(len(set(self.backend.calls)), 73)
        self.assertEqual(set(result["cases"].values()), {"PASS"})
        self.assertEqual(self.backend.state, w1.scope()["disposition"]["expected_final_state"])
        self.assertEqual(len(self.backend.previews), 14)
        self.assertEqual(len(self.backend.receipts), 13)
        self.assertEqual(result["journal"], "RESOLVED_APPLIED")
        self.assertFalse((Path(self.temp.name) / "pending-A_PATCH.json").exists())
        self.assertTrue((Path(self.temp.name) / "resolved-A_PATCH.json").exists())
        self.assertGreaterEqual(result["expiry_wait_seconds"], 302)
        exported = json.dumps(result) + "".join(p.read_text() for p in Path(self.temp.name).glob("*.json"))
        for secret in self.backend.secrets + ["private-refresh", "private-password-A", "private-password-B", "a@example.invalid", "b@example.invalid"]:
            self.assertNotIn(secret, exported)

    def test_wrong_A_identity_stops_before_B_and_cannot_logout_unknown_session(self):
        self.backend.fault = "wrong_owner"
        result = self.run_engine()
        self.assertEqual(self.backend.calls, ["Q001"])
        self.assertEqual(result["diagnostic"]["reason"], "SESSION_USER")
        self.assertEqual(result["cleanup"]["A"], "NOT_CONFIRMED")

    def test_credentials_error_redacted_no_retry(self):
        self.backend.fault = "credentials"
        result = self.run_engine()
        self.assertEqual(result["diagnostic"]["reason"], "INVALID_CREDENTIALS")
        self.assertEqual(len(self.backend.calls), 1)
        self.assertNotIn("private-password-error", json.dumps(result))

    def test_short_token_stops_before_writes(self):
        self.backend.fault = "short_token"
        result = self.run_engine()
        self.assertEqual(result["diagnostic"]["reason"], "TOKEN_TIME")
        self.assertEqual(len(self.backend.calls), 1)
        self.assertEqual(self.backend.receipts, {})

    def test_binding_target_proof_errors_stop_disposition(self):
        for fault in ["nonce", "owner", "target", "proof"]:
            with self.subTest(fault=fault):
                clock = FakeClock()
                backend = Backend(clock)
                backend.fault, backend.fail_case = fault, "W08"
                with tempfile.TemporaryDirectory() as folder:
                    result = w1.Engine.for_testing(backend, folder, clock=clock).run(self.creds)
                self.assertEqual(result["status"], "STOPPED_NOT_PASS_W1")
                self.assertEqual(result["cases"]["W08"], "FAIL")
                self.assertEqual(result["cases"]["D01"], "NOT_RUN")
                self.assertEqual(len(backend.calls), len(set(backend.calls)))

    def test_lost_response_lookup_not_found_keeps_journal_and_never_resends(self):
        self.backend.fault, self.backend.fail_case = "lookup_absent", "W08"
        result = self.run_engine()
        self.assertEqual(result["status"], "STOPPED_NOT_PASS_W1")
        self.assertEqual(result["journal"], "PENDING")
        self.assertTrue((Path(self.temp.name) / "pending-A_PATCH.json").exists())
        self.assertEqual(result["cases"]["D01"], "NOT_RUN")

    def test_unexpected_timeout_after_commit_uses_one_lookup_but_does_not_continue(self):
        self.backend.fault, self.backend.fail_case = "after_commit_timeout", "W03"
        result = self.run_engine()
        self.assertEqual(result["status"], "STOPPED_NOT_PASS_W1")
        self.assertEqual(result["recovery"]["status"], "BOUND_LOOKUP")
        self.assertEqual(result["recovery"]["outcome"], "applied")
        self.assertEqual(result["cases"]["W05"], "NOT_RUN")
        self.assertEqual(result["cases"]["D01"], "NOT_RUN")

    def test_timeout_without_commit_does_not_claim_not_applied_or_erase(self):
        self.backend.fault, self.backend.fail_case = "timeout", "W03"
        result = self.run_engine()
        self.assertEqual(result["recovery"]["outcome"], "not_found")
        self.assertEqual(result["status"], "STOPPED_NOT_PASS_W1")
        self.assertEqual(result["cases"]["D02"], "NOT_RUN")

    def test_journal_IO_failure_prevents_patch_execute_and_stops(self):
        (Path(self.temp.name) / "pending-A_PATCH.json").write_text("existing-synthetic")
        result = self.run_engine()
        self.assertEqual(result["diagnostic"]["reason"], "JOURNAL")
        self.assertEqual(self.backend.state["A"]["metrics"][w1.scope()["entity_ids"]["metric_a"]]["version"], 1)
        self.assertEqual((Path(self.temp.name) / "pending-A_PATCH.json").read_text(), "existing-synthetic")

    def test_cleanup503_not_confirmed_no_fallback(self):
        self.backend.fault = "cleanup"
        result = self.run_engine()
        self.assertEqual(result["status"], "STOPPED_NOT_PASS_W1")
        self.assertEqual(set(result["cleanup"].values()), {"NOT_CONFIRMED"})
        self.assertEqual(result["diagnostic"]["reason"], "CLEANUP")
        self.assertEqual(len(self.backend.calls), 73)

    def test_wait_timebox_failure_stops_before_expired_execute(self):
        def delay(tick):
            if tick >= 30:
                self.clock.tick = 1190
        self.clock.hook = delay
        result = self.run_engine()
        self.assertEqual(result["status"], "STOPPED_NOT_PASS_W1")
        self.assertEqual(result["cases"]["D01"], "NOT_RUN")

    def test_guard_rejects_reorder_or_edited_route_before_IO(self):
        q = copy.deepcopy(self.engine.plan[0])
        q["path"] = "/storage/v1/bucket"
        with self.assertRaises(w1.Stop):
            self.engine.guard(q, {"apikey": self.engine.key}, {})
        with self.assertRaises(w1.Stop):
            self.engine.guard(self.engine.plan[2], {"apikey": self.engine.key}, {})
        self.assertEqual(self.backend.calls, [])

    def test_duplicate_json_nan_and_arbitrary_error_are_never_exported(self):
        self.assertEqual(w1.Stop("private-code").reason, w1.Reason.UNEXPECTED)
        for raw in [b'{"x":1,"x":2}', b'{"x":NaN}', b'private-not-json']:
            with self.assertRaises(w1.Stop):
                w1.decode(raw)

    def test_factories_cannot_select_remote_loopback_endpoint_or_repo_journal(self):
        self.assertTrue(w1.HttpTransport().tls)
        self.assertEqual(w1.HttpTransport().host, w1.HOST)
        with self.assertRaises(w1.Stop):
            w1.Engine.for_testing(w1.HttpTransport(), self.temp.name)
        with self.assertRaises(w1.Stop):
            w1.Engine.for_testing(self.backend, common.REPO)

    def test_transport_origin_and_route_tampering_rejected_before_connect(self):
        transport = w1.HttpTransport()
        transport.host = "other.invalid"
        with patch.object(w1.http.client, "HTTPSConnection") as connect, self.assertRaises(w1.Stop):
            transport.send(self.engine.plan[0], {}, {})
        connect.assert_not_called()
        transport = w1.HttpTransport.for_testing(12345)
        q = copy.deepcopy(self.engine.plan[0])
        q["path"] = "/auth/v1/token?grant_type=refresh_token"
        with patch.object(w1.http.client, "HTTPConnection") as connect, self.assertRaises(w1.Stop):
            transport.send(q, {}, {})
        connect.assert_not_called()

    def test_transport_timeout_including_connect_fences_late_unsent_request(self):
        release = threading.Event()
        done = threading.Event()
        sent = []
        class DelayedConnection:
            def connect(self):
                release.wait(2)
                done.set()
            def request(self, *_args, **_kwargs):
                sent.append(True)
            def close(self):
                pass
        transport = w1.HttpTransport.for_testing(12345, timeout=0.03)
        with patch.object(w1.http.client, "HTTPConnection", return_value=DelayedConnection()):
            with self.assertRaises(w1.Stop) as error:
                transport.send(self.engine.plan[0], {}, {})
            self.assertEqual(error.exception.reason, w1.Reason.TIMEOUT)
            release.set()
            self.assertTrue(done.wait(2))
        self.assertEqual(sent, [])

    def test_guard_rejects_changed_nonce_and_cross_owner_bearer(self):
        for q in self.engine.plan[:4]:
            self.engine._request(q, self.creds)
        q = self.engine.plan[4]
        headers, body = self.engine._wire(q, self.creds)
        bad = dict(body)
        bad["p_request_nonce"] = str(uuid.uuid4())
        with self.assertRaises(w1.Stop):
            self.engine.guard(q, headers, bad)
        headers["authorization"] = "Bearer " + self.engine.sessions["B"].token
        with self.assertRaises(w1.Stop):
            self.engine.guard(q, headers, body)
        self.assertEqual(len(self.backend.calls), 4)

    def test_expired_normal_proof_prevents_execute_without_auto_repreview(self):
        index = next(i for i, q in enumerate(self.engine.plan) if q.get("command") == "A_PREF" and q.get("action") == "preview")
        for q in self.engine.plan[:index + 1]:
            self.engine._request(q, self.creds)
        self.clock.tick += 301
        with self.assertRaises(w1.Stop) as error:
            self.engine._request(self.engine.plan[index + 1], self.creds)
        self.assertEqual(error.exception.reason, w1.Reason.PROOF)
        self.assertEqual(len(self.backend.calls), index + 1)
        self.assertEqual(self.backend.receipts, {})

    def test_clock_drift_in_context_stops_before_preference(self):
        original = self.backend._context
        def wrong_context(actor):
            value = original(actor)
            value["timezone"] = "UTC"
            value["preference_version"] = 1
            value["calendar"] = {"today": "2026-12-07", "issued_at": "2026-12-07T00:01:00Z", "valid_until": "2026-12-07T00:05:00Z"}
            return value
        self.backend._context = wrong_context
        result = self.run_engine()
        self.assertEqual(result["diagnostic"]["reason"], "CONTEXT")
        self.assertEqual(self.backend.receipts, {})
        self.assertEqual(result["cases"]["W01"], "NOT_RUN")

    def test_local_logout_200_is_accepted_but_not_exact_manifest_PASS(self):
        original = self.backend.send
        def unexpected(q, headers, payload, discard=False):
            if q.get("operation") == "logout_local":
                self.backend.calls.append(q["id"])
                return w1.Response(200, b'{}')
            return original(q, headers, payload, discard)
        self.backend.send = unexpected
        result = self.run_engine()
        self.assertEqual(result["status"], "STOPPED_NOT_PASS_W1")
        self.assertEqual(set(result["cleanup"].values()), {"LOCAL_REQUEST_ACCEPTED_NOT_REVOKE_PROOF"})
        self.assertEqual(result["diagnostic"]["reason"], "CLEANUP")

    def test_real_loopback_HTTP_uses_all_73_requests_without_proxy(self):
        backend = self.backend
        by_nonce = {q["parameters"]["p_request_nonce"]: q for q in self.engine.plan if q["channel"] == "postgrest"}
        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *_):
                pass
            def handle_request(self):
                length = int(self.headers.get("content-length", 0))
                payload = json.loads(self.rfile.read(length)) if length else None
                headers = {k.lower(): v for k, v in self.headers.items()}
                if self.path.startswith("/rest/"):
                    q = by_nonce[payload["p_request_nonce"]]
                else:
                    actor = ("A" if payload["email"] == "a@example.invalid" else "B") if payload else backend.role(headers)
                    operation = "password" if "/token?" in self.path else "getUser" if self.command == "GET" else "logout_local"
                    q = next(q for q in backend.m["request_schedule"] if q["channel"] == "auth" and q["actor"] == actor and q["operation"] == operation)
                response = backend.send(q, headers, payload)
                self.send_response(response.status)
                self.send_header("content-type", "application/json")
                self.end_headers()
                if response.body:
                    self.wfile.write(response.body)
            do_GET = handle_request
            do_POST = handle_request
        server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            with tempfile.TemporaryDirectory() as folder:
                engine = w1.Engine.for_testing(w1.HttpTransport.for_testing(server.server_port), folder, clock=self.clock)
                result = engine.run(self.creds)
            self.assertEqual(result["status"], "AWAITING_ADMIN_POSTFLIGHT")
            self.assertEqual(len(backend.calls), 73)
        finally:
            server.shutdown()
            server.server_close()
            thread.join(timeout=5)


if __name__ == "__main__":
    unittest.main()
