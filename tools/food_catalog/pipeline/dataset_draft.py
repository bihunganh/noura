"""Offline food-data-v2 draft screening. All inputs explicit; stdout only.

This is NOT a manifest adapter, review tool, or import generator. A/B/C are
provisional fit classes, never lifecycle review states. Python stdlib only.
"""

import argparse
from collections import Counter
from decimal import Decimal, InvalidOperation
import hashlib
import io
import json
from pathlib import Path
import re
import sys
import zipfile

# CLI must not create an implicit __pycache__ next to its local verifier.
sys.dont_write_bytecode = True
from checkout_verification import document, verify


class Token(str):
    """A JSON numeric source token, distinct from a quoted JSON string."""


def load(text):
    def unique(pairs):
        result = {}
        for key, value in pairs:
            if key in result:
                raise ValueError("json.duplicate_key:" + key)
            result[key] = value
        return result

    return json.loads(
        text,
        parse_int=Token,
        parse_float=Token,
        parse_constant=lambda x: (_ for _ in ()).throw(ValueError(x)),
        object_pairs_hook=unique,
    )


def digest(data):
    return hashlib.sha256(data).hexdigest()


def baseline_diff(baseline, root):
    """Compare explicit relative baseline paths; no normalization of evidence."""
    differences = []
    for item in baseline["files"]:
        path = (root / item["path"]).resolve()
        if not path.is_relative_to(root.resolve()):
            raise ValueError("baseline.path_escape")
        data = path.read_bytes()
        if len(data) != int(item["bytes"]) or digest(data) != item["sha256"]:
            differences.append(item["path"])
    return differences


def read_archives(pins, paths):
    """Hash/size checked BEFORE decompression. Never extracts to disk."""
    if set(paths) != {p["filename"] for p in pins}:
        raise ValueError("archive.path_set")
    result = {}
    for pin in pins:
        if not all(pin.get(k) for k in ("filename", "root", "data_type", "release", "url")) or not re.fullmatch(r"[0-9a-f]{64}", pin.get("sha256", "")):
            raise ValueError("archive.provenance")
        path = paths[pin["filename"]]
        data = path.read_bytes()
        if len(data) != int(pin["bytes"]):
            raise ValueError("archive.size:" + pin["filename"])
        if digest(data) != pin["sha256"]:
            raise ValueError("archive.hash:" + pin["filename"])
        if pin["url"] != "https://fdc.nal.usda.gov/fdc-datasets/" + pin["filename"]:
            raise ValueError("archive.url")
        member = pin["filename"].removesuffix(".zip") + ".json"
        # Consume the exact verified bytes, never reopen a replaceable path.
        with zipfile.ZipFile(io.BytesIO(data)) as archive:
            if archive.namelist() != [member]:
                raise ValueError("archive.structure")
            document = load(archive.read(member).decode("utf-8"))
        if set(document) != {pin["root"]}:
            raise ValueError("archive.root")
        records = document[pin["root"]]
        by_id = {}
        for index, record in enumerate(records):
            if record is None:
                continue  # Published archive holes retain their array indices.
            if not isinstance(record, dict):
                raise ValueError("record.object")
            fdc = record.get("fdcId")
            if not isinstance(fdc, Token) or fdc in by_id:
                raise ValueError("record.duplicate_or_invalid_id")
            by_id[fdc] = (index, record)
        result[pin["filename"]] = (pin, by_id)
    return result


MAPPING = {
    "Foundation": {"1003": ("protein", "g"), "1004": ("fat", "g"),
                   "1005": ("carbohydrate", "g"), "1008": ("energy", "kcal"),
                   "2047": ("energy", "kcal"), "2048": ("energy", "kcal")},
    "SR Legacy": {"1003": ("protein", "g"), "1004": ("fat", "g"),
                  "1005": ("carbohydrate", "g"), "1008": ("energy", "kcal")},
}


