"""Fixed W1 raw-HTTP diagnostic. No import-time IO/Auth; no app gate changes.

All live entry authorization belongs to w1_runner. Test factories accept only
synthetic transports/loopback. Proofs, credentials and responses stay in RAM.
"""
from __future__ import annotations

import base64
from dataclasses import dataclass, field
from datetime import datetime, timedelta, timezone
from enum import Enum
import hashlib
import http.client
import json
import os
from pathlib import Path
import queue
import re
import ssl
import threading
import time
import uuid

import r0_runner as common

SCOPE_PATH = common.REPO / "docs/m3/PROGRESS_M3_W1_MANIFEST_20261207.json"
SCOPE_SHA = "d0a579492fa472dfcb040248f9675520b3eca235d90216e4b780520d5c2545af"
HOST = "wuhxwgbhioooibquvbrt.supabase.co"
MAX_BODY = 4194304


class Reason(Enum):
    NONE = "NONE"
    SCOPE = "SCOPE"
    GUARD = "GUARD"
    HTTP = "HTTP"
    TRANSPORT = "TRANSPORT"
    TIMEOUT = "TIMEOUT"
    FORMAT = "FORMAT"
    BINDING = "BINDING"
    SESSION_USER = "SESSION_USER"
    JWT = "JWT"
    INVALID_CREDENTIALS = "INVALID_CREDENTIALS"
    TOKEN_TIME = "TOKEN_TIME"
    TIMEBOX = "TIMEBOX"
    CONTEXT = "CONTEXT"
    PREVIEW = "PREVIEW"
    PROOF = "PROOF"
    RECEIPT = "RECEIPT"
    JOURNAL = "JOURNAL"
    EXPIRY = "EXPIRY"
    CLEANUP = "CLEANUP"
    UNEXPECTED = "UNEXPECTED"


class Stop(Exception):
    def __init__(self, reason=Reason.UNEXPECTED):
        self.reason = reason if isinstance(reason, Reason) else Reason.UNEXPECTED
        super().__init__("W1 stopped; sanitized result and postflight required")


def check(condition, reason=Reason.GUARD):
    if not condition:
        raise Stop(reason)


def same(a, b):
    # Unlike Python equality, distinguish bool/int and numeric wire types.
    return common.canonical(a) == common.canonical(b)


def keys(value, expected, reason=Reason.FORMAT):
    check(isinstance(value, dict) and set(value) == set(expected), reason)


def wire_uuid(value):
    try:
        check(isinstance(value, str) and str(uuid.UUID(value)) == value, Reason.FORMAT)
    except (ValueError, TypeError, AttributeError):
        raise Stop(Reason.FORMAT) from None
    return value


def decode(raw):
    def pairs(items):
        result = {}
        for k, v in items:
            check(k not in result, Reason.FORMAT)
            result[k] = v
        return result
    try:
        check(isinstance(raw, bytes) and len(raw) <= MAX_BODY, Reason.FORMAT)
        value = json.loads(raw.decode("utf-8"), object_pairs_hook=pairs,
                           parse_constant=lambda _: (_ for _ in ()).throw(Stop(Reason.FORMAT)))
        check(isinstance(value, dict), Reason.FORMAT)
        return value
    except Stop:
        raise
    except Exception:
        raise Stop(Reason.FORMAT) from None


def scope():
    check(common.sha(SCOPE_PATH) == SCOPE_SHA, Reason.SCOPE)
    return common.read(SCOPE_PATH)


class Clock:
    def now(self):
        return datetime.now(timezone.utc)

    def monotonic(self):
        return time.monotonic()

    def sleep(self, seconds):
        time.sleep(seconds)


@dataclass(repr=False)
class Credential:
    email: str
    password: str


@dataclass(repr=False)
class Session:
    token: str
    sid: str
    expires: datetime
    acquired: float
    budget: float
    verified: bool = False

    def remaining(self, clock):
        return min((self.expires - clock.now()).total_seconds(),
                   self.budget - (clock.monotonic() - self.acquired))


