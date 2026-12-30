"""Prepare/check a pinned R0 package. No network in this module.

Only explicit --live launches the guarded Dart test with hidden-input credentials
in its child environment. No stored credential discovery or automatic rerun.
"""
from __future__ import annotations

import argparse
import base64
from collections import Counter
from datetime import datetime, timedelta, timezone
import getpass
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import uuid

REPO = Path(__file__).resolve().parents[2]
MANIFEST = REPO / "docs/m3/PROGRESS_M3_R0_RUNNER_MANIFEST_20261206.json"
PROJECT = "wuhxwgbhioooibquvbrt"
OWNERS = {"A": "618d36e7-fbef-4ae2-91f4-48f05e3e9a1e", "B": "5effae06-c2c7-4d3a-b9fe-bec8f25ee050"}
CASES = ["R01", "R02", "R03", "R04", "R05", "R06", "R10"]
TABLES = {"account_preferences", "goal_phases", "daily_metrics", "photos", "previews", "mutation_receipts"}


class ScopeError(Exception):
    def __init__(self, code="R0_CHECK_FAILED"):
        super().__init__(code)


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def read(path):
    try:
        return json.loads(Path(path).read_text(encoding="utf-8-sig"))
    except Exception:
        raise ScopeError("INVALID_JSON_FILE") from None


def stamp(value):
    try:
        result = datetime.fromisoformat(value.replace("Z", "+00:00"))
        if result.tzinfo is None:
            raise ValueError()
        return result.astimezone(timezone.utc)
    except Exception:
        raise ScopeError("INVALID_TIMESTAMP") from None


def utcnow():
    return datetime.now(timezone.utc)


def require(condition, code):
    if not condition:
        raise ScopeError(code)


def canonical(value):
    return json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=False)


def client_safe_key(value):
    if not isinstance(value, str) or not value or re.search(r"\s", value) or value.startswith("sb_secret_"):
        return False
    if value.startswith("sb_publishable_"):
        return len(value) > len("sb_publishable_")
    try:
        parts = value.split(".")
        if len(parts) != 3 or not all(parts):
            return False
        claims = json.loads(base64.urlsafe_b64decode(parts[1] + "=" * (-len(parts[1]) % 4)))
        return isinstance(claims, dict) and claims.get("role") == "anon"
    except Exception:
        return False  # Shape check only; server validates the API key.


def validate_scope(scope):
    require(scope["target"]["project_ref"] == PROJECT and scope["target"]["url"] == f"https://{PROJECT}.supabase.co", "WRONG_TARGET")
    require({a["role"]: a["owner_id"] for a in scope["accounts"]} == OWNERS and len(scope["accounts"]) == 2, "WRONG_ACCOUNTS")
    require([c["id"] for c in scope["proposed_cases"]] == CASES, "WRONG_CASES")
    require(scope["auth_budget"]["auth_requests_max"] == 6 and scope["postgrest_budget"]["total_max"] == 33, "WRONG_BUDGET")
    require(scope["read_range"] == {"from": "2026-12-06", "to": "2026-12-06"}, "WRONG_RANGE")
    uuid.UUID(scope["run_id"])
    keys = []
    for role in OWNERS:
        command = scope["lookup_only_commands"][role]
        keys.append(str(uuid.UUID(command["key"])))
        envelope = command["canonical_envelope"]
        require(hashlib.sha256(envelope.encode()).hexdigest() == command["envelope_sha256"], "ENVELOPE_HASH")
        require(json.loads(envelope) == {"contract": "noura-progress-server-v1", "operation": "preference_set", "expected_version": 0,
            "context": {"timezone": None, "preference_version": 0}, "data": {"timezone": "UTC"}}, "LOOKUP_ONLY_ENVELOPE")
        require(canonical(json.loads(envelope)) == envelope, "ENVELOPE_BYTES")
    require(len(set(keys)) == 2, "DUPLICATE_KEY")


