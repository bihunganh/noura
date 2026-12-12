"""W1 operator/package/one-shot driver. Default is OFFLINE, no network/prompt.

The approved scope never changes. A separate wrapper pins reviewed sources and
remains live-disabled until the owner explicitly starts a future run.
"""
from __future__ import annotations

import argparse
from datetime import timedelta
import getpass
import hashlib
import json
import math
import os
from pathlib import Path
import re
import subprocess
import sys

import r0_runner as common
import w1_metadata as metadata
from w1_protocol import SCOPE_PATH, SCOPE_SHA, Credential, Engine, Stop, Reason, check, same, scope

WRAPPER = common.REPO / "docs/m3/PROGRESS_M3_W1_RUNNER_20261207.json"
APPROVAL = "docs/m3/PROGRESS_M3_W1_OWNER_APPROVAL_20261207.json"
RUNTIME_FILES = {
    "tools/progress_runtime/w1_protocol.py", "tools/progress_runtime/w1_runner.py",
    "tools/progress_runtime/w1_metadata.py", "tools/progress_runtime/README_W1.md",
    "tools/progress_runtime/w1_preflight.READONLY.sql", "tools/progress_runtime/w1_postflight.READONLY.sql",
    "tools/progress_runtime/test_w1_protocol.py", "tools/progress_runtime/test_w1_runner.py",
    "tools/progress_runtime/validate_w1_postgres_local.py",
    "test/supabase/progress_api_postgres_harness.py",
    "supabase/proposals/progress_extension_v01.sql",
    "supabase/proposals/progress_foundation_v01.sql",
}


def _repo_file(rel):
    path = (common.REPO / rel).resolve()
    check(path.is_relative_to(common.REPO.resolve()) and path.is_file(), Reason.SCOPE)
    return path


def validate_package(wrapper=WRAPPER, *, git=True):
    m, w = scope(), common.read(wrapper)
    check(w["purpose"] == "M3_W1_RAW_HTTP_APPROVED_SCOPE_REVIEWED_RUNNER", Reason.SCOPE)
    check(w["scope_file"] == SCOPE_PATH.relative_to(common.REPO).as_posix() and
          w["scope_sha256"] == SCOPE_SHA and w["run_id"] == m["run_id"], Reason.SCOPE)
    required = set(m["source_sha256"]) | RUNTIME_FILES | {APPROVAL, w["scope_file"]}
    check(required <= set(w["source_sha256"]), Reason.SCOPE)
    for rel, sha in w["source_sha256"].items():
        check(common.sha(_repo_file(rel)) == sha, Reason.SCOPE)
    # A wrapper cannot silently supersede the approved dependency pins.
    check(all(w["source_sha256"][p] == sha for p, sha in m["source_sha256"].items()), Reason.SCOPE)
    a = common.read(_repo_file(APPROVAL))
    check(a["approved_manifest_sha256"] == SCOPE_SHA and a["run_id"] == m["run_id"] and
          a["fixture_scope_approved"] is True and a["retained_data_disposition_approved"] is True and
          a["account_ids"] == common.OWNERS and a["auth_start_approved"] is False, Reason.SCOPE)
    for phase in ("pre", "post"):
        check(_repo_file("tools/progress_runtime/w1_" + ("preflight" if phase == "pre" else "postflight") +
                        ".READONLY.sql").read_text(encoding="utf-8") == metadata.sql(phase), Reason.SCOPE)
    check(w["flutter_write_gate"] is False and w["storage_allowed"] is False, Reason.SCOPE)
    if w["live_permitted"] is True:
        check(w["runner_review"] == "SELF_REVIEW_PASS_OFFLINE", Reason.SCOPE)
        rel = w.get("start_authorization_file", "")
        check(re.fullmatch(r"docs/m3/PROGRESS_M3_W1_START_[0-9]{8}\.json", rel) is not None, Reason.SCOPE)
        check(rel in w["source_sha256"], Reason.SCOPE)
        start = common.read(_repo_file(rel))
        check(start["run_id"] == m["run_id"] and start["scope_sha256"] == SCOPE_SHA and
              start["auth_start_approved"] is True and isinstance(start["owner_statement"], str) and
              bool(start["owner_statement"].strip()) and w["auth_start_approved"] is True, Reason.SCOPE)
    else:
        check(w["live_permitted"] is False and w["auth_start_approved"] is False, Reason.SCOPE)
    if git:
        # Preserve host Git config (including empty Windows values) without
        # forwarding W1 credentials/admin/proxy/runtime opt-ins to Git helpers.
        git_env = common.child_environment({})
        git_env.update({k: v for k, v in os.environ.items() if k.upper().startswith("GIT_CONFIG_")})
        def output(*args):
            return subprocess.check_output(["git", *args], cwd=common.REPO,
                     text=True, stderr=subprocess.DEVNULL, env=git_env, timeout=10).strip()
        check(output("branch", "--show-current") == m["git"]["branch"] and
              output("rev-parse", "HEAD") == m["git"]["head"], Reason.SCOPE)
        check(not output("diff", "--cached", "--name-only"), Reason.SCOPE)
    return m, w


