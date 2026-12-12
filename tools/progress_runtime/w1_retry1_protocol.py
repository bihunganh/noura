"""W1 RETRY1 engine: frozen request flow with additive sanitized Auth diagnostics."""
from __future__ import annotations

import copy
import os
from pathlib import Path

import r0_runner as common
import w1_protocol as frozen
import w1_auth_diagnostics as diagnostic

SCOPE_PATH, SCOPE_SHA = frozen.SCOPE_PATH, frozen.SCOPE_SHA
PARENT_RUN_ID = "80347497-532d-49e0-990d-f627a16c1424"
RETRY_RUN_ID = "6e4a8306-5fba-447a-bd8a-87cf374cd286"
ATTEMPT = "RETRY1"
_LIVE_CONSTRUCTION = object()
Credential, Stop, Reason = frozen.Credential, frozen.Stop, frozen.Reason
check, same = frozen.check, frozen.same


def scope():
    value = copy.deepcopy(frozen.scope())
    check(value["run_id"] == PARENT_RUN_ID, Reason.SCOPE)
    value["run_id"] = RETRY_RUN_ID  # Attempt identity only; all command bytes stay fixed.
    return value


class _AuthObserver:
    def __init__(self, transport):
        self.transport = transport
        self.synthetic = transport.synthetic
        self.errors = []

    def send(self, q, headers, payload, discard=False):
        response = self.transport.send(q, headers, payload, discard=discard)
        if q["channel"] == "auth" and type(response.status) is int and 400 <= response.status <= 599:
            self.errors.append({"request_id": q["id"], "actor": q["actor"],
                               "operation": q["operation"],
                               **diagnostic.classify_auth_failure(response.status, response.body)})
        return response


class Engine(frozen.Engine):
    @classmethod
    def _make(cls, transport, directory, key, clock, live, *, _permit_token=None):
        path = Path(directory).resolve()
        if live:
            check(_permit_token is _LIVE_CONSTRUCTION, Reason.GUARD)
        if not live:
            check(transport.synthetic is True)
            check(not {"m3-w1-live", "m3-r0-live"}.intersection(p.casefold() for p in path.parts))
            check(not path.exists() or (path.is_dir() and not any(path.iterdir())), Reason.JOURNAL)
            if isinstance(transport, frozen.HttpTransport):
                check(transport.host == "127.0.0.1" and not transport.tls)
        observer = _AuthObserver(transport)
        obj = super()._make(observer, path, key, clock, live)
        obj.m = scope()
        obj.auth_observer = observer
        return obj

    @classmethod
    def _live(cls, directory, key, wrapper_path):
        from w1_retry1_runner import validate_package, _permit, run_directory
        import w1_metadata as metadata
        m, wrapper = validate_package(wrapper_path)
        _permit(wrapper)
        path = Path(directory).resolve()
        check(path == run_directory(m["run_id"]), Reason.JOURNAL)
        claim, marker = common.read(path / "claim.json"), common.read(path / "started.json")
        check(claim["wrapper_sha256"] == common.sha(wrapper_path) and
              claim["scope_sha256"] == SCOPE_SHA and claim["run_id"] == m["run_id"] and
              claim["parent_run_id"] == PARENT_RUN_ID and claim["attempt"] == ATTEMPT and
              marker["run_id"] == m["run_id"] and marker["pid"] == os.getpid() and
              not (path / "result.json").exists(), Reason.GUARD)
        pre = Path(os.environ["NOURA_W1_RETRY1_PREFLIGHT"])
        check(claim["preflight_sha256"] == common.sha(pre), Reason.SCOPE)
        observed = metadata.validate(common.read(pre), "pre")
        obj = cls._make(frozen.HttpTransport(), path, key, frozen.Clock(), True,
                        _permit_token=_LIVE_CONSTRUCTION)
        obj.preflight_observed = observed
        return obj

    def run(self, credentials):
        result = super().run(credentials)
        result.update(attempt=ATTEMPT, parent_run_id=PARENT_RUN_ID,
                      auth_error_diagnostics=self.auth_observer.errors)
        validate_diagnostics(result)
        return result


def validate_diagnostics(result):
    fields = {"request_id", "actor", "operation", "version", "http_status",
              "body_state", "code_source", "error_code", "classification"}
    bodies = {"ABSENT", "INVALID_TYPE", "EMPTY", "TOO_LARGE", "INVALID_UTF8",
              "INVALID_JSON_OBJECT", "JSON_OBJECT"}
    sources = {"NONE", "ERROR_CODE", "CODE", "OAUTH_ERROR", "CONFLICT", "MULTIPLE_MATCHING"}
    classes = {"UNCLASSIFIED_HTTP_ERROR", "STATUS_CONFLICT", "INVALID_CODE_FIELD",
               "CONFLICTING_CODES", "UNKNOWN_CODE", "AUTH_ERROR_CODE", "OAUTH_ERROR_CODE"}
    codes = {v.upper() for v in diagnostic._CODES | diagnostic._OAUTH} | {"ABSENT", "UNKNOWN"}
    errors = result["auth_error_diagnostics"]
    check(isinstance(errors, list) and len(errors) <= 6, Reason.FORMAT)
    plan = {q["id"]: q for q in scope()["request_schedule"] if q["channel"] == "auth"}
    trace = {q["request_id"]: q for q in result["request_trace"]}
    seen = set()
    for item in errors:
        check(isinstance(item, dict) and set(item) == fields, Reason.FORMAT)
        q = plan.get(item["request_id"])
        t = trace.get(item["request_id"])
        check(q is not None and t is not None and item["request_id"] not in seen and
              item["actor"] == q["actor"] == t["actor"] and item["operation"] == q["operation"] and
              t["channel"] == "auth" and type(item["http_status"]) is int and
              400 <= item["http_status"] <= 599 and item["http_status"] == t["http_status"], Reason.BINDING)
        seen.add(item["request_id"])
        check(item["version"] == diagnostic.VERSION and item["body_state"] in bodies and
              item["code_source"] in sources and item["error_code"] in codes and
              item["classification"] in classes, Reason.FORMAT)
    expected = {t["request_id"] for t in result["request_trace"] if t["channel"] == "auth" and
                type(t["http_status"]) is int and 400 <= t["http_status"] <= 599}
    check(seen == expected, Reason.BINDING)