def validate_package(path=MANIFEST, repo=REPO, *, git=True):
    manifest = read(path)
    require(manifest["account_scope_confirmed"] is True and manifest["m2_session_impact_accepted"] is True, "SCOPE_NOT_CONFIRMED")
    require(manifest["purpose"] == "R0_BASIC_7_CASES_READ_ONLY_PROGRESS", "WRONG_PURPOSE")
    require(re.fullmatch(r"docs/m3/PROGRESS_M3_R0_ACCOUNT_SCOPE_20261206(?:_RETRY[1-9][0-9]*)?\.json", manifest["scope_file"]) is not None, "SCOPE_PATH")
    for rel, expected in manifest["source_sha256"].items():
        target = (repo / rel).resolve()
        require(target.is_relative_to(repo.resolve()) and target.is_file() and sha(target) == expected, "SOURCE_PIN_MISMATCH")
    scope = read(repo / manifest["scope_file"])
    validate_scope(scope)
    if git:
        required = set(scope["preflight_expected"]["source_sha256"]) | {manifest["scope_file"],
            "tools/progress_runtime/r0_runner.py", "tools/progress_runtime/r0_metadata.READONLY.sql",
            "test/runtime/support/progress_r0_runner.dart", "test/runtime/progress_r0_live_test.dart"}
        require(required <= set(manifest["source_sha256"]), "INCOMPLETE_SOURCE_PINS")
    require(scope["run_id"] == manifest["run_id"], "RUN_ID_MISMATCH")
    if git:
        def output(*args):
            return subprocess.check_output(["git", *args], cwd=repo, text=True, stderr=subprocess.DEVNULL).strip()
        require(output("rev-parse", "HEAD") == scope["head"] and output("branch", "--show-current") == scope["branch"], "GIT_DRIFT")
        require(not output("diff", "--cached", "--name-only"), "INDEX_NOT_EMPTY")
    return manifest, scope


def unwrap(value):
    """Parse MCP JSON wrappers only; never execute returned text/instructions."""
    for _ in range(10):
        if isinstance(value, str):
            try:
                value = json.loads(value)
            except ValueError:
                match = re.search(r"<untrusted-data-[^>]+>\s*\n(\[[\s\S]*?)\s*\n</untrusted-data-[^>]+>", value)
                require(match is not None, "MCP_WRAPPER_INVALID")
                value = json.loads(match[1])
        elif isinstance(value, dict) and "content" in value:
            require(not value.get("isError"), "MCP_ERROR")
            value = "\n".join(c["text"] for c in value["content"] if c.get("type") == "text")
        elif isinstance(value, dict) and isinstance(value.get("result"), str):
            value = value["result"]
        else:
            return value
    raise ScopeError("MCP_DEPTH")


def validate_metadata(meta, manifest, *, now=None, fresh=True):
    require(meta["evidence_kind"] == "MCP_READONLY_METADATA", "METADATA_KIND")
    project, db = meta["project"], meta["database"]
    require(set(db) == {"observed_at", "current_user", "server_version", "storage_bucket_count", "accounts", "schema", "migrations"}, "METADATA_SHAPE")
    require(project["id"] == PROJECT and project["name"] == "noura-dev" and project["region"] == "ap-southeast-1" and project["status"] == "ACTIVE_HEALTHY", "METADATA_PROJECT")
    require(db["current_user"] == "postgres" and db["server_version"] == "17.11", "METADATA_SERVER")
    require(type(db["storage_bucket_count"]) is int and db["storage_bucket_count"] == 0, "STORAGE_DRIFT")
    accounts = db["accounts"]
    require(len(accounts) == 2 and {a["role"]: a["owner_id"] for a in accounts} == OWNERS, "METADATA_OWNERS")
    for account in accounts:
        require(set(account) == {"role", "owner_id", "user_exists", "email_confirmed", "user_flags_eligible", "profile_guard_eligible", "progress_counts"}, "METADATA_ACCOUNT_SHAPE")
        require(all(account[k] is True for k in ["user_exists", "email_confirmed", "user_flags_eligible", "profile_guard_eligible"]), "PROFILE_FLAGS")
        counts = account["progress_counts"]
        require(set(counts) == TABLES and all(type(v) is int and v == 0 for v in counts.values()), "PROGRESS_NOT_EMPTY")
    schema = {k: v for k, v in db["schema"].items() if k not in {"observed_at", "postgres_version"}}
    require(schema == manifest["expected_schema"], "SCHEMA_DRIFT")
    require(db["migrations"] == manifest["expected_migrations"], "MIGRATION_DRIFT")
    observed = stamp(db["observed_at"])
    if fresh:
        age = (now or utcnow()) - observed
        require(-timedelta(seconds=30) <= age <= timedelta(minutes=5), "METADATA_STALE")
    return observed


