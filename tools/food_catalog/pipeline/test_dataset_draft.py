"""TEST ONLY fixtures; no nutritional content acceptance is implied."""

import copy
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
import zipfile

from dataset_draft import Token, baseline_diff, digest, load, read_archives, run, screen


def fixture():
    record = load('{"fdcId":1,"dataType":"Foundation","foodClass":"FinalFood",'
                  '"description":"TEST ONLY raw boneless food","foodNutrients":['
                  '{"id":11,"nutrient":{"id":1003,"unitName":"g"},"amount":1.20},'
                  '{"id":12,"nutrient":{"id":1004,"unitName":"g"},"amount":2.30},'
                  '{"id":13,"nutrient":{"id":1005,"unitName":"g"},"amount":0.000},'
                  '{"id":14,"nutrient":{"id":1008,"unitName":"kcal"},"amount":25.0}]}')
    item = {"id": "TEST_ONLY", "fdc_id": "1", "description": record["description"],
            "identity": "exact", "preparation": "exact", "edible_material": "exact",
            "required_preparation": {"state": "raw"}, "required_material_terms": ["boneless"],
            "basis": "per_100g", "collision_audit": "full_catalog_clear",
            "license": {"decision": "public_domain_approved", "reviewer_role": "TEST ONLY",
                        "reviewed_at": "2026-10-29T00:00:00Z"},
            "attribution": "TEST ONLY", "evidence_path": "TEST ONLY"}
    item["retrieved_on"] = "2026-10-29"
    pin = {"filename": "TEST_ONLY.zip", "root": "FoundationFoods", "data_type": "Foundation"}
    return item, (pin, {"1": (0, record)}), record