def _permit(w):
    check(w["live_permitted"] is True and w["auth_start_approved"] is True, Reason.GUARD)


def run_directory(run_id):
    root = (Path(os.environ["LOCALAPPDATA"]) / "NouraAI/validation/m3-w1-live").resolve()
    path = (root / run_id).resolve()
    check(path.is_relative_to(root) and not path.is_relative_to(common.REPO.resolve()), Reason.JOURNAL)
    return path


def bootstrap(wrapper):
    p = subprocess.run([sys.executable, "-B", str(Path(__file__).resolve()), "--wrapper", str(wrapper), "--check"],
                       cwd=common.REPO, env=common.child_environment({}), stdin=subprocess.DEVNULL,
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=60)
    check(p.returncode == 0 and p.stdout.strip() == b"W1_PACKAGE_OFFLINE_CHECK_PASS", Reason.GUARD)


def _claim(directory, wrapper, preflight_file):
    directory.mkdir(parents=True, exist_ok=True)
    common.write_new(directory / "claim.json", {"run_id": scope()["run_id"],
        "wrapper_sha256": common.sha(wrapper), "scope_sha256": SCOPE_SHA,
        "preflight_sha256": common.sha(preflight_file),
        "claimed_at": common.utcnow().isoformat(), "status": "CLAIMED_DO_NOT_RERUN"})


def _kill_spawned(child):
    if os.name == "nt":
        subprocess.run(["taskkill", "/PID", str(child.pid), "/T", "/F"],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)
    else:
        import signal
        os.killpg(child.pid, signal.SIGTERM)
    try:
        child.wait(timeout=10)
    except subprocess.TimeoutExpired:
        pass


def live(args, m, w):
    _permit(w)  # Before arguments, metadata, prompts, claim or subprocess.
    check(args.run_id == m["run_id"] and args.m2_idle and args.preflight, Reason.GUARD)
    check(sys.stdin.isatty(), Reason.GUARD)
    pre = common.read(args.preflight)
    metadata.validate(pre, "pre")
    directory = run_directory(m["run_id"])
    check(not (directory / "claim.json").exists(), Reason.GUARD)
    bootstrap(args.wrapper)
    metadata.validate(pre, "pre")
    key = getpass.getpass("DEV client-safe publishable key (hidden): ")
    check(common.client_safe_key(key), Reason.GUARD)
    inputs = {"NOURA_W1_PUBLIC_KEY": key}
    try:
        for actor in common.OWNERS:
            inputs["NOURA_W1_" + actor + "_EMAIL"] = getpass.getpass(actor + " email (hidden): ")
            inputs["NOURA_W1_" + actor + "_PASSWORD"] = getpass.getpass(actor + " password (hidden): ")
            check(all(inputs["NOURA_W1_" + actor + "_" + k] for k in ("EMAIL", "PASSWORD")), Reason.GUARD)
        # Package and live metadata recheck after potentially slow input.
        validate_package(args.wrapper)
        metadata.validate(pre, "pre")
        _claim(directory, args.wrapper, args.preflight)
        env = common.child_environment({**inputs, "NOURA_PROGRESS_W1_LIVE": "approved",
            "NOURA_W1_RUN_ID": m["run_id"], "NOURA_W1_WRAPPER": str(Path(args.wrapper).resolve()),
            "NOURA_W1_PREFLIGHT": str(Path(args.preflight).resolve()), "NOURA_W1_M2_IDLE": "confirmed"})
        command = [sys.executable, "-B", str(Path(__file__).resolve()), "--wrapper", str(args.wrapper), "--child"]
        print("W1 one-shot started; raw child output discarded. No automatic retry.", flush=True)
        child = subprocess.Popen(command, cwd=common.REPO, env=env, stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            creationflags=subprocess.CREATE_NEW_PROCESS_GROUP if os.name == "nt" else 0,
            start_new_session=os.name != "nt")
        try:
            code = child.wait(timeout=21 * 60)
        except (subprocess.TimeoutExpired, KeyboardInterrupt):
            _kill_spawned(child)
            code = -1
        common.write_new(directory / "launcher-status.json", {"run_id": m["run_id"], "child_exit": code,
            "status": "PRESERVE_CLAIM_RESULT_ADMIN_POSTFLIGHT_REQUIRED", "cleanup_not_assumed": True})
        print("W1 child finished. Preserve claim/result. Admin postflight required. Do NOT rerun.")
        return code
    finally:
        inputs.clear()


