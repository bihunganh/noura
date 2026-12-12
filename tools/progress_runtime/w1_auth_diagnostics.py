"""Offline-only Auth error classifier candidate. Never prompts or creates a live client.

The consumed W1 implementation/pins stay immutable. A future reviewed runner
must explicitly adopt this classifier; this module does not enable a retry.
Only fixed enums/statuses leave the parser. Bodies/messages remain in caller RAM.
"""
from __future__ import annotations

import argparse
from pathlib import Path

import w1_protocol as frozen

MAX_ERROR_BODY = 16384
VERSION = "w1-auth-diagnostic-v1"
_CODES = frozenset({
    "invalid_credentials", "bad_json", "validation_failed", "captcha_failed",
    "email_not_confirmed", "user_banned", "email_provider_disabled",
    "provider_disabled", "over_request_rate_limit", "over_email_send_rate_limit",
    "unexpected_failure", "request_timeout", "bad_jwt", "no_authorization",
    "weak_password", "unknown",
})
_OAUTH = frozenset({
    "invalid_grant", "invalid_request", "unauthorized_client", "access_denied",
    "server_error", "temporarily_unavailable", "unsupported_grant_type",
})


def classify_auth_failure(status, raw):
    """Classify an error response, never infer which credential was wrong.

    Supports initial HTTPError {code:400,error_code:...}, modern {code:...},
    and legacy OAuth {error:...}. Message/msg/error_description are never used.
    Unknown/conflicting/malformed data stays unknown, never a credential verdict.
    """
    if type(status) is not int or not 400 <= status <= 599:
        raise ValueError("Expected Auth error HTTP status")
    result = {"version": VERSION, "http_status": status, "body_state": "ABSENT",
              "code_source": "NONE", "error_code": "ABSENT",
              "classification": "UNCLASSIFIED_HTTP_ERROR"}
    if raw is None:
        return result
    if type(raw) is not bytes:
        return {**result, "body_state": "INVALID_TYPE"}
    if not raw:
        return {**result, "body_state": "EMPTY"}
    if len(raw) > MAX_ERROR_BODY:
        return {**result, "body_state": "TOO_LARGE"}
    try:
        raw.decode("utf-8")
    except UnicodeError:
        return {**result, "body_state": "INVALID_UTF8"}
    try:
        body = frozen.decode(raw)
        pending = [(body, 0)]
        while pending:
            value, depth = pending.pop()
            if depth > 16:
                raise ValueError("Error JSON depth limit")
            if isinstance(value, dict):
                pending.extend((item, depth + 1) for item in value.values())
            elif isinstance(value, list):
                pending.extend((item, depth + 1) for item in value)
    except Exception:
        return {**result, "body_state": "INVALID_JSON_OBJECT"}
    result["body_state"] = "JSON_OBJECT"
    candidates = []
    for field, source in (("error_code", "ERROR_CODE"), ("code", "CODE"), ("error", "OAUTH_ERROR")):
        if field not in body:
            continue
        value = body[field]
        if field == "code" and type(value) is int:
            if value != status:
                return {**result, "classification": "STATUS_CONFLICT"}
            continue  # Initial HTTPError's numeric status is not a machine code.
        if type(value) is not str or not value or len(value) > 128:
            return {**result, "classification": "INVALID_CODE_FIELD"}
        candidates.append((source, value))
    if not candidates:
        return result
    if len({value for _, value in candidates}) > 1:
        return {**result, "code_source": "CONFLICT", "error_code": "UNKNOWN",
                "classification": "CONFLICTING_CODES"}
    source, value = candidates[0]
    if len(candidates) > 1:
        source = "MULTIPLE_MATCHING"
    result["code_source"] = source
    # Use literals from this allowlist, not even a filtered substring of input.
    allowed = _OAUTH if all(s == "OAUTH_ERROR" for s, _ in candidates) else _CODES
    match = next((code for code in allowed if code == value), None)
    if match is None:
        return {**result, "error_code": "UNKNOWN", "classification": "UNKNOWN_CODE"}
    return {**result, "error_code": match.upper(),
            "classification": "OAUTH_ERROR_CODE" if source == "OAUTH_ERROR" else "AUTH_ERROR_CODE"}


class _SyntheticObserver:
    """Test-only adapter; stores summaries, never request headers/body or responses."""
    synthetic = True

    def __init__(self, transport):
        frozen.check(getattr(transport, "synthetic", None) is True)
        if isinstance(transport, frozen.HttpTransport):
            frozen.check(transport.host == "127.0.0.1" and transport.tls is False)
        self.transport = transport
        self.errors = []

    def send(self, request, headers, payload, discard=False):
        response = self.transport.send(request, headers, payload, discard=discard)
        if request["channel"] == "auth" and type(response.status) is int and 400 <= response.status <= 599:
            # IDs/actors come from the same immutable plan used by frozen Engine.
            item = classify_auth_failure(response.status, response.body)
            self.errors.append({"request_id": request["id"], "actor": request["actor"],
                                "operation": request["operation"], **item})
        return response


def observe_synthetic_run(transport, directory, credentials, *, clock=None):
    """Exercise candidate through frozen Engine without any live entry point."""
    path = Path(directory).resolve()
    frozen.check(not {"m3-w1-live", "m3-r0-live"}.intersection(part.casefold() for part in path.parts))
    frozen.check(not path.exists() or (path.is_dir() and not any(path.iterdir())))
    observer = _SyntheticObserver(transport)
    engine = frozen.Engine.for_testing(observer, path, clock=clock)
    result = engine.run(credentials)
    return {**result, "auth_error_diagnostics": observer.errors,
            "diagnostic_candidate": VERSION, "candidate_live_permitted": False}


def main(argv=None):
    class QuietParser(argparse.ArgumentParser):
        def error(self, _message):
            self.exit(2, "W1_AUTH_DIAGNOSTIC_ARGUMENTS_INVALID_REDACTED\n")
    parser = QuietParser(description="OFFLINE ONLY: no Auth, credentials or fixture writes")
    parser.add_argument("--check", action="store_true")
    parser.parse_args(argv)  # No live/child/output/input flags.
    import w1_runner
    w1_runner.validate_package()
    legacy = classify_auth_failure(400, b'{"code":400,"error_code":"invalid_credentials","msg":"ignored"}')
    modern = classify_auth_failure(400, b'{"code":"invalid_credentials","message":"ignored"}')
    if legacy["error_code"] != modern["error_code"] or legacy["error_code"] != "INVALID_CREDENTIALS":
        raise RuntimeError("Offline classifier check failed")
    print("W1_AUTH_DIAGNOSTICS_OFFLINE_CHECK_PASS_NO_AUTH")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