class DraftTest(unittest.TestCase):
    def test_mapping_tokens_and_published_zero(self):
        item, archive, _ = fixture()
        result = screen(item, archive)
        self.assertEqual("A", result["fit"])
        self.assertEqual("1.20", result["values"]["protein"])
        self.assertEqual("0.000", result["values"]["carbohydrate"])
        self.assertIn("nutrient.published_zero_cause_unknown:1005", result["warnings"])
        self.assertFalse(result["selectable"])

    def test_missing_is_never_zero(self):
        item, archive, record = fixture()
        del record["foodNutrients"][2]["amount"]
        result = screen(item, archive)
        self.assertEqual("C", result["fit"])
        self.assertNotIn("carbohydrate", result["values"])

    def test_string_amount_is_not_a_numeric_lexeme(self):
        item, archive, record = fixture()
        record["foodNutrients"][0]["amount"] = "1.20"
        self.assertEqual("C", screen(item, archive)["fit"])

    def test_assumed_zero(self):
        item, archive, record = fixture()
        record["foodNutrients"][2]["foodNutrientDerivation"] = {"code": "Z"}
        self.assertIn("nutrient.assumed_zero:1005", screen(item, archive)["warnings"])

    def test_units_are_not_converted_implicitly(self):
        item, archive, record = fixture()
        record["foodNutrients"][0]["nutrient"]["unitName"] = "mg"
        self.assertEqual("C", screen(item, archive)["fit"])

    def test_raw_cooked_and_edible_material(self):
        item, archive, _ = fixture()
        item["required_preparation"]["state"] = "cooked"
        self.assertIn("preparation.raw_cooked_conflict", screen(item, archive)["reasons"])
        item["required_material_terms"] = ["skinless"]
        self.assertIn("edible_material.required_term_missing:skinless", screen(item, archive)["reasons"])

    def test_wrong_basis_identity_product_and_license(self):
        for field, bad in [("basis", "per_serving"), ("identity", "conflicting"),
                           ("license", {}), ("description", "different product"),
                           ("evidence_path", None), ("preparation", "conflicting")]:
            with self.subTest(field=field):
                item, archive, _ = fixture()
                item[field] = bad
                self.assertEqual("C", screen(item, archive)["fit"])

    def test_duplicate_rows_and_catalog_records(self):
        item, archive, record = fixture()
        record["foodNutrients"].append(copy.deepcopy(record["foodNutrients"][0]))
        self.assertEqual("C", screen(item, archive)["fit"])
        item["archive"] = "TEST_ONLY.zip"
        plan = {"format": "noura.food_dataset_draft_plan.v2", "status": "draft_only", "entries": [item, item]}
        self.assertTrue(all(d["fit"] == "C" for d in run(plan, {"TEST_ONLY.zip": archive})["drafts"]))

    def test_outliers_quarantine_but_macro_check_never_repairs(self):
        item, archive, record = fixture()
        record["foodNutrients"][0]["amount"] = Token("101")
        self.assertEqual("C", screen(item, archive)["fit"])
        record["foodNutrients"][0]["amount"] = Token("90")
        result = screen(item, archive)
        self.assertIn("outlier.macro_energy_diagnostic_only", result["warnings"])
        self.assertEqual("25.0", result["values"]["energy"])

    def test_representative_usda_is_B_and_never_auto_selectable(self):
        item, archive, _ = fixture()
        item["identity"] = "bounded_representative"
        item["limits"] = ["TEST ONLY representative limitation"]
        item["owner_approved"] = True  # Even caller assertions cannot approve here.
        result = screen(item, archive)
        self.assertEqual("B", result["fit"])
        self.assertFalse(result["selectable"])
        self.assertEqual("pending_human_review", result["review_state"])

    def test_unknown_source_type_is_quarantined(self):
        for kind in ["Branded", "Survey (FNDDS)", "unknown"]:
            item, archive, record = fixture()
            record["dataType"] = kind
            self.assertEqual("C", screen(item, archive)["fit"])

    def test_sr_and_dual_foundation_mapping(self):
        item, archive, record = fixture()
        record["dataType"] = archive[0]["data_type"] = "SR Legacy"
        self.assertEqual("A", screen(item, archive)["fit"])
        record["dataType"] = archive[0]["data_type"] = "Foundation"
        energy = record["foodNutrients"][-1]
        energy["nutrient"]["id"] = Token("2047")
        specific = copy.deepcopy(energy)
        specific["id"] = Token("15")
        specific["nutrient"]["id"] = Token("2048")
        specific["amount"] = Token("26.00")
        record["foodNutrients"].append(specific)
        self.assertEqual("26.00", screen(item, archive)["values"]["energy"])

    def test_sr_never_silently_ignores_newer_energy_id(self):
        item, archive, record = fixture()
        record["dataType"] = archive[0]["data_type"] = "SR Legacy"
        extra = copy.deepcopy(record["foodNutrients"][-1])
        extra["nutrient"]["id"] = Token("2048")
        record["foodNutrients"].append(extra)
        self.assertIn("mapping.unsupported_nutrient_for_type:2048", screen(item, archive)["reasons"])

    def test_diff_checks_tokens_even_equal_values_and_provenance(self):
        item, archive, _ = fixture()
        item["expected_rows"] = [{"nutrient_id": r["nutrient_id"], "row_id": r["row_id"],
                                  "unit": r["unit"], "amount_lexeme": r["amount_lexeme"]}
                                 for r in screen(item, archive)["nutrients"]]
        self.assertEqual("equal", screen(item, archive)["comparison"])
        item["expected_rows"][0]["amount_lexeme"] = "1.2"
        self.assertEqual("different", screen(item, archive)["comparison"])
        item["expected_record_pointer"] = "/FoundationFoods/1"
        self.assertIn("diff.provenance_record_pointer", screen(item, archive)["reasons"])

    def test_duplicate_json_keys_rejected(self):
        with self.assertRaises(ValueError):
            load('{"amount":0,"amount":1}')

    def test_hash_size_and_read_only_cli(self):
        with tempfile.TemporaryDirectory(prefix="noura-TEST-ONLY-") as directory:
            root = Path(directory)
            name = "FoodData_Central_foundation_food_json_TEST_ONLY.zip"
            archive = root / name
            with zipfile.ZipFile(archive, "w") as z:
                z.writestr(name.replace(".zip", ".json"), '{"FoundationFoods":[]}')
            pin = {"filename": name, "bytes": archive.stat().st_size,
                   "sha256": digest(archive.read_bytes()), "url": "https://fdc.nal.usda.gov/fdc-datasets/" + name,
                   "root": "FoundationFoods", "data_type": "Foundation", "release": "TEST ONLY"}
            read_archives([pin], {name: archive})
            wrong = {**pin, "sha256": "0" * 64}
            with self.assertRaisesRegex(ValueError, "archive.hash"):
                read_archives([wrong], {name: archive})
            with self.assertRaisesRegex(ValueError, "archive.size"):
                read_archives([{**pin, "bytes": 1}], {name: archive})
            protected = root / "accepted.json"
            protected.write_text('{"TEST ONLY":"accepted"}', encoding="utf-8")
            baseline = {"files": [{"path": protected.name, "bytes": protected.stat().st_size,
                                   "sha256": digest(protected.read_bytes())}]}
            (root / "baseline.json").write_text(json.dumps(baseline), encoding="utf-8")
            (root / "plan.json").write_text(json.dumps({"format": "noura.food_dataset_draft_plan.v2",
                                                       "status": "draft_only", "entries": [], "archives": [pin]}), encoding="utf-8")
            before = {p.name: p.read_bytes() for p in root.iterdir()}
            result = subprocess.run([sys.executable, str(Path(__file__).with_name("dataset_draft.py")),
                                     "--plan", str(root / "plan.json"), "--baseline", str(root / "baseline.json"),
                                     "--root", str(root), "--archive", str(archive)], capture_output=True, text=True)
            self.assertEqual(0, result.returncode, result.stderr)
            self.assertEqual(before, {p.name: p.read_bytes() for p in root.iterdir()})
            protected.write_text("changed", encoding="utf-8")
            self.assertEqual([protected.name], baseline_diff(baseline, root))
            escape = {"files": [{"path": "../outside"}]}
            with self.assertRaisesRegex(ValueError, "baseline.path_escape"):
                baseline_diff(escape, root)


if __name__ == "__main__":
    unittest.main()