def child(args, m, w):
    _permit(w)
    env = os.environ
    check(env.get("NOURA_PROGRESS_W1_LIVE") == "approved" and env.get("NOURA_W1_RUN_ID") == m["run_id"] and
          env.get("NOURA_W1_M2_IDLE") == "confirmed", Reason.GUARD)
    check(Path(env["NOURA_W1_WRAPPER"]).resolve() == Path(args.wrapper).resolve(), Reason.GUARD)
    directory = run_directory(m["run_id"])
    claim = common.read(directory / "claim.json")
    check(claim["wrapper_sha256"] == common.sha(args.wrapper) and claim["scope_sha256"] == SCOPE_SHA and
          claim["run_id"] == m["run_id"] and claim["preflight_sha256"] == common.sha(env["NOURA_W1_PREFLIGHT"]), Reason.SCOPE)
    metadata.validate(common.read(env["NOURA_W1_PREFLIGHT"]), "pre")
    check(not (directory / "result.json").exists(), Reason.GUARD)
    # Exclusive marker precedes Engine/transport construction and all Auth.
    common.write_new(directory / "started.json", {"run_id": m["run_id"], "status": "ENTRY_STARTED_DO_NOT_REPEAT", "pid": os.getpid()})
    engine = Engine._live(directory, env["NOURA_W1_PUBLIC_KEY"], args.wrapper)
    creds = {a: Credential(env["NOURA_W1_" + a + "_EMAIL"], env["NOURA_W1_" + a + "_PASSWORD"]) for a in common.OWNERS}
    try:
        result = engine.run(creds)
        result["wrapper_sha256"] = common.sha(args.wrapper)
        common.write_new(directory / "result.json", result)
        return 0 if result["status"] == "AWAITING_ADMIN_POSTFLIGHT" else 1
    finally:
        creds.clear()


def verify_result(result, wrapper_sha):
    m = scope()
    check(set(result) == {"status", "evidence_scope", "run_id", "approved_manifest_sha256", "cases", "cleanup",
        "request_trace", "diagnostic", "recovery", "journal", "verified_receipt_commands", "expiry_wait_seconds",
        "flutter_write_gate", "storage_operations", "session_revocation_proven", "sdk_writer_e2e_proven",
        "started_at", "finished_at", "wrapper_sha256"}, Reason.FORMAT)
    check(result["evidence_scope"] == "LIVE_JWT_POSTGREST_W1_RAW_HTTP" and
          result["approved_manifest_sha256"] == SCOPE_SHA and result["wrapper_sha256"] == wrapper_sha and
          result["run_id"] == m["run_id"], Reason.SCOPE)
    check(result["status"] == "AWAITING_ADMIN_POSTFLIGHT", Reason.RECEIPT)
    check(same(result["cases"], {c["id"]: "PASS" for c in m["cases"]}), Reason.RECEIPT)
    check(same(result["cleanup"], {a: "LOCAL_REQUEST_ACCEPTED_NOT_REVOKE_PROOF" for a in common.OWNERS}))
    check(same(result["diagnostic"], {"request_id": "COMPLETE", "reason": "NONE"}) and
          same(result["recovery"], {"status": "NOT_NEEDED"}) and result["journal"] == "RESOLVED_APPLIED")
    check(result["flutter_write_gate"] is False and type(result["storage_operations"]) is int and
          result["storage_operations"] == 0 and result["session_revocation_proven"] is False and
          result["sdk_writer_e2e_proven"] is False)
    check(same(result["verified_receipt_commands"], sorted(k for k, c in m["commands"].items() if c["kind"] == "apply")))
    waited = result["expiry_wait_seconds"]
    check(type(waited) in (int, float) and math.isfinite(waited) and 302 <= waited < 1140, Reason.EXPIRY)
    trace = result["request_trace"]
    check(len(trace) == len(m["request_schedule"]) == 73)
    for t, q in zip(trace, m["request_schedule"]):
        status = q["expected_http"] if q["channel"] == "auth" else q["expected"]["http"]
        binding = "DENIED" if q["actor"] == "anon" else "DISCARDED" if q.get("fault_injection") else "VERIFIED"
        check(same(t, {"request_id": q["id"], "channel": q["channel"], "actor": q["actor"],
                       "http_status": status, "binding": binding}), Reason.BINDING)
    started, finished = common.stamp(result["started_at"]), common.stamp(result["finished_at"])
    check(timedelta(seconds=302) <= finished - started <= timedelta(minutes=20), Reason.TIMEBOX)
    return started, finished


