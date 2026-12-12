"""Offline operator/metadata/finalizer tests. No DEV Auth or database access."""
import copy
from datetime import timedelta
import io
import json
import os
from pathlib import Path
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

import r0_runner as common
import w1_metadata as metadata
import w1_protocol as protocol
import w1_runner as runner
from test_w1_protocol import Backend, FakeClock


def meta_fixture(phase, now=None):
    m = protocol.scope()
    now = now or common.utcnow()
    base = {"observed_at": now.isoformat(), "current_user": "postgres", "server_version": "17.11",
            "schema": copy.deepcopy(m["preflight"]["expected_schema"]), "migrations": m["preflight"]["expected_migrations"],
            "storage_bucket_count": 0, "accounts": []}
    ns = {"global_entity_hits": {"goal_phases": 0, "daily_metrics": 0, "photos": 0},
          "preferences": [], "phases": [], "metrics": [], "previews": [], "receipts": []}
    for a, owner in common.OWNERS.items():
        base["accounts"].append({"role": a, "owner_id": owner, "user_exists": True, "email_confirmed": True,
            "user_flags_eligible": True, "profile_guard_eligible": True,
            "progress_counts": {k: 0 for k in common.TABLES} if phase == "pre" else m["disposition"]["expected_final_counts_per_owner"][a]})
    if phase == "post":
        ns["global_entity_hits"] = {"goal_phases": 2, "daily_metrics": 2, "photos": 0}
        for a, state in m["disposition"]["expected_final_state"].items():
            ns["preferences"].append({"actor": a, **state["preference"]})
            for group in ["phases", "metrics"]:
                ns[group] += [{"actor": a, "row": row} for row in state[group].values()]
        for alias, c in m["commands"].items():
            if c["kind"] in ["apply", "expired"]:
                ns["previews"].append({"actor": c["actor"], "key": c["key"], "envelope_sha256": c["envelope_sha256"],
                    "operation": c["envelope"]["operation"], "expected_version": c["envelope"]["expected_version"],
                    "warnings": [], "ttl_seconds": 300, "expired": alias == "A_EXPIRED"})
            if c["kind"] == "apply":
                ns["receipts"].append({"actor": c["actor"], "key": c["key"], "envelope_sha256": c["envelope_sha256"],
                    "operation": c["envelope"]["operation"], "saved": c["expected_saved"]})
    return {"evidence_kind": "MCP_READONLY_W1_METADATA", "project": {"id": common.PROJECT, "name": "noura-dev",
        "region": "ap-southeast-1", "status": "ACTIVE_HEALTHY"}, "database": {"observed_at": now.isoformat(),
        "phase": phase, "base": base, "namespace": ns}}


class RunnerTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="noura-w1-operator-synthetic-")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.m = protocol.scope()

    def put(self, name, value):
        path = self.root / name
        path.write_text(json.dumps(value), encoding="utf-8")
        return path

    def test_frozen_scope_hash_approval_and_real_offline_wrapper(self):
        m, w = runner.validate_package()
        self.assertEqual(common.sha(protocol.SCOPE_PATH), protocol.SCOPE_SHA)
        self.assertEqual(m["run_id"], self.m["run_id"])
        self.assertFalse(w["live_permitted"])
        self.assertFalse(w["auth_start_approved"])

    def test_offline_live_and_child_refused_before_input_or_process(self):
        m, w = runner.validate_package()
        with patch.object(runner.getpass, "getpass") as prompt, patch.object(runner.subprocess, "Popen") as launch:
            with self.assertRaises(protocol.Stop):
                runner.live(SimpleNamespace(), m, w)
            with self.assertRaises(protocol.Stop):
                runner.child(SimpleNamespace(), m, w)
            prompt.assert_not_called()
            launch.assert_not_called()

    def test_default_check_never_prompts_or_launches(self):
        package = runner.validate_package()
        with patch.object(runner, "validate_package", return_value=package), patch.object(runner.getpass, "getpass") as prompt, patch.object(runner.subprocess, "Popen") as launch, patch("sys.stdout", new=io.StringIO()):
            self.assertEqual(runner.main([]), 0)
            prompt.assert_not_called()
            launch.assert_not_called()

    def test_wrapper_cannot_change_manifest_pin_or_remove_required_source(self):
        w = common.read(runner.WRAPPER)
        for mode in ["scope", "source", "incomplete", "live"]:
            bad = copy.deepcopy(w)
            if mode == "scope":
                bad["scope_sha256"] = "0" * 64
            elif mode == "source":
                bad["source_sha256"]["tools/progress_runtime/w1_protocol.py"] = "0" * 64
            elif mode == "incomplete":
                del bad["source_sha256"]["tools/progress_runtime/w1_metadata.py"]
            else:
                bad["live_permitted"] = True
                bad["auth_start_approved"] = True
            with self.subTest(mode=mode), self.assertRaises(protocol.Stop):
                runner.validate_package(self.put(mode + ".json", bad))

    def test_pre_metadata_empty_and_post_exact_nonempty_both_validate(self):
        for phase in ["pre", "post"]:
            self.assertIsNotNone(metadata.validate(meta_fixture(phase), phase))

    def test_preflight_namespace_collision_or_existing_data_rejected(self):
        for mode in ["id", "counts", "key", "profile", "owner", "schema", "history", "storage"]:
            meta = meta_fixture("pre")
            b, ns = meta["database"]["base"], meta["database"]["namespace"]
            if mode == "id": ns["global_entity_hits"]["daily_metrics"] = 1
            elif mode == "counts": b["accounts"][0]["progress_counts"]["previews"] = 1
            elif mode == "key": ns["previews"] = [{"key": "collision"}]
            elif mode == "profile": b["accounts"][0]["profile_guard_eligible"] = False
            elif mode == "owner": b["accounts"][0]["owner_id"] = common.OWNERS["B"]
            elif mode == "schema": b["schema"]["private_policies"] = 1
            elif mode == "history": b["migrations"] = []
            else: b["storage_bucket_count"] = 1
            with self.subTest(mode=mode), self.assertRaises(protocol.Stop):
                metadata.validate(meta, "pre")

    def test_postflight_historical_receipt_and_tombstones_not_just_counts(self):
        for mode in ["version", "values", "receipt", "key", "count", "extra", "expired", "ttl"]:
            meta = meta_fixture("post")
            ns = meta["database"]["namespace"]
            if mode == "version": ns["metrics"][0]["row"]["version"] = 4
            elif mode == "values": ns["metrics"][0]["row"]["weight_kg"] = "72.00"
            elif mode == "receipt": ns["receipts"][0]["envelope_sha256"] = "0" * 64
            elif mode == "key": ns["previews"][0]["key"] = str(__import__("uuid").uuid4())
            elif mode == "count": meta["database"]["base"]["accounts"][0]["progress_counts"]["daily_metrics"] = True
            elif mode == "extra": ns["receipts"][0]["secret"] = "must-not-persist"
            elif mode == "expired":
                for row in ns["previews"]: row["expired"] = False
            else: ns["previews"][0]["ttl_seconds"] = 301
            with self.subTest(mode=mode), self.assertRaises(protocol.Stop):
                metadata.validate(meta, "post")

    def test_metadata_extra_base_secret_and_synthetic_kind_cannot_pack(self):
        for mode in ["secret", "synthetic", "stale"]:
            meta = meta_fixture("pre")
            if mode == "secret": meta["database"]["base"]["email"] = "must-not-export"
            elif mode == "synthetic": meta["evidence_kind"] = "SYNTHETIC_W1_METADATA"
            else: meta["database"]["observed_at"] = (common.utcnow() - timedelta(minutes=6)).isoformat()
            with self.subTest(mode=mode), self.assertRaises(protocol.Stop):
                metadata.validate(meta, "pre")

    def test_pack_mcp_receipts_is_exclusive_and_post_validated(self):
        meta = meta_fixture("post")
        project = self.put("project.json", meta["project"])
        sql = self.put("sql.json", [{"w1_runtime_metadata": meta["database"]}])
        path = self.root / "post.json"
        metadata.pack(project, sql, path, "post")
        sha = common.sha(path)
        with self.assertRaises(FileExistsError):
            metadata.pack(project, sql, path, "post")
        self.assertEqual(common.sha(path), sha)

    def test_sql_is_pinned_select_only_preflight_does_not_return_saved_values(self):
        import re
        for phase in ["pre", "post"]:
            query = metadata.sql(phase)
            statements = re.sub(r"'(?:''|[^'])*'", "''", query)
            self.assertNotRegex(statements, re.compile(r"\b(INSERT|UPDATE|DELETE|CREATE|ALTER|TRUNCATE)\b", re.I))
            self.assertNotIn("confirmation_secret", query)
            self.assertNotIn("auth.sessions", query)
        self.assertIn("CASE WHEN false THEN p.result_snapshot", metadata.sql("pre"))
        self.assertIn("CASE WHEN true THEN p.result_snapshot", metadata.sql("post"))

    def good_contract_result(self):
        clock = FakeClock()
        backend = Backend(clock)
        engine = protocol.Engine.for_testing(backend, self.root / "engine", clock=clock)
        result = engine.run({"A": protocol.Credential("a@example.invalid", "private-A"),
                             "B": protocol.Credential("b@example.invalid", "private-B")})
        result["wrapper_sha256"] = "synthetic-wrapper-hash"
        return result

    def test_synthetic_engine_result_is_never_real_W1_evidence(self):
        with self.assertRaises(protocol.Stop):
            runner.verify_result(self.good_contract_result(), "synthetic-wrapper-hash")

    def test_result_contract_positive_and_tampered_no_export(self):
        result = self.good_contract_result()
        # Unit-only contract fixture in RAM, not a live receipt or finalized artifact.
        result["evidence_scope"] = "LIVE_JWT_POSTGREST_W1_RAW_HTTP"
        self.assertIsNotNone(runner.verify_result(result, "synthetic-wrapper-hash"))
        for mode in ["trace", "status", "case", "cleanup", "journal", "wait", "extra", "binding", "wrapper"]:
            bad = copy.deepcopy(result)
            if mode == "trace": bad["request_trace"].pop()
            elif mode == "status": bad["status"] = "STOPPED_NOT_PASS_W1"
            elif mode == "case": bad["cases"]["W16"] = "NOT_RUN"
            elif mode == "cleanup": bad["cleanup"]["A"] = "NOT_CONFIRMED"
            elif mode == "journal": bad["journal"] = "PENDING"
            elif mode == "wait": bad["expiry_wait_seconds"] = float("nan")
            elif mode == "extra": bad["access_token"] = "must-not-export"
            elif mode == "binding": bad["request_trace"][0]["binding"] = "NONE"
            else: bad["wrapper_sha256"] = "other"
            with self.subTest(mode=mode), self.assertRaises(protocol.Stop):
                runner.verify_result(bad, "synthetic-wrapper-hash")

    def test_current_offline_wrapper_cannot_finalize_any_result(self):
        with self.assertRaises(protocol.Stop):
            runner.finalize(None, None, None, None, runner.WRAPPER)

    def test_live_engine_factory_cannot_bypass_current_wrapper(self):
        with patch.object(protocol, "HttpTransport") as transport, self.assertRaises(protocol.Stop):
            protocol.Engine._live(self.root, "sb_publishable_synthetic", runner.WRAPPER)
        transport.assert_not_called()

    def test_finalizer_unit_contract_checks_order_and_preserves_raw_result(self):
        # All files/root/permission are local test mocks; no real live run.
        result = self.good_contract_result()
        result["evidence_scope"] = "LIVE_JWT_POSTGREST_W1_RAW_HTTP"
        result["wrapper_sha256"] = common.sha(runner.WRAPPER)
        directory = (self.root / "finalizer-only-unit").resolve()
        directory.mkdir()
        raw = directory / "result.json"
        common.write_new(raw, result)
        common.write_new(directory / "started.json", {"run_id": self.m["run_id"]})
        common.write_new(directory / "launcher-status.json", {"run_id": self.m["run_id"], "child_exit": 0})
        pre = self.put("unit-pre.json", meta_fixture("pre", common.stamp(result["started_at"]) - timedelta(seconds=20)))
        common.write_new(directory / "claim.json", {"run_id": self.m["run_id"], "wrapper_sha256": common.sha(runner.WRAPPER), "scope_sha256": protocol.SCOPE_SHA, "preflight_sha256": common.sha(pre)})
        now = common.stamp(result["finished_at"]) + timedelta(seconds=10)
        post = self.put("unit-post.json", meta_fixture("post", now))
        original = common.sha(raw)
        wrapper = {"live_permitted": True, "auth_start_approved": True}
        with patch.object(runner, "validate_package", return_value=(self.m, wrapper)), patch.object(runner, "run_directory", return_value=directory), patch.object(common, "utcnow", return_value=now):
            finalized = runner.finalize(raw, pre, post, directory / "finalized.json", runner.WRAPPER)
            self.assertEqual(finalized["status"], "PASS_W1_RAW_HTTP_18_CASES")
            self.assertEqual(common.sha(raw), original)
            with self.assertRaises(FileExistsError):
                runner.finalize(raw, pre, post, directory / "finalized.json", runner.WRAPPER)
            earlier = meta_fixture("post", common.stamp(result["started_at"]))
            post.write_text(json.dumps(earlier))
            with self.assertRaises(protocol.Stop):
                runner.finalize(raw, pre, post, directory / "finalized.json", runner.WRAPPER)

    def test_claim_exclusive_and_kept(self):
        p = self.put("wrapper.json", {"synthetic": True})
        pre = self.put("claim-pre.json", meta_fixture("pre"))
        runner._claim(self.root / "claim", p, pre)
        sha = common.sha(self.root / "claim/claim.json")
        with self.assertRaises(FileExistsError):
            runner._claim(self.root / "claim", p, pre)
        self.assertEqual(common.sha(self.root / "claim/claim.json"), sha)

    def test_mocked_launcher_secrets_only_in_scrubbed_child_env_no_relaunch(self):
        w = {"live_permitted": True, "auth_start_approved": True}
        args = SimpleNamespace(run_id=self.m["run_id"], m2_idle=True,
            preflight=self.put("pre.json", meta_fixture("pre")), wrapper=runner.WRAPPER)
        directory = self.root / "mock-run"
        child = SimpleNamespace(pid=23456, wait=lambda **_: 0)
        with patch.object(os, "environ", {**os.environ, "NOURA_PROGRESS_R0_LIVE": "approved", "SUPABASE_SERVICE_ROLE_KEY": "private-admin", "HTTPS_PROXY": "private-proxy"}), \
             patch.object(runner, "run_directory", return_value=directory), patch.object(runner, "bootstrap"), \
             patch.object(runner, "validate_package", return_value=(self.m, w)), patch.object(runner.sys.stdin, "isatty", return_value=True), \
             patch.object(runner.getpass, "getpass", side_effect=["sb_publishable_synthetic", "a@example.invalid", "private-A", "b@example.invalid", "private-B"]), \
             patch.object(runner.subprocess, "Popen", return_value=child) as launch, patch("sys.stdout", new=io.StringIO()):
            self.assertEqual(runner.live(args, self.m, w), 0)
            call = launch.call_args
            self.assertNotIn("private-A", str(call.args))
            self.assertEqual(call.kwargs["env"]["NOURA_W1_A_PASSWORD"], "private-A")
            self.assertNotIn("NOURA_PROGRESS_R0_LIVE", call.kwargs["env"])
            self.assertNotIn("SUPABASE_SERVICE_ROLE_KEY", call.kwargs["env"])
            self.assertNotIn("HTTPS_PROXY", call.kwargs["env"])
            self.assertEqual(call.kwargs["stdout"], runner.subprocess.DEVNULL)
            with patch.object(runner.getpass, "getpass") as prompt, self.assertRaises(protocol.Stop):
                runner.live(args, self.m, w)
            prompt.assert_not_called()
        for p in directory.glob("*.json"):
            self.assertNotIn("private-A", p.read_text())

    def test_bootstrap_no_credentials_no_optins_requires_success_marker(self):
        with patch.object(runner.subprocess, "run", return_value=SimpleNamespace(returncode=0, stdout=b"W1_PACKAGE_OFFLINE_CHECK_PASS\n")) as run:
            runner.bootstrap(runner.WRAPPER)
            self.assertFalse(any(k.startswith("NOURA_") for k in run.call_args.kwargs["env"]))
        with patch.object(runner.subprocess, "run", return_value=SimpleNamespace(returncode=1, stdout=b"private-error")), self.assertRaises(protocol.Stop):
            runner.bootstrap(runner.WRAPPER)

    def test_git_check_forwards_empty_config_environment_values_on_Windows(self):
        env = {**os.environ, "GIT_CONFIG_COUNT": "1", "GIT_CONFIG_KEY_0": "core.hooksPath", "GIT_CONFIG_VALUE_0": "",
               "NOURA_W1_A_PASSWORD": "private-input", "SUPABASE_SERVICE_ROLE_KEY": "private-admin", "HTTPS_PROXY": "private-proxy"}
        with patch.object(os, "environ", env), patch.object(runner.subprocess, "check_output", side_effect=[self.m["git"]["branch"], self.m["git"]["head"], ""]) as call:
            runner.validate_package()
            self.assertEqual(call.call_args.kwargs["env"]["GIT_CONFIG_VALUE_0"], "")
            self.assertNotIn("NOURA_W1_A_PASSWORD", call.call_args.kwargs["env"])
            self.assertNotIn("SUPABASE_SERVICE_ROLE_KEY", call.call_args.kwargs["env"])
            self.assertNotIn("HTTPS_PROXY", call.call_args.kwargs["env"])

    def test_unknown_arguments_are_redacted(self):
        output = io.StringIO()
        with patch("sys.stderr", output), self.assertRaises(SystemExit):
            runner.main(["--password", "private-accidental-input"])
        self.assertNotIn("private-accidental-input", output.getvalue())

    def test_stale_preflight_and_bootstrap_failure_precede_credentials_claim(self):
        w = {"live_permitted": True, "auth_start_approved": True}
        stale = meta_fixture("pre", common.utcnow() - timedelta(minutes=6))
        args = SimpleNamespace(run_id=self.m["run_id"], m2_idle=True,
                               preflight=self.put("stale.json", stale), wrapper=runner.WRAPPER)
        with patch.object(runner.sys.stdin, "isatty", return_value=True), patch.object(runner.getpass, "getpass") as prompt, self.assertRaises(protocol.Stop):
            runner.live(args, self.m, w)
        prompt.assert_not_called()
        args.preflight = self.put("fresh.json", meta_fixture("pre"))
        with patch.object(runner.sys.stdin, "isatty", return_value=True), patch.object(runner, "run_directory", return_value=self.root / "not-claimed"), \
             patch.object(runner, "bootstrap", side_effect=protocol.Stop(protocol.Reason.GUARD)), patch.object(runner.getpass, "getpass") as prompt, self.assertRaises(protocol.Stop):
            runner.live(args, self.m, w)
        prompt.assert_not_called()
        self.assertFalse((self.root / "not-claimed").exists())

    def test_child_existing_started_marker_blocks_auth_even_without_result(self):
        directory = self.root / "child"
        directory.mkdir()
        pre = self.put("child-pre.json", meta_fixture("pre"))
        runner._claim(directory, runner.WRAPPER, pre)
        common.write_new(directory / "started.json", {"run_id": self.m["run_id"]})
        env = {**os.environ, "NOURA_PROGRESS_W1_LIVE": "approved", "NOURA_W1_RUN_ID": self.m["run_id"],
               "NOURA_W1_M2_IDLE": "confirmed", "NOURA_W1_WRAPPER": str(runner.WRAPPER), "NOURA_W1_PREFLIGHT": str(pre)}
        with patch.object(os, "environ", env), patch.object(runner, "run_directory", return_value=directory), \
             patch.object(protocol.Engine, "_live") as engine, self.assertRaises(FileExistsError):
            runner.child(SimpleNamespace(wrapper=runner.WRAPPER), self.m, {"live_permitted": True, "auth_start_approved": True})
        engine.assert_not_called()

    def test_interrupt_terminates_only_spawned_pid_or_group(self):
        from unittest.mock import Mock
        child = SimpleNamespace(pid=23456, wait=Mock(return_value=0))
        with patch.object(runner.subprocess, "run") as kill, patch.object(runner.os, "killpg", create=True) as killpg:
            runner._kill_spawned(child)
            if os.name == "nt":
                self.assertEqual(kill.call_args.args[0], ["taskkill", "/PID", "23456", "/T", "/F"])
            else:
                self.assertEqual(killpg.call_args.args[0][0], 23456)

    def test_live_factory_rechecks_freshness_after_package_before_client(self):
        directory = (self.root / "stale-factory").resolve()
        pre = self.put("stale-factory-pre.json", meta_fixture("pre", common.utcnow() - timedelta(minutes=6)))
        runner._claim(directory, runner.WRAPPER, pre)
        common.write_new(directory / "started.json", {"run_id": self.m["run_id"], "pid": os.getpid()})
        env = {**os.environ, "NOURA_W1_PREFLIGHT": str(pre)}
        with patch.object(os, "environ", env), patch.object(runner, "validate_package", return_value=(self.m, {"live_permitted": True, "auth_start_approved": True})), \
             patch.object(runner, "run_directory", return_value=directory), patch.object(protocol, "HttpTransport") as transport, self.assertRaises(protocol.Stop):
            protocol.Engine._live(directory, "sb_publishable_synthetic", runner.WRAPPER)
        transport.assert_not_called()

    def test_preflight_fingerprint_changed_after_claim_blocks_child(self):
        directory = (self.root / "changed-preflight").resolve()
        pre = self.put("changed-pre.json", meta_fixture("pre"))
        runner._claim(directory, runner.WRAPPER, pre)
        pre.write_text(pre.read_text() + "\n")
        env = {**os.environ, "NOURA_PROGRESS_W1_LIVE": "approved", "NOURA_W1_RUN_ID": self.m["run_id"],
               "NOURA_W1_M2_IDLE": "confirmed", "NOURA_W1_WRAPPER": str(runner.WRAPPER), "NOURA_W1_PREFLIGHT": str(pre)}
        with patch.object(os, "environ", env), patch.object(runner, "run_directory", return_value=directory), \
             patch.object(protocol.Engine, "_live") as engine, self.assertRaises(protocol.Stop):
            runner.child(SimpleNamespace(wrapper=runner.WRAPPER), self.m, {"live_permitted": True, "auth_start_approved": True})
        engine.assert_not_called()
        self.assertFalse((directory / "started.json").exists())


if __name__ == "__main__":
    unittest.main()
