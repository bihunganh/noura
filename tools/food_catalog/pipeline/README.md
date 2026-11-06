# Food dataset v2 offline draft pipeline

Python 3.9+ standard library; no dependency installation. This separate draft
format accepts arbitrary-size plans without changing the ten-candidate closed
accepted-evidence contract. It cannot write a manifest/ledger or mark a food
accepted, reviewed, published, selectable or import-ready.

From `tools/food_catalog`, every path is explicit:

```powershell
python pipeline/dataset_draft.py --plan research/strategy_v2/shadow_plan.json --baseline research/strategy_v2/baseline.json --checkout-contract research/strategy_v2/checkout_contract.v2.1.json --root ../.. --archive C:/dev/food-archive-4c5/FoodData_Central_foundation_food_json_2026-04-30.zip --archive C:/dev/food-archive-4c5/FoodData_Central_sr_legacy_food_json_2018-04.zip
$env:PYTHONDONTWRITEBYTECODE='1'
python -m unittest discover -s pipeline -p 'test*.py' -v
```

The program reads verified ZIP bytes in memory, emits one deterministic JSON
draft plus exception list to stdout and never opens an output file. Baseline
and input/archive errors return 1 with a blocked error on stderr. Successful
quarantine is a valid screening result; C items do not make the tool crash.
Accepted-evidence comparison differences return 1. Wrong/missing CLI flags
return argparse error 2. No network, credentials, SQL, Supabase or runtime UI.
Caller may capture stdout into a new, explicitly chosen research report path;
the engine supplies no implicit output location or overwrite behavior.

Owner-approved checkout-verification **v2.1** is explicit opt-in; omission of
`--checkout-contract` retains original v2 strict raw pins. See the versioned
amendment in policy v2. The sidecar binds the unchanged baseline document and
all 23 paths. Declared UTF-8 JSON text accepts exactly the pinned LF bytes or
their pure LF-to-CRLF conversion; binary is exact-only. It rejects BOM, bare
CR, mixed EOL within a file, newline/content/JSON-format changes, wrong pins,
paths or declarations. It never rewrites input or compares JSON semantics.
The verifier independently pins the original baseline LF document's size and
SHA-256 in code. Caller baseline/sidecar agreement is insufficient: rebuilding
both to approve changed input returns `baseline.trust_anchor_mismatch`. This
code authority works offline outside Git and has no CLI/environment override.
Future baseline activation needs a separately reviewed/versioned code change.
The frozen contract has 23 JSON paths; binary exact-byte behavior is additionally
exercised with a disposable TEST ONLY verifier build whose code anchor explicitly
pins a binary fixture. The unmodified production CLI rejects that fixture.
The report exposes actual raw sizes/hashes/representations before and after;
representation changes during the run are blocked. Rejected files have raw
observations/reason codes in stderr. Historical shadow reports remain unchanged.

Plan format `noura.food_dataset_draft_plan.v2`, `status: draft_only`:

* `archives`: exact filename/size/SHA-256/official URL/release/root/data type.
  Only the explicitly supplied archive set is read; all pins must agree with
  verified bytes. Release and licensing eligibility still require evidence review.
* `entries`: research ID, archive name/FDC ID/exact description (or null for
  missing recipe), per-100-g basis, identity/preparation/edible-material states
  (`exact`, `bounded_representative`, otherwise quarantine), required raw/cooked/
  as-published preparation and optional required description/material terms.
* License decision/reviewer/timestamp, attribution, retrieval date, explicit
  evidence path and limits are retained. States are hypotheses, not approvals.
  Representative records require limits. New scope needs semantic owner review.
* `expected_rows`/`expected_values`/`expected_record_pointer` enable read-only
  shadow comparisons. Lexeme equality and numeric equality are distinct checks.
* `collision_audit` records a prior judgment, never manufactures it. Built-in
  duplicate checks cover the whole supplied plan; authoritative normalized and
  semantic review must cover the whole current/proposed catalog before change.

Current source-specific mappings and unsupported-type quarantine are documented
in [policy v2](../../../docs/FOOD_DATA_POLICY_V2.md). No arbitrary serving/unit
conversion or invented nutrient is supported. Unsupported source, missing
nutrient, record/product mismatch, unknown license or recipe gaps stays C.
All fit classes have pending review and `selectable: false`, even if an input
contains an `owner_approved` assertion. B selection requires a future approved
contract, owner limits and a visible estimate label in the UI.

`research/strategy_v2` contains a frozen baseline, shadow input, resulting full
draft and separate exceptions. Archive files are intentionally not committed.
The input adapter copies historical expected rows and constraints; it does not
create accepted source-v2 evidence for c51–c60. See the audit document for
provenance/invariant checks and the distinction between software validation and
nutrition acceptance. Existing 4C5 draft/screen tools remain available.