def screen(item, archive, duplicate=False):
    reasons = []
    warnings = []
    rows = []
    provenance = {}
    values = {}
    comparison = "not_requested"
    if duplicate:
        reasons.append("duplicate.full_plan_identity_or_record")
    if item.get("collision_audit") != "full_catalog_clear":
        warnings.append("collision.semantic_owner_review_pending")
    for field in ("identity", "preparation", "edible_material"):
        state = item.get(field)
        if state not in {"exact", "bounded_representative"}:
            reasons.append(field + ".missing_or_conflicting")
        elif state == "bounded_representative":
            warnings.append(field + ".bounded_representative")
    if item.get("basis") != "per_100g":
        reasons.append("basis.not_per_100g")
    if item.get("license", {}).get("decision") != "public_domain_approved":
        reasons.append("license.unapproved")
    if not all(item.get("license", {}).get(k) for k in ("reviewer_role", "reviewed_at")):
        reasons.append("license.review_provenance_missing")
    if not item.get("attribution") or not item.get("evidence_path") or not item.get("retrieved_on"):
        reasons.append("provenance.missing")
    if archive is None:
        reasons.append("record.missing_or_recipe_dependencies")
    else:
        pin, records = archive
        found = records.get(item.get("fdc_id"))
        provenance = {**pin, "fdc_id": item.get("fdc_id"),
                      "license": item.get("license"), "attribution": item.get("attribution"),
                      "retrieved_on": item.get("retrieved_on"),
                      "evidence_path": item.get("evidence_path")}
        if not found:
            reasons.append("record.not_found")
        else:
            index, record = found
            provenance.update(record_pointer=f"/{pin['root']}/{index}",
                              data_type=record.get("dataType"),
                              description=record.get("description"))
            required = item.get("required_preparation", {})
            state = required.get("state")
            description = record.get("description", "").lower()
            cooked = bool(re.search(r"\b(cooked|boiled|roasted|grilled|baked|fried)\b", description))
            raw = bool(re.search(r"\braw\b", description))
            if state not in {"raw", "cooked", "as_published"}:
                reasons.append("preparation.required_state_missing")
            elif (state == "raw" and cooked) or (state == "cooked" and raw):
                reasons.append("preparation.raw_cooked_conflict")
            elif (state == "raw" and not raw) or (state == "cooked" and not cooked):
                warnings.append("preparation.bounded_representative")
            for term in required.get("required_terms", []):
                if term.lower() not in description:
                    reasons.append("preparation.required_term_missing:" + term)
            for term in item.get("required_material_terms", []):
                if term.lower() not in description:
                    reasons.append("edible_material.required_term_missing:" + term)
            if item.get("expected_record_pointer") and item["expected_record_pointer"] != provenance["record_pointer"]:
                reasons.append("diff.provenance_record_pointer")
            if record.get("description") != item.get("description"):
                reasons.append("identity.record_description_mismatch")
            if record.get("dataType") != pin["data_type"] or record.get("foodClass") != "FinalFood":
                reasons.append("record.type_or_product_mismatch")
            mapping = MAPPING.get(record.get("dataType"), {})
            if not mapping:
                reasons.append("mapping.source_type_not_approved")
            seen = set()
            for i, row in enumerate(record.get("foodNutrients", [])):
                nutrient = row.get("nutrient", {})
                nutrient_id = nutrient.get("id")
                if nutrient_id not in mapping:
                    if nutrient_id in {"1003", "1004", "1005", "1008", "2047", "2048"}:
                        reasons.append("mapping.unsupported_nutrient_for_type:" + nutrient_id)
                    continue
                role, unit = mapping[nutrient_id]
                if not isinstance(nutrient_id, Token) or not isinstance(row.get("id"), Token):
                    reasons.append("provenance.numeric_row_identity_required:" + nutrient_id)
                if nutrient_id in seen:
                    reasons.append("nutrient.duplicate:" + nutrient_id)
                seen.add(nutrient_id)
                if nutrient.get("unitName") != unit:
                    reasons.append("unit.mismatch:" + nutrient_id)
                amount = row.get("amount")
                if not isinstance(amount, Token):
                    reasons.append("nutrient.missing_or_non_numeric:" + nutrient_id)
                    continue
                try:
                    value = Decimal(amount)
                    if not value.is_finite() or amount.startswith("-"):
                        raise InvalidOperation
                except InvalidOperation:
                    reasons.append("nutrient.invalid:" + nutrient_id)
                    continue
                if not row.get("id"):
                    reasons.append("provenance.row_id_missing:" + nutrient_id)
                if value > (Decimal(1000) if role == "energy" else Decimal(100)):
                    reasons.append("outlier.range:" + nutrient_id)
                zero = "not_zero" if value else (
                    "assumed_zero" if row.get("foodNutrientDerivation", {}).get("code") == "Z"
                    else "published_zero_cause_unknown")
                if not value:
                    warnings.append("nutrient." + zero + ":" + nutrient_id)
                rows.append({"nutrient_id": nutrient_id, "role": role,
                             "row_id": row.get("id"), "unit": nutrient.get("unitName"),
                             "amount_lexeme": amount, "zero_classification": zero,
                             "record_locator": f"/{pin['root']}/{index}/foodNutrients/{i}",
                             "metadata": {k: row[k] for k in row if k not in {"amount", "id", "nutrient"}}})
            energies = seen & {"1008", "2047", "2048"}
            energy = "1008" if energies == {"1008"} else "2048" if energies == {"2047", "2048"} else None
            if energy is None:
                reasons.append("energy.ambiguous_or_missing")
            for row in rows:
                row["selected"] = row["role"] != "energy" or row["nutrient_id"] == energy
                if row["selected"]:
                    values[row["role"]] = row["amount_lexeme"]
            if set(values) != {"energy", "protein", "carbohydrate", "fat"}:
                reasons.append("nutrient.required_missing")
            else:
                macro = sum(Decimal(values[k]) * n for k, n in [("protein", 4), ("carbohydrate", 4), ("fat", 9)])
                if abs(macro - Decimal(values["energy"])) > max(Decimal(20), Decimal(values["energy"]) * Decimal("0.2")):
                    warnings.append("outlier.macro_energy_diagnostic_only")
            expected = item.get("expected_rows")
            if expected is not None:
                actual = {r["nutrient_id"]: (r["row_id"], r["amount_lexeme"], r["unit"]) for r in rows}
                wanted = {r["nutrient_id"]: (r["row_id"], r["amount_lexeme"], r["unit"]) for r in expected}
                comparison = "equal" if actual == wanted else "different"
                if comparison != "equal":
                    reasons.append("diff.lexeme_value_row_or_unit")
                for role, value in item.get("expected_values", {}).items():
                    if role not in values or Decimal(values[role]) != Decimal(value):
                        reasons.append("diff.canonical_value:" + role)
                        comparison = "different"
            if any(r.startswith("diff.") for r in reasons):
                comparison = "different"
    fit = "C" if reasons else "B" if any(
        "bounded_representative" in w or "collision." in w for w in warnings
    ) else "A"
    if fit == "B" and not item.get("limits"):
        reasons.append("identity.representative_limits_missing")
        fit = "C"
    return {"id": item["id"], "fit": fit, "source_integrity": "verified_archive" if archive else "not_available",
            "review_state": "pending_human_review", "selectable": False,
            "reasons": sorted(set(reasons)), "warnings": sorted(set(warnings)),
            "source": provenance, "nutrients": rows, "values": values,
            "comparison": comparison, "limits": item.get("limits", []),
            "legacy_review_unchanged": item.get("legacy_review")}


