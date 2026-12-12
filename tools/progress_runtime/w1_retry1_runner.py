"""W1 RETRY1 operator/package/one-shot driver with sanitized Auth diagnostics. Default is OFFLINE, no network/prompt.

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
import w1_runner as frozen_runner
from w1_retry1_protocol import (SCOPE_PATH, SCOPE_SHA, Credential, Engine, Stop, Reason,
    check, same, scope, PARENT_RUN_ID, RETRY_RUN_ID, ATTEMPT, validate_diagnostics)

WRAPPER = common.REPO / "docs/m3/PROGRESS_M3_W1_RETRY1_RUNNER_20261207.json"
RUNTIME_FILES = {
    "tools/progress_runtime/w1_retry1_protocol.py",
    "tools/progress_runtime/w1_retry1_runner.py",
    "tools/progress_runtime/test_w1_retry1.py",
    "tools/progress_runtime/run_w1_retry1_offline_checks.py",
    "tools/progress_runtime/README_W1_RETRY1.md",
    "tools/progress_runtime/w1_auth_diagnostics.py",
}


def _repo_file(rel):
    path = (common.REPO / rel).resolve()
    check(path.is_relative_to(common.REPO.resolve()) and path.is_file(), Reason.SCOPE)
    return path


def validate_package(wrapper=WRAPPER, *, git=True):
    # Frozen validation retains all original schema/ACL/command/source/Git checks.
    original, parent = frozen_runner.validate_package(git=git)
    m, w = scope(), common.read(wrapper)
    check(w["purpose"] == "M3_W1_RETRY1_DIAGNOSTIC_RUNNER" and
          w["run_id"] == RETRY_RUN_ID and w["parent_run_id"] == PARENT_RUN_ID and
          w["attempt"] == ATTEMPT and w["scope_sha256"] == SCOPE_SHA and
          w["scope_file"] == SCOPE_PATH.relative_to(common.REPO).as_posix(), Reason.SCOPE)
    check({**m, "run_id": PARENT_RUN_ID} == original, Reason.SCOPE)
    required = set(parent["source_sha256"]) | RUNTIME_FILES | {
        "docs/m3/PROGRESS_M3_W1_RUNNER_20261207.json",
        "docs/m3/PROGRESS_M3_W1_RESULT_20261207.txt",
        "docs/m3/PROGRESS_M3_W1_RESULT_20261207.receipt.json",
        "docs/m3/PROGRESS_M3_W1_OFFLINE_AUTH_DIAGNOSTICS_20261207.receipt.json"}
    check(required <= set(w["source_sha256"]), Reason.SCOPE)
    for rel, digest in w["source_sha256"].items():
        check(common.sha(_repo_file(rel)) == digest, Reason.SCOPE)
    check(all(w["source_sha256"][p] == digest for p, digest in parent["source_sha256"].items()), Reason.SCOPE)
    # Read only previously sanitized evidence, never credentials/sessions.
    evidence = w["previous_run_files"]
    receipt = common.read(_repo_file("docs/m3/PROGRESS_M3_W1_RESULT_20261207.receipt.json"))
    check(same(evidence, receipt["run_files_sha256"]) and
          common.sha(_repo_file("docs/m3/PROGRESS_M3_W1_RUNNER_20261207.json")) == receipt["wrapper_sha256"], Reason.SCOPE)
    expected_root = (Path(os.environ["LOCALAPPDATA"]) / "NouraAI/validation/m3-w1-live" / PARENT_RUN_ID).resolve()
    check(set(evidence) == {"claim.json", "started.json", "result.json", "launcher-status.json"}, Reason.SCOPE)
    for name, digest in evidence.items():
        check(common.sha(expected_root / name) == digest, Reason.SCOPE)
    old = common.read(expected_root / "result.json")
    check(old["status"] == "STOPPED_NOT_PASS_W1" and old["run_id"] == PARENT_RUN_ID and
          old["request_trace"] == [{"request_id":"Q001","channel":"auth","actor":"A","http_status":400,"binding":"NONE"}] and
          all(v == "NOT_RUN" for v in old["cases"].values()) and
          old["journal"] == "ABSENT" and old["verified_receipt_commands"] == [], Reason.SCOPE)
    post = w["previous_postflight"]
    check(post["sha256"] == receipt["postflight_sha256"] and
          Path(post["file"]).resolve() == (Path(receipt["evidence_directory"]) / "postflight-observed.json").resolve(), Reason.SCOPE)
    check(common.sha(Path(post["file"])) == post["sha256"], Reason.SCOPE)
    observed = common.read(post["file"])
    check(observed["evidence_kind"] == "MCP_READONLY_W1_METADATA" and
          observed["project"]["id"] == common.PROJECT and observed["database"]["phase"] == "post", Reason.SCOPE)
    db = observed["database"]
    check(db["base"]["storage_bucket_count"] == 0 and
          all(all(n == 0 for n in a["progress_counts"].values()) for a in db["base"]["accounts"]) and
          db["namespace"] == {"global_entity_hits":{"goal_phases":0,"daily_metrics":0,"photos":0},
                             "preferences":[],"phases":[],"metrics":[],"previews":[],"receipts":[]}, Reason.SCOPE)
    check(w["scope_approved"] is True and w["retention_approved"] is True and w["build_approved"] is True and
          w["flutter_write_gate"] is False and w["storage_allowed"] is False, Reason.SCOPE)
    if w["live_permitted"] is True:
        check(w["runner_review"] == "SELF_REVIEW_PASS_OFFLINE", Reason.SCOPE)
        rel = w.get("start_authorization_file")
        check(isinstance(rel, str) and re.fullmatch(
              r"docs/m3/PROGRESS_M3_W1_RETRY1_START_[0-9]{8}\.json", rel) is not None and
              rel in w["source_sha256"], Reason.SCOPE)
        start = common.read(_repo_file(rel))
        check(start["run_id"] == RETRY_RUN_ID and start["parent_run_id"] == PARENT_RUN_ID and
              start["scope_sha256"] == SCOPE_SHA and start["auth_start_approved"] is True and
              isinstance(start["owner_statement"], str) and bool(start["owner_statement"].strip()) and
              w["auth_start_approved"] is True, Reason.SCOPE)
    else:
        check(w["live_permitted"] is False and w["auth_start_approved"] is False, Reason.SCOPE)
    return m, w


def _permit(w):
    check(w["live_permitted"] is True and w["auth_start_approved"] is True, Reason.GUARD)


def run_directory(run_id):
    check(run_id == RETRY_RUN_ID and run_id != PARENT_RUN_ID, Reason.GUARD)
    root = (Path(os.environ["LOCALAPPDATA"]) / "NouraAI/validation/m3-w1-live").resolve()
    path = (root / run_id).resolve()
    check(path.is_relative_to(root) and not path.is_relative_to(common.REPO.resolve()), Reason.JOURNAL)
    return path


def bootstrap(wrapper):
    p = subprocess.run([sys.executable, "-B", str(Path(__file__).resolve()), "--wrapper", str(wrapper), "--check"],
                       cwd=common.REPO, env=common.child_environment({}), stdin=subprocess.DEVNULL,
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=60)
    check(p.returncode == 0 and p.stdout.strip() == b"W1_RETRY1_PACKAGE_OFFLINE_CHECK_PASS", Reason.GUARD)


def _claim(directory, wrapper, preflight_file):
    directory.mkdir(parents=True, exist_ok=True)
    common.write_new(directory / "claim.json", {"run_id": scope()["run_id"],
        "wrapper_sha256": common.sha(wrapper), "scope_sha256": SCOPE_SHA,
        "parent_run_id": PARENT_RUN_ID, "attempt": ATTEMPT,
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
    inputs = {"NOURA_W1_RETRY1_PUBLIC_KEY": key}
    try:
        for actor in common.OWNERS:
            inputs["NOURA_W1_RETRY1_" + actor + "_EMAIL"] = getpass.getpass(actor + " email (hidden): ")
            inputs["NOURA_W1_RETRY1_" + actor + "_PASSWORD"] = getpass.getpass(actor + " password (hidden): ")
            check(all(inputs["NOURA_W1_RETRY1_" + actor + "_" + k] for k in ("EMAIL", "PASSWORD")), Reason.GUARD)
        # Package and live metadata recheck after potentially slow input.
        validate_package(args.wrapper)
        metadata.validate(pre, "pre")
        _claim(directory, args.wrapper, args.preflight)
        env = common.child_environment({**inputs, "NOURA_PROGRESS_W1_RETRY1_LIVE": "approved",
            "NOURA_W1_RETRY1_RUN_ID": m["run_id"], "NOURA_W1_RETRY1_WRAPPER": str(Path(args.wrapper).resolve()),
            "NOURA_W1_RETRY1_PREFLIGHT": str(Path(args.preflight).resolve()), "NOURA_W1_RETRY1_M2_IDLE": "confirmed"})
        command = [sys.executable, "-B", str(Path(__file__).resolve()), "--wrapper", str(args.wrapper), "--child"]
        print("W1 RETRY1 one-shot started; raw child output discarded. No automatic retry.", flush=True)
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
        print("W1 RETRY1 child finished. Preserve claim/result. Admin postflight required. Do NOT rerun.")
        return code
    finally:
        inputs.clear()


def child(args, m, w):
    _permit(w)
    env = os.environ
    check(env.get("NOURA_PROGRESS_W1_RETRY1_LIVE") == "approved" and env.get("NOURA_W1_RETRY1_RUN_ID") == m["run_id"] and
          env.get("NOURA_W1_RETRY1_M2_IDLE") == "confirmed", Reason.GUARD)
    check(Path(env["NOURA_W1_RETRY1_WRAPPER"]).resolve() == Path(args.wrapper).resolve(), Reason.GUARD)
    directory = run_directory(m["run_id"])
    claim = common.read(directory / "claim.json")
    check(claim["wrapper_sha256"] == common.sha(args.wrapper) and claim["scope_sha256"] == SCOPE_SHA and
          claim["parent_run_id"] == PARENT_RUN_ID and claim["attempt"] == ATTEMPT and
          claim["run_id"] == m["run_id"] and claim["preflight_sha256"] == common.sha(env["NOURA_W1_RETRY1_PREFLIGHT"]), Reason.SCOPE)
    metadata.validate(common.read(env["NOURA_W1_RETRY1_PREFLIGHT"]), "pre")
    check(not (directory / "result.json").exists(), Reason.GUARD)
    # Exclusive marker precedes Engine/transport construction and all Auth.
    common.write_new(directory / "started.json", {"run_id": m["run_id"], "status": "ENTRY_STARTED_DO_NOT_REPEAT", "pid": os.getpid()})
    engine = Engine._live(directory, env["NOURA_W1_RETRY1_PUBLIC_KEY"], args.wrapper)
    creds = {a: Credential(env["NOURA_W1_RETRY1_" + a + "_EMAIL"], env["NOURA_W1_RETRY1_" + a + "_PASSWORD"]) for a in common.OWNERS}
    try:
        result = engine.run(creds)
        validate_diagnostics(result)
        result["wrapper_sha256"] = common.sha(args.wrapper)
        common.write_new(directory / "result.json", result)
        return 0 if result["status"] == "AWAITING_ADMIN_POSTFLIGHT" else 1
    finally:
        creds.clear()


def verify_result(result, wrapper_sha):
    check(result.get("run_id") == RETRY_RUN_ID and result.get("parent_run_id") == PARENT_RUN_ID and
          result.get("attempt") == ATTEMPT, Reason.SCOPE)
    validate_diagnostics(result)
    check(result["auth_error_diagnostics"] == [], Reason.RECEIPT)
    # Compare unchanged successful73-request contract using the original scope
    # identity in a local copy; the actual RETRY1 file/run binding above is mandatory.
    core = {k:v for k,v in result.items() if k not in {"attempt","parent_run_id","auth_error_diagnostics"}}
    core["run_id"] = PARENT_RUN_ID
    return frozen_runner.verify_result(core, wrapper_sha)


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
          claim["parent_run_id"] == PARENT_RUN_ID and claim["attempt"] == ATTEMPT and
          claim["wrapper_sha256"] == wrapper_sha and claim["scope_sha256"] == SCOPE_SHA and
          claim["preflight_sha256"] == common.sha(preflight_file) and launch["child_exit"] == 0, Reason.SCOPE)
    started, finished = verify_result(result, wrapper_sha)
    observed_pre = metadata.validate(before, "pre", fresh=False)
    observed_post = metadata.validate(after, "post")
    check(-timedelta(seconds=30) <= started - observed_pre <= timedelta(minutes=5) and
          observed_post >= finished, Reason.TIMEBOX)
    final = {**result, "status": "PASS_W1_RETRY1_RAW_HTTP_18_CASES", "preflight_sha256": common.sha(preflight_file),
        "postflight_sha256": common.sha(postflight_file), "raw_result_sha256": common.sha(result_file),
        "limits": ["Raw HTTP only, not Flutter SDK/SQLite/native writer E2E", "R07-R09/Storage/media NOT_RUN",
                   "Local logout accepted is not revocation proof or old-session cleanup", "M3 remains PARTIAL"]}
    common.write_new(output, final)
    return final


def main(argv=None):
    class QuietParser(argparse.ArgumentParser):
        def error(self, _message):
            self.exit(2, "W1_RETRY1_ARGUMENTS_INVALID_REDACTED\n")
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
            print("W1_RETRY1_BOOTSTRAP_OFFLINE_PASS_NO_AUTH")
        elif args.metadata_sql:
            print(metadata.sql(args.phase), end="")
        elif args.pack_metadata:
            check(all([args.phase, args.project_result, args.sql_result, args.output]))
            metadata.pack(args.project_result, args.sql_result, args.output, args.phase)
            print("W1_METADATA_VALIDATED_NOT_RUNTIME_EVIDENCE")
        elif args.finalize:
            finalize(args.result, args.preflight, args.postflight, args.output, args.wrapper)
            print("PASS_W1_RETRY1_RAW_HTTP_18_CASES")
        else:
            if args.preflight:
                metadata.validate(common.read(args.preflight), "pre")
            print("W1_RETRY1_PACKAGE_OFFLINE_CHECK_PASS")
        return 0
    except (Stop, common.ScopeError) as error:
        code = error.reason.value if isinstance(error, Stop) else "INPUT_METADATA"
        print("W1_RETRY1_STOP_" + code, file=sys.stderr)
        return 2
    except Exception:
        print("W1_RETRY1_STOP_UNEXPECTED_REDACTED", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