@dataclass(repr=False)
class Proof:
    wire: dict
    actor: str
    sid: str
    target: dict
    received: float
    issued: datetime
    expires: datetime


@dataclass(repr=False)
class Response:
    status: int
    body: bytes | None = field(default=None, repr=False)


class HttpTransport:
    """Direct TLS; no environment proxy, redirect, retry or certificate override.

    A bounded daemon worker includes DNS/connect/read in the wall-clock budget.
    Cancellation fences an unsent request after connect. An already reserved/
    sent request may commit late: callers retain ambiguity, never infer no-write.
    """
    synthetic = False

    def __init__(self):
        self.host, self.port, self.timeout = HOST, 443, 15
        self.tls = True

    @classmethod
    def for_testing(cls, port, timeout=15):
        check(type(port) is int and 0 < port < 65536)
        obj = cls()
        obj.host, obj.port, obj.tls, obj.synthetic = "127.0.0.1", port, False, True
        obj.timeout = timeout
        return obj

    def send(self, request, headers, payload, discard=False):
        check((self.synthetic and self.host == "127.0.0.1" and not self.tls and 0 < self.timeout <= 15) or
              (not self.synthetic and self.host == HOST and self.port == 443 and self.tls and self.timeout == 15))
        plan = {q["id"]: q for q in scope()["request_schedule"]}
        check(request.get("id") in plan and same(request, plan[request["id"]]))
        result = queue.Queue(maxsize=1)
        cancel = threading.Event()
        connection = (http.client.HTTPSConnection(self.host, self.port, timeout=self.timeout,
                      context=ssl.create_default_context()) if self.tls else
                      http.client.HTTPConnection(self.host, self.port, timeout=self.timeout))
        # Capture immutable request bytes/headers; no mutable session lookup in thread.
        body = None if payload is None else common.canonical(payload).encode("utf-8")
        frozen_headers = dict(headers)

        def worker():
            try:
                connection.connect()
                if cancel.is_set():
                    return
                connection.request(request["method"], request["path"], body=body,
                                   headers=frozen_headers)
                response = connection.getresponse()
                raw = response.read(MAX_BODY + 1)
                check(len(raw) <= MAX_BODY, Reason.FORMAT)
                result.put(Response(response.status, None if discard else raw))
            except Exception:
                if not cancel.is_set():
                    result.put(Stop(Reason.TRANSPORT))
            finally:
                connection.close()

        threading.Thread(target=worker, daemon=True).start()
        try:
            outcome = result.get(timeout=self.timeout)
        except queue.Empty:
            cancel.set()
            connection.close()
            raise Stop(Reason.TIMEOUT) from None
        if isinstance(outcome, Stop):
            raise outcome
        return outcome