def run(plan, archives):
    if plan.get("format") != "noura.food_dataset_draft_plan.v2" or plan.get("status") != "draft_only":
        raise ValueError("plan.contract")
    entries = plan["entries"]
    ids = Counter(e["id"] for e in entries)
    records = Counter((e.get("archive"), e.get("fdc_id")) for e in entries if e.get("fdc_id"))
    # Normalized/semantic judgments must come from the separately reviewed full
    # catalog audit. This detects repeated exact names, never claims semantics.
    names = Counter(e.get("description") for e in entries if e.get("description"))
    drafts = [screen(e, archives.get(e.get("archive")), ids[e["id"]] > 1 or
                     (e.get("fdc_id") and records[e.get("archive"), e.get("fdc_id")] > 1) or
                     (e.get("description") and names[e["description"]] > 1)) for e in entries]
    counts = {}
    for draft in drafts:
        source = draft["source"].get("data_type", "no_verified_record")
        counts.setdefault(source, {"A": 0, "B": 0, "C": 0})[draft["fit"]] += 1
    return {"format": "noura.food_dataset_draft.v2", "status": "pending_human_review",
            "auto_approval": False, "counts_by_source": counts, "drafts": drafts,
            "exceptions": [{"id": d["id"], "fit": d["fit"], "reasons": d["reasons"],
                            "warnings": d["warnings"]} for d in drafts if d["reasons"] or d["warnings"]]}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--plan", required=True, type=Path)
    parser.add_argument("--archive", required=True, action="append", type=Path)
    parser.add_argument("--baseline", required=True, type=Path)
    parser.add_argument("--root", required=True, type=Path)
    parser.add_argument("--checkout-contract", type=Path,
                        help="Explicit v2.1 sidecar; omission retains strict v2 raw pins")
    args = parser.parse_args()
    observations = None
    after = None
    try:
        baseline_data = args.baseline.read_bytes()
        baseline = document(baseline_data)
        contract_data = args.checkout_contract.read_bytes() if args.checkout_contract else None
        if contract_data is not None:
            observations = verify(baseline_data, contract_data, args.root)
            before = [v["path"] for v in observations if not v["accepted"]]
        else:
            before = baseline_diff(baseline, args.root)
        if before:
            raise ValueError("baseline.changed:" + ",".join(before))
        plan = json.loads(args.plan.read_text(encoding="utf-8"))
        paths = {p.name: p for p in args.archive}
        if len(paths) != len(args.archive):
            raise ValueError("archive.duplicate_path")
        report = run(plan, read_archives(plan["archives"], paths))
        if contract_data is not None:
            after = verify(baseline_data, contract_data, args.root)
            report["baseline_diff"] = [v["path"] for v in after if not v["accepted"]]
            report["checkout_verification"] = {"format": "noura.checkout_verification.v2.1",
                                               "before": observations, "after": after}
            if args.baseline.read_bytes() != baseline_data or args.checkout_contract.read_bytes() != contract_data or after != observations:
                raise ValueError("baseline.changed_during_run")
        else:
            report["baseline_diff"] = baseline_diff(baseline, args.root)
        report["plan_sha256"] = digest(args.plan.read_bytes())
        if report["baseline_diff"]:
            raise ValueError("baseline.changed_during_run")
        print(json.dumps(report, ensure_ascii=True, indent=2))
        return 1 if any(d["comparison"] == "different" for d in report["drafts"]) else 0
    except (ValueError, KeyError, OSError, zipfile.BadZipFile) as error:
        failure = {"status": "blocked", "error": str(error)}
        if observations is not None:
            failure["baseline_verification"] = observations
        if after is not None:
            failure["baseline_verification_after"] = after
        print(json.dumps(failure), file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
