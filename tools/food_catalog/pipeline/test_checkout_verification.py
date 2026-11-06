"""TEST ONLY: actual production CLI, frozen pins and disposable checkout copies."""

import copy
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
import zipfile


PIPELINE = Path(__file__).with_name("dataset_draft.py")
RESEARCH = Path(__file__).resolve().parents[1] / "research" / "strategy_v2"
REPO = Path(__file__).resolve().parents[3]
CANDIDATE = "data/food_catalog/research/expansion_v1/candidate_spec.batch_02.json"


def sha(data):
    return hashlib.sha256(data).hexdigest()


def encode(value):
    return (json.dumps(value, indent=2) + "\n").encode()


class CheckoutCliTest(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory(prefix="noura-TEST-ONLY-checkout-")
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name)
        self.pipeline = PIPELINE
        self.baseline = (RESEARCH / "baseline.json").read_bytes().replace(b"\r\n", b"\n")
        self.contract = json.loads((RESEARCH / "checkout_contract.v2.1.json").read_bytes())
        self.files = json.loads(self.baseline)["files"]
        for item in self.files:
            data = (REPO / item["path"]).read_bytes().replace(b"\r\n", b"\n")
            self.assertEqual(item["git_blob_sha256"], sha(data))
            path = self.root / item["path"]
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)
        self.archive = self.root / "FoodData_Central_foundation_food_json_TEST_ONLY.zip"
        with zipfile.ZipFile(self.archive, "w") as archive:
            archive.writestr(self.archive.name.replace(".zip", ".json"), '{"FoundationFoods":[]}')
        pin = {"filename": self.archive.name, "bytes": self.archive.stat().st_size,
               "sha256": sha(self.archive.read_bytes()), "release": "TEST ONLY",
               "data_type": "Foundation", "root": "FoundationFoods",
               "url": "https://fdc.nal.usda.gov/fdc-datasets/" + self.archive.name}
        (self.root / "plan.json").write_bytes(encode({"format": "noura.food_dataset_draft_plan.v2",
                                                    "status": "draft_only", "entries": [], "archives": [pin]}))

    def cli(self, expected=0, contract=True, contract_bytes=None):
        (self.root / "baseline.json").write_bytes(self.baseline)
        (self.root / "contract.json").write_bytes(
            encode(self.contract) if contract_bytes is None else contract_bytes)
        def snapshot():
            return {str(p.relative_to(self.root)): (p.read_bytes(), p.stat().st_mtime_ns)
                    for p in self.root.rglob("*") if p.is_file()}
        before = snapshot()
        args = [sys.executable, "-B", str(self.pipeline), "--plan", str(self.root / "plan.json"),
                "--baseline", str(self.root / "baseline.json"), "--root", str(self.root),
                "--archive", str(self.archive)]
        if contract:
            args += ["--checkout-contract", str(self.root / "contract.json")]
        # Execute outside the repository: no Git checkout is part of trust.
        result = subprocess.run(args, capture_output=True, text=True, encoding="utf-8",
                                cwd=self.root)
        self.assertEqual(before, snapshot(), "CLI changed inputs/file set/timestamps")
        self.assertEqual(expected, result.returncode, result.stderr)
        if expected:
            self.assertEqual("", result.stdout)
            return json.loads(result.stderr)
        report = json.loads(result.stdout)
        self.assertEqual([], report["baseline_diff"])
        return report

    def assert_observations(self, report):
        checks = report["checkout_verification"]
        self.assertEqual(checks["before"], checks["after"])
        self.assertEqual(23, len(checks["before"]))
        for observation in checks["before"]:
            data = (self.root / observation["path"]).read_bytes()
            self.assertTrue(observation["accepted"])
            self.assertEqual(len(data), observation["raw_bytes"])
            self.assertEqual(sha(data), observation["raw_sha256"])
            self.assertEqual("CRLF" if b"\r\n" in data else "LF", observation["representation"])

    def test_all_23_lf_checkout_including_real_candidate(self):
        self.assert_observations(self.cli())

    def test_all_23_crlf_checkout_including_real_candidate(self):
        for item in self.files:
            path = self.root / item["path"]
            path.write_bytes(path.read_bytes().replace(b"\n", b"\r\n"))
        self.assert_observations(self.cli())

    def test_mixed_files_not_mixed_lines_and_crlf_baseline_document(self):
        for item in self.files[::2]:
            path = self.root / item["path"]
            path.write_bytes(path.read_bytes().replace(b"\n", b"\r\n"))
        self.baseline = self.baseline.replace(b"\n", b"\r\n")
        self.assert_observations(self.cli())

    def test_real_candidate_invalid_bytes_never_become_semantic_equality(self):
        path = self.root / CANDIDATE
        original = path.read_bytes()
        variants = {
            "utf8_bom": b"\xef\xbb\xbf" + original,
            "utf16_bom": b"\xff\xfe" + original,
            "bare_cr": original.replace(b"\n", b"\r"),
            "mixed": original.replace(b"\n", b"\r\n", 1),
            "extra_newline": original + b"\n",
            "removed_newline": original[:-1],
            "crlf_removed_newline": original[:-1].replace(b"\n", b"\r\n"),
            "reformat": json.dumps(json.loads(original), separators=(",", ":")).encode() + b"\n",
            "one_byte": original.replace(b"c51", b"c61", 1),
            "replacement": b"{}\n",
            "nul": original + b"\0",
            "invalid_utf8": b"\xff" + original,
        }
        for name, data in variants.items():
            with self.subTest(name=name):
                path.write_bytes(data)
                failure = self.cli(1)
                observation = next(x for x in failure["baseline_verification"] if x["path"] == CANDIDATE)
                self.assertFalse(observation["accepted"])
                self.assertEqual(len(data), observation["raw_bytes"])
                self.assertEqual(sha(data), observation["raw_sha256"])
        path.write_bytes(original)

    def test_missing_or_renamed_file(self):
        path = self.root / CANDIDATE
        path.rename(path.with_suffix(".renamed"))
        self.assertIn(CANDIDATE, self.cli(1)["error"])

    def test_replacement_directory_or_hardlink_is_rejected(self):
        path = self.root / CANDIDATE
        saved = path.with_suffix(".saved")
        path.rename(saved)
        path.mkdir()
        failure = self.cli(1)
        self.assertIn("not_regular", next(x for x in failure["baseline_verification"]
                                         if x["path"] == CANDIDATE)["error"])
        path.rmdir()
        os.link(saved, path)
        failure = self.cli(1)
        self.assertIn("not_regular", next(x for x in failure["baseline_verification"]
                                         if x["path"] == CANDIDATE)["error"])

    def test_contract_and_path_declarations_fail_closed(self):
        original = copy.deepcopy(self.contract)
        for value in ["binary_exact", "text", None, []]:
            with self.subTest(kind=value):
                self.contract = copy.deepcopy(original)
                self.contract["files"][3]["kind"] = value
                self.assertIn("declaration_invalid", self.cli(1)["error"])
        for path in ["../outside.json", "/absolute.json", "./" + CANDIDATE,
                     CANDIDATE.replace("/", "\\"), CANDIDATE + "/", "C:/outside.json", "other.json"]:
            with self.subTest(path=path):
                self.contract = copy.deepcopy(original)
                self.contract["files"][3]["path"] = path
                self.assertTrue(self.cli(1)["error"].startswith("baseline.path"))
        for mutation in [lambda c: c["files"].pop(),
                         lambda c: c["files"].append(c["files"][0]),
                         lambda c: c.update(format="noura.checkout_verification.v9"),
                         lambda c: c.update(unknown=True),
                         lambda c: c.update(baseline_lf_sha256="0" * 64)]:
            self.contract = copy.deepcopy(original)
            mutation(self.contract)
            self.cli(1)

    def test_reference_document_cannot_be_reformatted_or_pins_changed(self):
        original = self.baseline
        self.baseline = json.dumps(json.loads(original)).encode()
        self.assertIn("reference_mismatch", self.cli(1)["error"])
        self.baseline = original.replace(b'"bytes": 35250', b'"bytes": 35936')
        self.assertIn("reference_mismatch", self.cli(1)["error"])
        self.baseline = b"\xef\xbb\xbf" + original
        self.cli(1)

    def test_audit_rebound_input_baseline_and_sidecar_is_rejected(self):
        # Exact accepted-invalid audit mutation; no production code override.
        path = self.root / CANDIDATE
        changed = path.read_bytes() + b"\n"
        path.write_bytes(changed)
        baseline = json.loads(self.baseline)
        item = next(x for x in baseline["files"] if x["path"] == CANDIDATE)
        item.update(bytes=len(changed), sha256=sha(changed),
                    git_blob_bytes=len(changed), git_blob_sha256=sha(changed))
        self.baseline = encode(baseline)
        self.contract.update(baseline_lf_bytes=len(self.baseline),
                             baseline_lf_sha256=sha(self.baseline))
        self.assertEqual(
            "baseline.trust_anchor_mismatch:original_v2.1_reference_required",
            self.cli(1)["error"])

    def test_malformed_sidecar_and_duplicate_keys_fail_closed(self):
        for data in [b"{", b"[]", b"null", b"{}",
                     b'{"format":"x","format":"y"}', b"\xef\xbb\xbf{}"]:
            with self.subTest(data=data):
                failure = self.cli(1, contract_bytes=data)
                self.assertTrue(failure["error"])

    def test_sidecar_only_cannot_rebind_reference(self):
        self.contract.update(baseline_lf_bytes=1, baseline_lf_sha256="0" * 64)
        self.assertEqual("baseline.reference_mismatch", self.cli(1)["error"])

    def test_swapped_ledgers_are_rejected_with_raw_observations(self):
        paths = [self.root / x["path"] for x in self.files
                 if "starter_v1/source_selection.batch_0" in x["path"]][:2]
        first, second = [p.read_bytes() for p in paths]
        paths[0].write_bytes(second)
        paths[1].write_bytes(first)
        failure = self.cli(1)
        rejected = [x for x in failure["baseline_verification"] if not x["accepted"]]
        self.assertEqual({str(p.relative_to(self.root)).replace("\\", "/") for p in paths},
                         {x["path"] for x in rejected})
        self.assertTrue(all(x["error"] == "baseline.lf_pin_mismatch" for x in rejected))

    def test_v2_original_raw_pins_accept_but_crlf_candidate_rejects(self):
        for item in self.files:
            path = self.root / item["path"]
            lf = path.read_bytes()
            if (len(lf), sha(lf)) != (item["bytes"], item["sha256"]):
                path.write_bytes(lf.replace(b"\n", b"\r\n"))
        self.cli(contract=False)
        path = self.root / CANDIDATE
        path.write_bytes(path.read_bytes().replace(b"\n", b"\r\n"))
        self.assertEqual("baseline.changed:" + CANDIDATE, self.cli(1, contract=False)["error"])

    def test_binary_exact_no_eol_conversion_even_if_bytes_look_like_json(self):
        data = b'{"TEST ONLY": "binary"}\n\x00\xff'
        item = {"path": "TEST_ONLY.bin", "bytes": len(data), "sha256": sha(data),
                "git_blob_bytes": len(data), "git_blob_sha256": sha(data)}
        self.baseline = encode({"format": "noura.food_dataset_baseline.v2", "files": [item]})
        self.contract = {"format": "noura.checkout_verification.v2.1",
                         "baseline_lf_bytes": len(self.baseline), "baseline_lf_sha256": sha(self.baseline),
                         "files": [{"path": item["path"], "kind": "binary_exact"}]}
        path = self.root / item["path"]
        path.write_bytes(data)
        # Production must reject this caller-invented one-file baseline.
        self.assertIn("trust_anchor_mismatch", self.cli(1)["error"])
        # TEST ONLY versioned verifier fixture: edit code authority in a disposable
        # copy to exercise binary logic; the actual production anchor stays fixed.
        self.pipeline = self.root / "dataset_draft.py"
        self.pipeline.write_bytes(PIPELINE.read_bytes())
        verifier = PIPELINE.with_name("checkout_verification.py").read_text()
        verifier = verifier.replace("TRUSTED_BASELINE_LF_BYTES = 38987",
                                    f"TRUSTED_BASELINE_LF_BYTES = {len(self.baseline)}")
        verifier = verifier.replace(
            'TRUSTED_BASELINE_LF_SHA256 = "380d08283ff78180477c2b2d98eba3d616a40dcca2d35422830f0e1e891ed1cd"',
            f'TRUSTED_BASELINE_LF_SHA256 = "{sha(self.baseline)}"')
        (self.root / "checkout_verification.py").write_text(verifier)
        self.assertEqual("binary", self.cli()["checkout_verification"]["before"][0]["representation"])
        path.write_bytes(data.replace(b"\n", b"\r\n"))
        self.assertIn("binary_changed", self.cli(1)["baseline_verification"][0]["error"])
        self.contract["files"][0]["kind"] = "utf8_json_lf_or_crlf"
        self.assertIn("declaration_invalid", self.cli(1)["error"])

    def test_v2_without_sidecar_retains_raw_only_behavior(self):
        # All LF differs from the historical CRLF raw pins: no implicit upgrade.
        self.assertIn("baseline.changed", self.cli(1, contract=False)["error"])

    def test_invalid_reference_pins_cannot_authorize_text(self):
        original = json.loads(self.baseline)
        for field, value in [("bytes", True), ("sha256", "bad"),
                             ("bytes", 1), ("git_blob_sha256", "0" * 64)]:
            with self.subTest(field=field, value=value):
                baseline = copy.deepcopy(original)
                baseline["files"][3][field] = value
                # TEST ONLY reviewed sidecar for deliberately malformed pins.
                self.baseline = encode(baseline)
                self.contract["baseline_lf_bytes"] = len(self.baseline)
                self.contract["baseline_lf_sha256"] = sha(self.baseline)
                self.cli(1)

    def test_valid_representation_swap_during_run_is_blocked_by_main(self):
        self.cli()  # Prepare and first verify this disposable all-LF checkout.
        script = f"""
import sys
from pathlib import Path
sys.path.insert(0, {str(PIPELINE.parent)!r})
import dataset_draft as d
original = d.read_archives
def changed(*args):
    result = original(*args)
    path = Path({str(self.root / CANDIDATE)!r})
    path.write_bytes(path.read_bytes().replace(b'\\n', b'\\r\\n'))
    return result
d.read_archives = changed
sys.exit(d.main())
"""
        result = subprocess.run([sys.executable, "-B", "-c", script,
                                 "--plan", str(self.root / "plan.json"),
                                 "--baseline", str(self.root / "baseline.json"),
                                 "--checkout-contract", str(self.root / "contract.json"),
                                 "--root", str(self.root), "--archive", str(self.archive)],
                                capture_output=True, text=True)
        self.assertEqual(1, result.returncode, result.stderr)
        self.assertEqual("baseline.changed_during_run", json.loads(result.stderr)["error"])
        failure = json.loads(result.stderr)
        self.assertEqual("LF", next(x for x in failure["baseline_verification"] if x["path"] == CANDIDATE)["representation"])
        self.assertEqual("CRLF", next(x for x in failure["baseline_verification_after"] if x["path"] == CANDIDATE)["representation"])
        self.assertEqual("", result.stdout)

    def test_cli_without_python_bytecode_flags_creates_no_cache(self):
        self.cli()
        for name in ["dataset_draft.py", "checkout_verification.py"]:
            (self.root / name).write_bytes((PIPELINE.parent / name).read_bytes())
        before = {str(p.relative_to(self.root)): p.read_bytes()
                  for p in self.root.rglob("*") if p.is_file()}
        environment = dict(os.environ)
        environment.pop("PYTHONDONTWRITEBYTECODE", None)
        result = subprocess.run([sys.executable, str(self.root / "dataset_draft.py"),
                                 "--plan", str(self.root / "plan.json"),
                                 "--baseline", str(self.root / "baseline.json"),
                                 "--checkout-contract", str(self.root / "contract.json"),
                                 "--root", str(self.root), "--archive", str(self.archive)],
                                capture_output=True, text=True, env=environment)
        self.assertEqual(0, result.returncode, result.stderr)
        self.assertEqual(before, {str(p.relative_to(self.root)): p.read_bytes()
                                  for p in self.root.rglob("*") if p.is_file()})


if __name__ == "__main__":
    unittest.main()
