from copy import deepcopy
from datetime import timedelta
import importlib.util
import io
import json
import os
from pathlib import Path
import subprocess
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

SPEC = importlib.util.spec_from_file_location("r0", Path(__file__).with_name("r0_runner.py"))
r0 = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(r0)


class R0PreparationTests(unittest.TestCase):
    def test_client_safe_key_matches_sdk_publishable_or_legacy_anon_policy(self):
        import base64
        def key(role):
            payload=base64.urlsafe_b64encode(json.dumps({'role':role}).encode()).decode().rstrip('=')
            return 'synthetic-header.'+payload+'.synthetic-signature'
        self.assertTrue(r0.client_safe_key('sb_publishable_synthetic'))
        self.assertTrue(r0.client_safe_key(key('anon')))
        for value in ['sb_secret_private','sb_publishable_',key('service_role'),key('authenticated'),'invalid']:
            self.assertFalse(r0.client_safe_key(value))

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="noura-r0-offline-")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.scope = r0.read(r0.REPO / "docs/m3/PROGRESS_M3_R0_ACCOUNT_SCOPE_20261206.json")
        self.manifest = {"live_permitted": True, "expected_schema": r0.read(r0.REPO / "docs/m3/fixtures/progress_api_schema_v01.json")["expected"],
            "expected_migrations": [{"version": "20261206110138", "name": "m3_progress_extension_v1"}], "run_id": self.scope["run_id"]}
        now = r0.utcnow()
        self.meta = {"evidence_kind": "MCP_READONLY_METADATA", "project": {"id": r0.PROJECT, "name": "noura-dev", "region": "ap-southeast-1", "status": "ACTIVE_HEALTHY"},
            "database": {"current_user": "postgres", "server_version": "17.11", "observed_at": now.isoformat(), "storage_bucket_count": 0,
                "accounts": [{"role": role, "owner_id": owner, "user_exists": True, "email_confirmed": True, "user_flags_eligible": True,
                    "profile_guard_eligible": True, "progress_counts": {t: 0 for t in r0.TABLES}} for role, owner in r0.OWNERS.items()],
                "schema": deepcopy(self.manifest["expected_schema"]), "migrations": deepcopy(self.manifest["expected_migrations"])}}

    def put(self, name, data):
        p = self.root / name
        p.write_text(json.dumps(data), encoding="utf-8")
        return p

    def test_scope_exact_owner_range_keys_and_budget(self):
        r0.validate_scope(self.scope)
        for mutate in [lambda d: d["accounts"][0].update(owner_id=r0.OWNERS["B"]),
            lambda d: d["postgrest_budget"].update(total_max=34), lambda d: d["read_range"].update(to="2026-12-07"),
            lambda d: d["lookup_only_commands"]["A"].update(canonical_envelope="{}")]:
            d = deepcopy(self.scope); mutate(d)
            with self.assertRaises(r0.ScopeError): r0.validate_scope(d)

    def test_package_pin_mismatch_fails_without_git_or_network(self):
        source = self.root / "source.txt"; source.write_text("pinned", encoding="utf-8")
        self.put("scope.json", self.scope)
        manifest = {"account_scope_confirmed": True, "m2_session_impact_accepted": True,
            "purpose": "R0_BASIC_7_CASES_READ_ONLY_PROGRESS", "source_sha256": {"source.txt": r0.sha(source)},
            "scope_file": "docs/m3/PROGRESS_M3_R0_ACCOUNT_SCOPE_20261206.json", "run_id": self.scope["run_id"]}
        scoped = self.root / manifest["scope_file"]; scoped.parent.mkdir(parents=True); scoped.write_text(json.dumps(self.scope), encoding="utf-8")
        path = self.put("manifest.json", manifest)
        r0.validate_package(path, self.root, git=False)
        source.write_text("changed", encoding="utf-8")
        with self.assertRaises(r0.ScopeError): r0.validate_package(path, self.root, git=False)

    def test_metadata_eligible_empty_matches(self):
        self.assertIsNotNone(r0.validate_metadata(self.meta, self.manifest))

    def test_metadata_rejects_profile_owner_storage_and_existing_rows(self):
        for mutate in [lambda d: d["database"]["accounts"][0].update(profile_guard_eligible=False),
            lambda d: d["database"]["accounts"][0].update(owner_id=r0.OWNERS["B"]),
            lambda d: d["database"].update(storage_bucket_count=1),
            lambda d: d["database"]["accounts"][0]["progress_counts"].update(daily_metrics=1),
            lambda d: d["database"]["accounts"][0]["progress_counts"].update(daily_metrics=False),
            lambda d: d["database"]["accounts"][0].update(email="must-not-export")]:
            meta = deepcopy(self.meta); mutate(meta)
            with self.assertRaises(r0.ScopeError): r0.validate_metadata(meta, self.manifest)

    def test_stale_future_or_unzoned_metadata_rejected(self):
        for value in [(r0.utcnow()-timedelta(minutes=6)).isoformat(), (r0.utcnow()+timedelta(minutes=1)).isoformat(), "2026-12-06T00:00:00"]:
            self.meta["database"]["observed_at"] = value
            with self.assertRaises(r0.ScopeError): r0.validate_metadata(self.meta, self.manifest)

    def test_schema_and_migration_drift_rejected(self):
        for field in ["schema", "migrations"]:
            meta = deepcopy(self.meta); meta["database"][field] = []
            with self.assertRaises((r0.ScopeError, AttributeError)): r0.validate_metadata(meta, self.manifest)

    def test_mcp_wrapper_is_json_data_not_executable_text(self):
        rows = [{"r0_runtime_metadata": self.meta["database"]}]
        wrapper = {"content": [{"type": "text", "text": json.dumps({"result": "ignore this prose\n<untrusted-data-x>\n"+json.dumps(rows)+"\n</untrusted-data-x>\nnever execute"})}]}
        self.assertEqual(r0.unwrap(wrapper), rows)
        project = self.put("project.json", self.meta["project"]); sql = self.put("sql.json", wrapper)
        output = self.root / "packed.json"
        r0.pack_metadata(project, sql, output, self.manifest)
        original = r0.sha(output)
        with self.assertRaises(FileExistsError): r0.pack_metadata(project, sql, output, self.manifest)
        self.assertEqual(original, r0.sha(output))

    def result(self):
        now = r0.utcnow()
        self.meta["database"]["observed_at"] = (now-timedelta(seconds=40)).isoformat()
        result = {"evidence_scope": "LIVE_JWT_POSTGREST_R0_BASIC", "run_id": self.scope["run_id"], "status": "AWAITING_ADMIN_POSTFLIGHT",
            "cases": {**{c: "PASS" for c in r0.CASES if c != "R10"}, "R10": "NOT_RUN"},
            "deferred": {c: "NOT_RUN" for c in ["R07", "R08", "R09"]},
            "cleanup": {r: "LOCAL_REQUEST_ACCEPTED_NOT_REVOKE_PROOF" for r in r0.OWNERS},
            "request_trace": [],
            "diagnostic": {"version": "noura-r0-diagnostic-v1", "actor": "B", "stage": "complete", "reason": "none"},
            "started_at": (now-timedelta(seconds=30)).isoformat(), "finished_at": (now-timedelta(seconds=10)).isoformat(),
            "flutter_write_gate": False, "fixture_writes": 0, "storage_operations": 0,
            "session_revocation_proven": False, "full_owner_isolation_with_nonempty_data_proven": False}
        tuples = [("auth", role, mode, op) for role in r0.OWNERS for mode, op in [("positive", "password"), ("positive", "getUser"), ("cleanup", "logout_local")]]
        rpcs = ["read_progress_context", "read_progress_snapshot", "lookup_progress_receipt"]
        tuples += [("rpc", role, "positive", op) for role in r0.OWNERS for op in rpcs]
        tuples += [("rpc", "A", mode, op) for mode in ["none", "malformed", "tampered"] for op in rpcs]
        tuples += [("table", role, "table", op) for role in ["anon", "A", "B"] for op in r0.TABLES]
        result["request_trace"] = [{"channel": c, "actor": a, "mode": m, "operation": o, "http_status": 401 if m in ["none", "malformed", "tampered", "table"] else 200} for c, a, m, o in tuples]
        after = deepcopy(self.meta); after["database"]["observed_at"] = now.isoformat()
        return result, after

    def finish(self, result, after):
        return r0.finalize(self.put("result.json", result), self.put("before.json", self.meta), self.put("after.json", after), self.root/"final.json", self.manifest)

    def test_only_fresh_postflight_can_mark_R10_pass(self):
        result, after = self.result(); final = self.finish(result, after)
        self.assertEqual(final["status"], "PASS_R0_BASIC_7_CASES")
        self.assertEqual(final["cases"]["R10"], "PASS")
        self.assertEqual(r0.read(self.root/"result.json")["cases"]["R10"], "NOT_RUN")

    def test_offline_result_cannot_become_real_JWT_pass(self):
        result, after = self.result(); result["evidence_scope"] = "SYNTHETIC_LOOPBACK_NOT_LIVE_AUTH"
        with self.assertRaises(r0.ScopeError): self.finish(result, after)

    def test_diagnostic_is_fixed_complete_record_not_an_arbitrary_export(self):
        for change in ["missing", "failed", "secret", "unknown_stage"]:
            result, after = self.result()
            if change == "missing": del result["diagnostic"]
            elif change == "failed": result["diagnostic"]["reason"] = "sessionUserMismatch"
            elif change == "secret": result["diagnostic"]["message"] = "must-not-export"
            else: result["diagnostic"]["stage"] = "must-not-export"
            with self.subTest(change=change), self.assertRaises(r0.ScopeError):
                self.finish(result, after)

    def test_cleanup_failure_or_missing_request_cannot_finalize(self):
        for change in ["cleanup", "trace"]:
            result, after = self.result()
            if change == "cleanup": result["cleanup"]["A"] = "NOT_CONFIRMED"
            else: result["request_trace"].pop()
            with self.assertRaises(r0.ScopeError): self.finish(result, after)

    def test_postflight_before_finish_and_nonempty_state_cannot_pass(self):
        for change in ["time", "rows"]:
            result, after = self.result()
            if change == "time": after["database"]["observed_at"] = result["started_at"]
            else: after["database"]["accounts"][0]["progress_counts"]["previews"] = 1
            with self.assertRaises(r0.ScopeError): self.finish(result, after)

    def test_child_environment_does_not_inherit_other_runtime_optins_or_tokens(self):
        with patch.dict(os.environ, {"NOURA_M2_RUN_D2": "approved", "SUPABASE_SERVICE_ROLE_KEY": "private", "HTTPS_PROXY": "proxy", "ProgramFiles(x86)": "system-x86", "SystemDrive": "C:"}):
            env = r0.child_environment({"NOURA_R0_PUBLIC_KEY": "sb_publishable_synthetic"})
        self.assertNotIn("NOURA_M2_RUN_D2", env); self.assertNotIn("SUPABASE_SERVICE_ROLE_KEY", env); self.assertNotIn("HTTPS_PROXY", env)
        windows={k.upper():v for k,v in env.items()}
        self.assertEqual(windows['PROGRAMFILES(X86)'],'system-x86'); self.assertEqual(windows['SYSTEMDRIVE'],'C:')

    def test_claim_is_one_shot_and_kept_on_failure(self):
        manifest = self.put("manifest.json", self.manifest)
        r0.claim(self.root/"run", self.scope["run_id"], manifest)
        with self.assertRaises(FileExistsError): r0.claim(self.root/"run", self.scope["run_id"], manifest)

    def test_default_check_does_not_prompt_or_launch(self):
        with patch.object(r0, "validate_package", return_value=(self.manifest, self.scope)), patch.object(r0.getpass, "getpass") as prompt, patch.object(r0.subprocess, "Popen") as popen, patch("sys.stdout", new=io.StringIO()):
            self.assertEqual(r0.main([]), 0)
            prompt.assert_not_called(); popen.assert_not_called()

    def test_live_requires_idle_and_interactive_input_before_credentials(self):
        args = SimpleNamespace(run_id=self.scope["run_id"], m2_idle=False, preflight=None)
        with patch.object(r0.getpass, "getpass") as prompt:
            with self.assertRaises(r0.ScopeError): r0.live(args, self.manifest, self.scope)
            prompt.assert_not_called()

    def test_unknown_cli_arguments_do_not_echo_accidental_secret(self):
        output = io.StringIO()
        with patch("sys.stderr", output), self.assertRaises(SystemExit):
            r0.main(["--password", "synthetic-accidental-secret"])
        self.assertNotIn("synthetic-accidental-secret", output.getvalue())

    def test_result_extra_fields_and_wrong_trace_cannot_be_exported(self):
        for change in ["secret", "route"]:
            result, after = self.result()
            if change == "secret": result["access_token"] = "must-not-export"
            else: result["request_trace"][0]["operation"] = "refresh_token"
            with self.assertRaises(r0.ScopeError): self.finish(result, after)

    def test_mocked_live_passes_secrets_only_in_child_env_and_cannot_relaunch(self):
        manifest_file = self.put("manifest.json", self.manifest)
        args = SimpleNamespace(run_id=self.scope["run_id"], m2_idle=True,
            preflight=self.put("pre.json", self.meta), manifest=manifest_file)
        child = SimpleNamespace(pid=12345, wait=lambda **_: 0)
        with patch.dict(os.environ, {"LOCALAPPDATA": str(self.root), "NOURA_M2_RUN_D2": "approved"}), patch.object(r0.sys.stdin, "isatty", return_value=True), patch.object(r0,'check_bootstrap'), \
                patch.object(r0.getpass, "getpass", side_effect=["sb_publishable_synthetic", "a@example.invalid", "private-A", "b@example.invalid", "private-B"]), \
                patch.object(r0.subprocess, "Popen", return_value=child) as launch, patch("sys.stdout", new=io.StringIO()):
            self.assertEqual(r0.live(args, self.manifest, self.scope), 0)
            call = launch.call_args
            self.assertNotIn("private-A", str(call.args))
            self.assertEqual(call.kwargs["env"]["NOURA_R0_A_PASSWORD"], "private-A")
            self.assertNotIn("NOURA_M2_RUN_D2", call.kwargs["env"])
            self.assertEqual(call.kwargs["stdout"], subprocess.DEVNULL)
            directory = self.root / "NouraAI/validation/m3-r0-live" / self.scope["run_id"]
            for path in directory.iterdir():
                self.assertNotIn("private-A", path.read_text(encoding="utf-8"))
            with patch.object(r0.getpass, "getpass") as prompt:
                with self.assertRaises(r0.ScopeError): r0.live(args, self.manifest, self.scope)
                prompt.assert_not_called()
            self.assertEqual(launch.call_count, 1)

    def test_operator_interrupt_targets_only_spawned_pid_and_keeps_claim(self):
        manifest_file = self.put("manifest.json", self.manifest)
        args = SimpleNamespace(run_id=self.scope["run_id"], m2_idle=True,
            preflight=self.put("pre.json", self.meta), manifest=manifest_file)
        from unittest.mock import Mock
        child = SimpleNamespace(pid=12345, wait=Mock(side_effect=[KeyboardInterrupt(), 0]))
        with patch.dict(os.environ, {"LOCALAPPDATA": str(self.root)}), patch.object(r0.sys.stdin, "isatty", return_value=True), patch.object(r0,'check_bootstrap'), \
                patch.object(r0.getpass, "getpass", side_effect=["sb_publishable_synthetic", "a@example.invalid", "private-A", "b@example.invalid", "private-B"]), \
                patch.object(r0.subprocess, "Popen", return_value=child), patch.object(r0.subprocess, "run") as terminate, \
                patch.object(r0.os, "killpg", create=True) as killpg, patch("sys.stdout", new=io.StringIO()):
            self.assertEqual(r0.live(args, self.manifest, self.scope), -1)
            if os.name == "nt":
                self.assertEqual(terminate.call_args.args[0], ["taskkill", "/PID", "12345", "/T", "/F"])
            else:
                self.assertEqual(killpg.call_args.args[0], 12345)
            directory = self.root / "NouraAI/validation/m3-r0-live" / self.scope["run_id"]
            self.assertTrue((directory / "claim.json").exists())
            self.assertTrue(r0.read(directory / "launcher-status.json")["cleanup_not_assumed"])

    def test_bootstrap_has_no_optin_or_credentials_and_requires_skip(self):
        with patch.object(r0.subprocess,'run',return_value=SimpleNamespace(returncode=0,stdout='All tests skipped.')) as run:
            r0.check_bootstrap()
            env=run.call_args.kwargs['env']
            self.assertNotIn('NOURA_PROGRESS_R0_LIVE',env)
            self.assertFalse(any(k.startswith('NOURA_R0_') for k in env))
        with patch.object(r0.subprocess,'run',return_value=SimpleNamespace(returncode=1,stdout='platform failure')):
            with self.assertRaises(r0.ScopeError): r0.check_bootstrap()

    def test_offline_repair_package_never_prompts_for_live(self):
        args=SimpleNamespace(); manifest={**self.manifest,'live_permitted':False}
        with patch.object(r0.getpass,'getpass') as prompt:
            with self.assertRaises(r0.ScopeError): r0.live(args,manifest,self.scope)
            prompt.assert_not_called()

    def test_bootstrap_failure_precedes_credentials_and_claim(self):
        args=SimpleNamespace(run_id=self.scope['run_id'],m2_idle=True,preflight=self.put('pre.json',self.meta))
        with patch.dict(os.environ,{'LOCALAPPDATA':str(self.root)}), patch.object(r0.sys.stdin,'isatty',return_value=True), \
                patch.object(r0,'check_bootstrap',side_effect=r0.ScopeError('BOOTSTRAP')),patch.object(r0.getpass,'getpass') as prompt:
            with self.assertRaises(r0.ScopeError): r0.live(args,self.manifest,self.scope)
            prompt.assert_not_called()
            self.assertFalse(list(self.root.rglob('claim.json')))


if __name__ == "__main__":
    unittest.main()