def write_new(path, data):
    with Path(path).open("x", encoding="utf-8") as handle:
        json.dump(data, handle, ensure_ascii=False, indent=2)
        handle.write("\n")


def pack_metadata(project_file, sql_file, output, manifest):
    raw_project = unwrap(read(project_file))
    project = {k: raw_project[k] for k in ["id", "name", "region", "status"]}
    rows = unwrap(read(sql_file))
    require(isinstance(rows, list) and len(rows) == 1, "SQL_ROWS")
    data = {"evidence_kind": "MCP_READONLY_METADATA", "project": project, "database": rows[0]["r0_runtime_metadata"],
        "raw_input_sha256": {"project_result": sha(project_file), "sql_result": sha(sql_file)}}
    validate_metadata(data, manifest)
    write_new(output, data)
    return data


def finalize(result_file, preflight_file, postflight_file, output, manifest):
    result, before, after = read(result_file), read(preflight_file), read(postflight_file)
    validate_metadata(before, manifest, fresh=False)
    observed = validate_metadata(after, manifest)
    require(result["evidence_scope"] == "LIVE_JWT_POSTGREST_R0_BASIC" and result["run_id"] == manifest["run_id"], "NOT_LIVE_RESULT")
    require(result["status"] == "AWAITING_ADMIN_POSTFLIGHT", "CORE_NOT_PASS")
    require(set(result) == {"status", "evidence_scope", "run_id", "cases", "deferred", "cleanup", "diagnostic", "request_trace", "fixture_writes", "storage_operations", "flutter_write_gate", "session_revocation_proven", "full_owner_isolation_with_nonempty_data_proven", "started_at", "finished_at"}, "RESULT_SHAPE")
    require(result["diagnostic"] == {"version": "noura-r0-diagnostic-v1", "actor": "B", "stage": "complete", "reason": "none"}, "DIAGNOSTIC_NOT_COMPLETE")
    require(result["cases"] == {**{c: "PASS" for c in CASES if c != "R10"}, "R10": "NOT_RUN"}, "CASE_RESULT")
    require(result["deferred"] == {"R07": "NOT_RUN", "R08": "NOT_RUN", "R09": "NOT_RUN"}, "DEFERRED_CHANGED")
    require(result["cleanup"] == {r: "LOCAL_REQUEST_ACCEPTED_NOT_REVOKE_PROOF" for r in OWNERS}, "CLEANUP_NOT_CONFIRMED")
    trace = result["request_trace"]
    require(len(trace) == 39 and sum(t["channel"] == "auth" for t in trace) == 6, "REQUEST_COUNT")
    expected = [("auth", role, mode, op) for role in OWNERS for mode, op in [("positive", "password"), ("positive", "getUser"), ("cleanup", "logout_local")]]
    rpcs = ["read_progress_context", "read_progress_snapshot", "lookup_progress_receipt"]
    expected += [("rpc", role, "positive", op) for role in OWNERS for op in rpcs]
    expected += [("rpc", "A", mode, op) for mode in ["none", "malformed", "tampered"] for op in rpcs]
    expected += [("table", role, "table", op) for role in ["anon", "A", "B"] for op in TABLES]
    for t in trace:
        require(set(t) == {"channel", "actor", "mode", "operation", "http_status"} and type(t["http_status"]) is int, "TRACE_SHAPE")
    require(Counter(expected) == Counter((t["channel"], t["actor"], t["mode"], t["operation"]) for t in trace), "TRACE_OPERATIONS")
    started, finished = stamp(result["started_at"]), stamp(result["finished_at"])
    require(stamp(before["database"]["observed_at"]) <= started + timedelta(seconds=30) and
        started - stamp(before["database"]["observed_at"]) <= timedelta(minutes=5), "PREFLIGHT_NOT_FRESH_AT_RUN")
    require(finished >= started and observed >= finished and finished - started <= timedelta(minutes=20), "POSTFLIGHT_ORDER")
    require(result["flutter_write_gate"] is False and result["fixture_writes"] == 0 and result["storage_operations"] == 0, "UNEXPECTED_WRITE")
    finalized = {**result, "status": "PASS_R0_BASIC_7_CASES", "cases": {c: "PASS" for c in CASES},
        "preflight_sha256": sha(preflight_file), "postflight_sha256": sha(postflight_file), "raw_result_sha256": sha(result_file),
        "limits": ["R07-R09/W1 NOT_RUN", "Empty A/B snapshots do not prove isolation with nonempty data", "Cleanup accepted is not session-revocation proof", "No native/M3 acceptance"]}
    write_new(output, finalized)
    return finalized