def finalize(result_file, preflight_file, postflight_file, output, wrapper):
    m, w = validate_package(wrapper)
    _permit(w)
    directory = run_directory(m["run_id"])
    check(Path(result_file).resolve() == directory / "result.json" and
          Path(output).resolve() == directory / "finalized.json", Reason.GUARD)
    result, before, after = common.read(result_file), common.read(preflight_file), common.read(postflight_file)
    claim, marker, launch = [common.read(directory / n) for n in ["claim.json", "started.json", "launcher-status.json"]]
    wrapper_sha = common.sha(wrapper)
    check(claim["run_id"] == marker["run_id"] == launch["run_id"] == m["run_id"] and
          claim["wrapper_sha256"] == wrapper_sha and claim["scope_sha256"] == SCOPE_SHA and
          claim["preflight_sha256"] == common.sha(preflight_file) and launch["child_exit"] == 0, Reason.SCOPE)
    started, finished = verify_result(result, wrapper_sha)
    observed_pre = metadata.validate(before, "pre", fresh=False)
    observed_post = metadata.validate(after, "post")
    check(-timedelta(seconds=30) <= started - observed_pre <= timedelta(minutes=5) and
          observed_post >= finished, Reason.TIMEBOX)
    final = {**result, "status": "PASS_W1_RAW_HTTP_18_CASES", "preflight_sha256": common.sha(preflight_file),
        "postflight_sha256": common.sha(postflight_file), "raw_result_sha256": common.sha(result_file),
        "limits": ["Raw HTTP only, not Flutter SDK/SQLite/native writer E2E", "R07-R09/Storage/media NOT_RUN",
                   "Local logout accepted is not revocation proof or old-session cleanup", "M3 remains PARTIAL"]}
    common.write_new(output, final)
    return final


def main(argv=None):
    class QuietParser(argparse.ArgumentParser):
        def error(self, _message):
            self.exit(2, "W1_ARGUMENTS_INVALID_REDACTED\n")
    parser = QuietParser(description=__doc__)
    parser.add_argument("--wrapper", default=str(WRAPPER))
    modes = parser.add_mutually_exclusive_group()
    for name in ["check", "check-bootstrap", "metadata-sql", "pack-metadata", "finalize", "live", "child"]:
        modes.add_argument("--" + name, action="store_true")
    for name in ["phase", "project-result", "sql-result", "preflight", "postflight", "result", "output", "run-id"]:
        parser.add_argument("--" + name)
    parser.add_argument("--m2-idle", action="store_true")
    args = parser.parse_args(argv)
    try:
        m, w = validate_package(args.wrapper)
        if args.live:
            return live(args, m, w)
        if args.child:
            return child(args, m, w)
        if args.check_bootstrap:
            bootstrap(args.wrapper)
            print("W1_BOOTSTRAP_OFFLINE_PASS_NO_AUTH")
        elif args.metadata_sql:
            print(metadata.sql(args.phase), end="")
        elif args.pack_metadata:
            check(all([args.phase, args.project_result, args.sql_result, args.output]))
            metadata.pack(args.project_result, args.sql_result, args.output, args.phase)
            print("W1_METADATA_VALIDATED_NOT_RUNTIME_EVIDENCE")
        elif args.finalize:
            finalize(args.result, args.preflight, args.postflight, args.output, args.wrapper)
            print("PASS_W1_RAW_HTTP_18_CASES")
        else:
            if args.preflight:
                metadata.validate(common.read(args.preflight), "pre")
            print("W1_PACKAGE_OFFLINE_CHECK_PASS")
        return 0
    except (Stop, common.ScopeError) as error:
        code = error.reason.value if isinstance(error, Stop) else "INPUT_METADATA"
        print("W1_STOP_" + code, file=sys.stderr)
        return 2
    except Exception:
        print("W1_STOP_UNEXPECTED_REDACTED", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