class Engine:
    def __init__(self, *args, **kwargs):
        raise Stop(Reason.GUARD)

    @classmethod
    def for_testing(cls, transport, directory, key="sb_publishable_synthetic", clock=None):
        check(transport.synthetic is True)
        return cls._make(transport, directory, key, clock or Clock(), False)

    @classmethod
    def _live(cls, directory, key, wrapper_path):
        # Also enforce authorization here, not just at the CLI caller.
        from w1_runner import validate_package, _permit, run_directory
        m, wrapper = validate_package(wrapper_path)
        _permit(wrapper)
        path = Path(directory).resolve()
        check(path == run_directory(m["run_id"]), Reason.JOURNAL)
        claim, marker = common.read(path / "claim.json"), common.read(path / "started.json")
        check(claim["wrapper_sha256"] == common.sha(wrapper_path) and claim["scope_sha256"] == SCOPE_SHA and
              marker["run_id"] == m["run_id"] and marker["pid"] == os.getpid() and
              not (path / "result.json").exists(), Reason.GUARD)
        import w1_metadata as metadata
        preflight = Path(os.environ["NOURA_W1_PREFLIGHT"])
        check(claim["preflight_sha256"] == common.sha(preflight), Reason.SCOPE)
        observed = metadata.validate(common.read(preflight), "pre")
        obj = cls._make(HttpTransport(), directory, key, Clock(), True)
        obj.preflight_observed = observed
        return obj

    @classmethod
    def _make(cls, transport, directory, key, clock, live):
        obj = object.__new__(cls)
        obj.m = scope()
        obj.plan = obj.m["request_schedule"]
        obj.by_id = {q["id"]: q for q in obj.plan}
        obj.commands = obj.m["commands"]
        obj.clock, obj.transport, obj.key, obj.live = clock, transport, key, live
        obj.directory = Path(directory).resolve()
        check(not obj.directory.is_relative_to(common.REPO.resolve()), Reason.JOURNAL)
        check(common.client_safe_key(key), Reason.GUARD)
        obj.directory.mkdir(parents=True, exist_ok=True)
        obj.sessions, obj.proofs, obj.receipts = {}, {}, set()
        obj.trace, obj.used, obj.context = [], set(), {"A": None, "B": None}
        obj.cleanup = {a: "NOT_ATTEMPTED" for a in common.OWNERS}
        obj.cases = {c["id"]: "NOT_RUN" for c in obj.m["cases"]}
        obj.reason, obj.active = Reason.NONE, "START"
        obj.start = clock.monotonic()
        obj.started = clock.now().isoformat()
        obj.stopped = False
        obj.recovery = {"status": "NOT_NEEDED"}
        obj.journal = "ABSENT"
        obj.waited = 0.0
        obj.cleanup_exact = True
        obj.preflight_observed = None
        obj.cleanup_failure_at = None
        obj.next_normal = 0
        obj.recovery_slot = None
        obj.case_last = {c: max(i for i, q in enumerate(obj.plan) if q["case"] == c)
                         for c in obj.cases}
        return obj

    def elapsed(self):
        return self.clock.monotonic() - self.start

    def _session(self, actor, verified=True):
        s = self.sessions.get(actor)
        check(s is not None and (s.verified or not verified), Reason.JWT)
        check(s.remaining(self.clock) > 0, Reason.TOKEN_TIME)
        return s

    def _progress(self, phase):
        # Sanitized progress only; not health payloads, proof, Auth/session fields.
        value = {"run_id": self.m["run_id"], "request_id": self.active,
                 "phase": phase, "attempts": len(self.trace)}
        tmp = self.directory / "progress.tmp"
        tmp.write_text(json.dumps(value), encoding="utf-8")
        tmp.replace(self.directory / "progress.json")

    def _wire(self, q, credentials):
        headers = {"apikey": self.key, "content-type": "application/json"}
        actor = q["actor"]
        if q["channel"] == "auth":
            if q["operation"] == "password":
                cred = credentials[actor]
                check(isinstance(cred, Credential) and cred.email and cred.password)
                payload = {"email": cred.email, "password": cred.password}
            else:
                s = self._session(actor, q["operation"] != "getUser")
                headers["authorization"] = "Bearer " + s.token
                payload = None
        else:
            if actor != "anon":
                headers["authorization"] = "Bearer " + self._session(actor).token
            payload = dict(q["parameters"])
            if q["action"] == "execute":
                alias = q["command"]
                p = self.proofs.get(alias)
                check(p is not None and p.actor == actor and
                      p.sid == self._session(actor).sid, Reason.PROOF)
                if q["case"] == "W16":
                    check(self.waited >= 302 and self.clock.monotonic() - p.received >= 302,
                          Reason.EXPIRY)
                elif q["case"] != "W11":
                    check(self.clock.now() < p.expires and
                          self.clock.monotonic() - p.received < 300, Reason.PROOF)
                else:
                    check(alias in self.receipts, Reason.RECEIPT)
                payload["p_confirmation"] = dict(p.wire)
        return headers, payload

    def guard(self, q, headers, payload, recovery=False, cleanup=False):
        check(q["id"] in self.by_id and same(q, self.by_id[q["id"]]))
        check(q["id"] not in self.used)
        check(self.elapsed() < (1200 if cleanup else 1140), Reason.TIMEBOX)
        check(not self.stopped or recovery or cleanup)
        check(not recovery or (q["channel"] == "postgrest" and q["action"] == "lookup"))
        if recovery:
            check(self.stopped and self.recovery_slot == q["id"])
        elif cleanup:
            check(self.stopped and q.get("operation") == "logout_local")
        else:
            check(self.next_normal < len(self.plan) and self.plan[self.next_normal]["id"] == q["id"])
        auth = sum(t["channel"] == "auth" for t in self.trace)
        check(auth < 6 if q["channel"] == "auth" else len(self.trace) - auth < 67)
        check(len(self.trace) < 73)
        check(headers.get("apikey") == self.key and
              set(headers) <= {"apikey", "content-type", "authorization"})
        if q["channel"] == "postgrest":
            static = {k: v for k, v in payload.items() if k != "p_confirmation"}
            check(same(static, q["parameters"]))
            expected_keys = set(q["parameters"]) | ({"p_confirmation"} if q["action"] == "execute" else set())
            check(set(payload) == expected_keys)
            if q["actor"] == "anon":
                check("authorization" not in headers)
            else:
                s = self._session(q["actor"])
                check(headers.get("authorization") == "Bearer " + s.token)
            if q["action"] == "execute":
                check(same(payload["p_confirmation"], self.proofs[q["command"]].wire), Reason.PROOF)
        elif q["operation"] != "password":
            s = self._session(q["actor"], q["operation"] != "getUser")
            check(headers.get("authorization") == "Bearer " + s.token)
            check(payload is None)

    def _register(self, actor, body):
        try:
            user = body["user"]
            check(user["id"] == common.OWNERS[actor], Reason.SESSION_USER)
            token = body["access_token"]
            check(isinstance(token, str), Reason.JWT)
            parts = token.split(".")
            check(len(parts) == 3 and all(parts), Reason.JWT)
            claims = decode(base64.urlsafe_b64decode(parts[1] + "=" * (-len(parts[1]) % 4)))
            check(claims["sub"] == common.OWNERS[actor] and type(claims["exp"]) is int, Reason.JWT)
            sid = wire_uuid(claims["session_id"])
            expires = datetime.fromtimestamp(claims["exp"], timezone.utc)
            remaining = (expires - self.clock.now()).total_seconds()
            check(remaining >= 1260, Reason.TOKEN_TIME)
            self.sessions[actor] = Session(token, sid, expires, self.clock.monotonic(), remaining)
        except Stop:
            raise
        except Exception:
            raise Stop(Reason.JWT) from None

    def _calendar(self, body, actor):
        keys(body, ["timezone", "preference_version", "calendar"], Reason.CONTEXT)
        configured = self.context[actor] is not None
        check(same(body["preference_version"], 1 if configured else 0), Reason.CONTEXT)
        check(body["timezone"] == ("UTC" if configured else None), Reason.CONTEXT)
        if not configured:
            check(body["calendar"] is None, Reason.CONTEXT)
            return
        c = body["calendar"]
        keys(c, ["today", "issued_at", "valid_until"], Reason.CONTEXT)
        issued, until = common.stamp(c["issued_at"]), common.stamp(c["valid_until"])
        check(c["today"] == issued.date().isoformat() and
              c["today"] >= self.m["date_selection"]["metric_date"], Reason.CONTEXT)
        check(0 < (until - issued).total_seconds() <= 300, Reason.CONTEXT)
        check(abs((self.clock.now() - issued).total_seconds()) <= 30 and
              self.clock.now() < until, Reason.CONTEXT)

    def _base(self, q, value):
        expected_keys = {"protocol", "action", "owner_id", "request_nonce", "body"}
        if q["command"]:
            expected_keys |= {"command_key", "canonical_envelope"}
        keys(value, expected_keys, Reason.BINDING)
        expected = {"protocol": "noura-progress-api-v1",
                    "action": "read" if q["action"] == "snapshot" else q["action"],
                    "owner_id": common.OWNERS[q["actor"]],
                    "request_nonce": q["parameters"]["p_request_nonce"]}
        if q["command"]:
            c = self.commands[q["command"]]
            expected.update(command_key=c["key"], canonical_envelope=c["canonical_envelope"])
        check(all(same(value[k], v) for k, v in expected.items()), Reason.BINDING)
        check(isinstance(value["body"], dict), Reason.FORMAT)
        return value["body"]

    def _rpc(self, q, value, recovery=False):
        body = self._base(q, value)
        action, expected, alias, actor = q["action"], q["expected"], q["command"], q["actor"]
        if action == "context":
            self._calendar(body, actor)
        elif action == "snapshot":
            keys(body, ["snapshot", "context"])
            self._calendar(body["context"], actor)
            snapshot = dict(body["snapshot"])
            keys(snapshot, ["from", "to", "phases", "metrics", "photos", "revision"])
            revision = snapshot.pop("revision")
            check(isinstance(revision, str) and re.fullmatch(r"[0-9a-f]{64}", revision), Reason.BINDING)
            check(same(snapshot, {k: v for k, v in expected["snapshot"].items() if k != "revision"}), Reason.BINDING)
        else:
            outcome = body.get("outcome")
            check(outcome in {"preview", "applied", "rejected", "not_found", "unknown"}, Reason.RECEIPT)
            if not recovery:
                check(outcome == expected["outcome"], Reason.RECEIPT)
            if outcome == "applied":
                keys(body, ["outcome", "replayed", "saved"])
                check(type(body["replayed"]) is bool and
                      (recovery or body["replayed"] is expected["replayed"]), Reason.RECEIPT)
                c = self.commands[alias]
                check(c["kind"] == "apply" and same(body["saved"], c["expected_saved"]), Reason.RECEIPT)
                self.receipts.add(alias)
                if c["envelope"]["operation"] == "preference_set":
                    self.context[actor] = "UTC"
                if action == "lookup" and alias == "A_PATCH" and self.journal == "PENDING":
                    try:
                        old = self.directory / "pending-A_PATCH.json"
                        check(same(common.read(old), self._journal_value()), Reason.JOURNAL)
                        check(not (self.directory / "resolved-A_PATCH.json").exists(), Reason.JOURNAL)
                        old.rename(self.directory / "resolved-A_PATCH.json")
                        self.journal = "RESOLVED_APPLIED"
                    except Stop:
                        raise
                    except Exception:
                        raise Stop(Reason.JOURNAL) from None
            elif outcome in {"rejected", "not_found", "unknown"}:
                keys(body, ["outcome", "known_not_applied"] + (["stale"] if outcome == "rejected" else []))
                check(body["known_not_applied"] is (outcome == "rejected"), Reason.RECEIPT)
                if outcome == "rejected":
                    check(type(body["stale"]) is bool and
                          (recovery or body["stale"] is expected["stale"]), Reason.RECEIPT)
            else:
                keys(body, ["outcome", "target", "warnings", "confirmation", "issued_at", "expires_at"])
                check(same(body["target"], expected["target"]) and body["warnings"] == [], Reason.PREVIEW)
                keys(body["confirmation"], ["preview_id", "secret"], Reason.PROOF)
                for value in body["confirmation"].values():
                    wire_uuid(value)
                issued, expires = common.stamp(body["issued_at"]), common.stamp(body["expires_at"])
                check((expires - issued).total_seconds() == 300 and
                      abs((self.clock.now() - issued).total_seconds()) <= 30 and
                      self.clock.now() < expires, Reason.PREVIEW)
                old = self.proofs.get(alias)
                if old is not None:
                    check(expected["reuse_same_challenge_as"] == alias and
                          same(old.wire, body["confirmation"]) and old.issued == issued and
                          old.expires == expires and old.sid == self._session(actor).sid, Reason.PROOF)
                else:
                    self.proofs[alias] = Proof(dict(body["confirmation"]), actor,
                        self._session(actor).sid, body["target"], self.clock.monotonic(), issued, expires)
            return outcome
        return "verified"

    def _journal_value(self):
        c = self.commands["A_PATCH"]
        return {"run_id": self.m["run_id"], "key": c["key"],
                "canonical_envelope": c["canonical_envelope"], "envelope_sha256": c["envelope_sha256"]}

    def _request(self, q, credentials, recovery=False, cleanup=False):
        self.active = q["id"]
        if self.live and q["channel"] == "auth" and not cleanup:
            check(self.preflight_observed is not None and
                  -30 <= (self.clock.now() - self.preflight_observed).total_seconds() <= 300, Reason.TIMEBOX)
        headers, payload = self._wire(q, credentials)
        self.guard(q, headers, payload, recovery, cleanup)
        if q.get("fault_injection"):
            try:
                common.write_new(self.directory / "pending-A_PATCH.json", self._journal_value())
                self.journal = "PENDING"
            except Exception:
                raise Stop(Reason.JOURNAL) from None
        self.used.add(q["id"])
        if q.get("operation") == "password":
            # Even a response that cannot be bound may have issued a session.
            self.cleanup[q["actor"]] = "NOT_CONFIRMED"
        if not recovery and not cleanup:
            self.next_normal += 1
        entry = {"request_id": q["id"], "channel": q["channel"], "actor": q["actor"],
                 "http_status": None, "binding": "NONE"}
        self.trace.append(entry)
        response = self.transport.send(q, headers, payload, discard=bool(q.get("fault_injection")))
        check(type(response.status) is int and 100 <= response.status < 600, Reason.HTTP)
        entry["http_status"] = response.status
        expected_status = q.get("expected_http") if q["channel"] == "auth" else q["expected"]["http"]
        if response.status != expected_status:
            if q.get("operation") == "password" and response.status == 400:
                try:
                    if decode(response.body).get("code") == "invalid_credentials":
                        raise Stop(Reason.INVALID_CREDENTIALS)
                except Stop as error:
                    if error.reason == Reason.INVALID_CREDENTIALS:
                        raise
            raise Stop(Reason.HTTP)
        if q["actor"] == "anon":
            entry["binding"] = "DENIED"
            return "denied"
        if q.get("fault_injection"):
            check(response.body is None, Reason.GUARD)
            entry["binding"] = "DISCARDED"
            return "discarded"
        if q["channel"] == "auth":
            if q["operation"] == "password":
                self._register(q["actor"], decode(response.body))
            elif q["operation"] == "getUser":
                value = decode(response.body)
                check(value.get("id") == common.OWNERS[q["actor"]], Reason.SESSION_USER)
                self._session(q["actor"], False).verified = True
            outcome = "verified"
        else:
            outcome = self._rpc(q, decode(response.body), recovery)
        entry["binding"] = "VERIFIED"
        return outcome

    def _wait_expiry(self):
        proof = self.proofs["A_EXPIRED"]
        remaining = 302 - (self.clock.monotonic() - proof.received)
        check(remaining > 0 and self.elapsed() + remaining + 120 < 1140, Reason.TIMEBOX)
        check(all(self._session(a).remaining(self.clock) > remaining + 120 for a in common.OWNERS), Reason.TOKEN_TIME)
        while self.clock.monotonic() - proof.received < 302:
            self._progress("WAITING_EXPIRY")
            self.clock.sleep(min(30, 302 - (self.clock.monotonic() - proof.received)))
        self.waited = self.clock.monotonic() - proof.received

    def _recover(self, failed_q, credentials):
        if failed_q.get("channel") != "postgrest" or failed_q.get("action") not in {"preview", "execute"}:
            return
        alias, actor = failed_q["command"], failed_q["actor"]
        if actor not in self.sessions or not self.sessions[actor].verified:
            return
        options = [q for q in self.plan if q.get("action") == "lookup" and
                   q["command"] == alias and q["actor"] == actor and q["id"] not in self.used]
        if not options:
            return
        q = options[0]
        self.recovery_slot = q["id"]
        try:
            outcome = self._request(q, credentials, recovery=True)
            self.recovery = {"status": "BOUND_LOOKUP", "request_id": q["id"], "outcome": outcome}
        except Exception:
            self.recovery = {"status": "NOT_CONFIRMED", "request_id": q["id"]}

    def _cleanup(self, credentials):
        for q in [q for q in self.plan if q.get("operation") == "logout_local"]:
            actor = q["actor"]
            if actor not in self.sessions:
                continue
            self.cleanup[actor] = "NOT_CONFIRMED"
            if not self.sessions[actor].verified:
                continue
            try:
                self._request(q, credentials, cleanup=True)
                self.cleanup[actor] = "LOCAL_REQUEST_ACCEPTED_NOT_REVOKE_PROOF"
            except Exception:
                status = next((t["http_status"] for t in self.trace if t["request_id"] == q["id"]), None)
                if status in (200, 204):
                    self.cleanup[actor] = "LOCAL_REQUEST_ACCEPTED_NOT_REVOKE_PROOF"
                self.cleanup_exact = False
                self.cleanup_failure_at = q["id"]

    def run(self, credentials):
        check(set(credentials) == {"A", "B"})
        normal_done = False
        q = None
        try:
            for i, q in enumerate(self.plan):
                if q.get("operation") == "logout_local":
                    continue
                if q["case"] in {"D01", "D02"}:
                    check(all(self.cases["W%02d" % n] == "PASS" for n in range(1, 17)), Reason.GUARD)
                    if q["case"] == "D02":
                        check(self.cases["D01"] == "PASS", Reason.GUARD)
                if q.get("action") in {"preview", "execute"}:
                    check(all(self._session(a).remaining(self.clock) >=
                              (1260 if not self.receipts else 30) for a in common.OWNERS), Reason.TOKEN_TIME)
                self._request(q, credentials)
                if q["case"] in self.case_last and i == self.case_last[q["case"]]:
                    self.cases[q["case"]] = "PASS"
                self._progress("RUNNING")
                if q["id"] == self.m["waits"][0]["after_request"]:
                    self._wait_expiry()
            normal_done = all(v == "PASS" for v in self.cases.values())
        except Exception as error:
            self.reason = error.reason if isinstance(error, Stop) else Reason.UNEXPECTED
            failed_request = self.active
            self.stopped = True
            if q is not None:
                if q["case"] in self.cases:
                    self.cases[q["case"]] = "FAIL"
                self._recover(q, credentials)
            self.active = failed_request
        finally:
            failure_at = self.active
            self.stopped = True
            self._cleanup(credentials)
            if normal_done and not self.cleanup_exact:
                self.reason = Reason.CLEANUP
                self.active = self.cleanup_failure_at
            else:
                self.active = failure_at if not normal_done else "COMPLETE"
        passed = normal_done and self.cleanup_exact and all(
            v == "LOCAL_REQUEST_ACCEPTED_NOT_REVOKE_PROOF" for v in self.cleanup.values())
        result = {"status": "AWAITING_ADMIN_POSTFLIGHT" if passed else "STOPPED_NOT_PASS_W1",
                  "evidence_scope": "LIVE_JWT_POSTGREST_W1_RAW_HTTP" if self.live else "SYNTHETIC_NOT_LIVE_W1",
                  "run_id": self.m["run_id"], "approved_manifest_sha256": SCOPE_SHA,
                  "cases": self.cases, "cleanup": self.cleanup, "request_trace": self.trace,
                  "diagnostic": {"request_id": self.active, "reason": self.reason.value},
                  "recovery": self.recovery, "journal": self.journal,
                  "verified_receipt_commands": sorted(self.receipts), "expiry_wait_seconds": self.waited,
                  "flutter_write_gate": False, "storage_operations": 0,
                  "session_revocation_proven": False, "sdk_writer_e2e_proven": False,
                  "started_at": self.started, "finished_at": self.clock.now().isoformat()}
        # Best-effort references only; not a RAM-zeroization guarantee.
        self.sessions.clear()
        self.proofs.clear()
        return result