def child_environment(inputs):
    allowed = {"PATH", "SYSTEMROOT", "SYSTEMDRIVE", "WINDIR", "COMSPEC", "PATHEXT", "TEMP", "TMP", "USERPROFILE", "HOMEDRIVE", "HOMEPATH", "APPDATA", "LOCALAPPDATA", "PROGRAMDATA", "PROGRAMFILES", "PROGRAMFILES(X86)", "PROGRAMW6432", "PROCESSOR_ARCHITECTURE", "PROCESSOR_ARCHITEW6432", "NUMBER_OF_PROCESSORS", "OS", "USERNAME", "USERDOMAIN", "PUB_CACHE", "FLUTTER_ROOT"}
    result = {k: v for k, v in os.environ.items() if k.upper() in allowed}
    result.update(inputs)
    return result


def check_bootstrap():
    # Same Flutter/Dart entry and same sanitized Windows environment, but no
    # opt-in/credentials: the live callback MUST SKIP. Check before prompting or
    # consuming a one-shot claim, so platform startup faults cannot trap a run.
    command = [r"C:\flutter\bin\flutter.bat", "--suppress-analytics", "--no-version-check", "test", "--no-pub", "--reporter", "expanded", "test/runtime/progress_r0_live_test.dart"]
    result = subprocess.run(command, cwd=REPO, env=child_environment({}), stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, encoding="utf-8", errors="replace", timeout=180)
    require(result.returncode == 0 and "All tests skipped" in result.stdout, "OFFLINE_DART_BOOTSTRAP_FAILED_NO_AUTH")


def claim(directory, run_id, manifest_file):
    directory.mkdir(parents=True, exist_ok=True)
    write_new(directory / "claim.json", {"run_id": run_id, "manifest_sha256": sha(manifest_file), "status": "CLAIMED_DO_NOT_AUTORETRY", "claimed_at": utcnow().isoformat()})


def live(args, manifest, scope):
    require(manifest.get("live_permitted") is True, "OFFLINE_PACKAGE_ONLY")
    require(args.run_id == manifest["run_id"] and args.m2_idle and args.preflight is not None, "LIVE_OPT_IN_REQUIRED")
    require(sys.stdin.isatty(), "INTERACTIVE_HIDDEN_INPUT_REQUIRED")
    metadata = read(args.preflight)
    validate_metadata(metadata, manifest)
    root = (Path(os.environ["LOCALAPPDATA"]) / "NouraAI/validation/m3-r0-live").resolve()
    directory = (root / manifest["run_id"]).resolve()
    require(directory.is_relative_to(root) and not directory.is_relative_to(REPO.resolve()), "OUTPUT_PATH")
    require(not (directory / "claim.json").exists(), "RUN_ALREADY_CLAIMED")
    check_bootstrap()
    validate_metadata(metadata, manifest)
    key = getpass.getpass("DEV client-safe publishable key (hidden): ")
    require(client_safe_key(key), "CLIENT_KEY_REQUIRED")
    secrets = {"NOURA_R0_PUBLIC_KEY": key}
    try:
        for role in OWNERS:
            secrets[f"NOURA_R0_{role}_EMAIL"] = getpass.getpass(f"{role} login email (hidden): ")
            secrets[f"NOURA_R0_{role}_PASSWORD"] = getpass.getpass(f"{role} password (hidden): ")
            require(all(secrets[f"NOURA_R0_{role}_{k}"] for k in ["EMAIL", "PASSWORD"]), "EMPTY_CREDENTIAL")
        validate_metadata(metadata, manifest)  # Recheck after input delay.
        claim(directory, manifest["run_id"], args.manifest)
        environment = child_environment({**secrets, "NOURA_PROGRESS_R0_LIVE": "approved", "NOURA_R0_RUN_ID": manifest["run_id"],
            "NOURA_R0_MANIFEST": str(Path(args.manifest).resolve()), "NOURA_R0_PREFLIGHT": str(Path(args.preflight).resolve()),
            "NOURA_R0_OUTPUT": str(directory), "NOURA_R0_M2_IDLE": "confirmed"})
        command = [r"C:\flutter\bin\flutter.bat", "--suppress-analytics", "--no-version-check", "test", "--no-pub", "--reporter", "expanded", "test/runtime/progress_r0_live_test.dart"]
        print("R0 one-shot started; raw child output is discarded, not logged.", flush=True)
        child = subprocess.Popen(command, cwd=REPO, env=environment, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            creationflags=subprocess.CREATE_NEW_PROCESS_GROUP if os.name == "nt" else 0, start_new_session=os.name != "nt")
        try:
            code = child.wait(timeout=21 * 60)
        except (subprocess.TimeoutExpired, KeyboardInterrupt):
            # Only this exact newly spawned PID/tree; never name-based cleanup.
            if os.name == "nt":
                subprocess.run(["taskkill", "/PID", str(child.pid), "/T", "/F"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)
            else:
                import signal
                os.killpg(child.pid, signal.SIGTERM)
            try:
                child.wait(timeout=10)
            except subprocess.TimeoutExpired:
                pass  # Retain claim; no cleanup or termination success assumed.
            code = -1
        write_new(directory / "launcher-status.json", {"run_id": manifest["run_id"], "child_exit": code,
            "status": "REQUIRES_SANITIZED_RESULT_AND_ADMIN_POSTFLIGHT", "cleanup_not_assumed": True})
        print("R0 child finished. Preserve claim/result; admin postflight required. No automatic retry.")
        return code
    finally:
        secrets.clear()  # Best-effort references only, not a RAM-zeroization claim.


def main(argv=None):
    class QuietParser(argparse.ArgumentParser):
        def error(self, message):
            self.exit(2, "R0_ARGUMENTS_INVALID_REDACTED\n")
    parser = QuietParser(description=__doc__)
    parser.add_argument("--manifest", default=str(MANIFEST))
    modes = parser.add_mutually_exclusive_group()
    modes.add_argument("--check", action="store_true")
    modes.add_argument("--check-bootstrap", action="store_true")
    modes.add_argument("--live", action="store_true")
    modes.add_argument("--pack-metadata", action="store_true")
    modes.add_argument("--finalize", action="store_true")
    for flag in ["run-id", "preflight", "project-result", "sql-result", "result", "postflight", "output", "claim"]:
        parser.add_argument("--" + flag)
    parser.add_argument("--m2-idle", action="store_true")
    args = parser.parse_args(argv)
    try:
        manifest, scope = validate_package(args.manifest)
        if args.live:
            return live(args, manifest, scope)
        if args.check_bootstrap:
            check_bootstrap()
            print("OFFLINE_DART_BOOTSTRAP_PASS_LIVE_ENTRY_SKIPPED_NO_CREDENTIALS")
            return 0
        if args.pack_metadata:
            require(all([args.project_result, args.sql_result, args.output]), "PACK_ARGUMENTS_REQUIRED")
            pack_metadata(args.project_result, args.sql_result, args.output, manifest)
            print("METADATA_PACK_VALIDATED_NOT_JWT_EVIDENCE")
        elif args.finalize:
            require(all([args.result, args.preflight, args.postflight, args.output]), "FINALIZE_ARGUMENTS_REQUIRED")
            finalize(args.result, args.preflight, args.postflight, args.output, manifest)
            print("PASS_R0_BASIC_7_CASES_WITH_METADATA_POSTFLIGHT")
        else:
            if args.preflight:
                validate_metadata(read(args.preflight), manifest)
            if args.claim:
                marker = read(args.claim)
                require(marker["run_id"] == manifest["run_id"] and marker["manifest_sha256"] == sha(args.manifest), "CLAIM_MISMATCH")
            print(json.dumps({"status": "PACKAGE_CHECK_ONLY_PASS", "run_id": scope["run_id"], "network_requests": 0, "live_executed": False}))
        return 0
    except ScopeError as error:
        print(str(error), file=sys.stderr)
        return 2
    except Exception:
        print("R0_CHECK_OR_LAUNCH_FAILED_REDACTED", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
