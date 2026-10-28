# Food dataset strategy v2 — milestone audit

Date: 2026-10-29 (Asia/Saigon). Scope: local policy and read-only draft pipeline.
No independent new nutrition acceptance, catalog population or import.

## Git baseline and preserved history

* Initial branch: `feat/milestone-4c5-expansion-evidence-workflow`.
* Initial HEAD: `83eee3cb85bcc27c6fdfa9b4a775025a71b99461`.
* Fetch succeeded with sandbox network escalation; remote `origin/master`:
  `cd0141b41b0aad81cc9028b87d1fca2f0ba790d8`. Merge base equals that commit;
  0 behind / 9 ahead. Worktree and index were clean before changes.
* New branch: `feat/food-dataset-strategy-v2`, descendant of the 4C5 HEAD.
  Those nine local commits are unmerged, retained, not overwritten or reset.
* Preserved checkpoints: 4C5 `9d3471d` draft tool, `b511c83` workflow,
  `aba5094` initial batch-02 research, `5058dcc` source leads, `d2ec302`
  screening, `c2837b3` owner candidate acceptance, `f7e1739` archive screen,
  `5318462` structured-key binding amendment and `83eee3c` evidence matrix.

## Policy and deliverables

[FOOD_DATA_POLICY_V2.md](FOOD_DATA_POLICY_V2.md) contains the clause-by-clause
diff, supersession/activation distinction, A/B/C semantics, supported mapping,
warnings, proposed `manifest.v2-proposal.1` and separate downstream gates.
PLAN, STATUS, DECISIONS, FOOD_DATA_STRATEGY and expansion specification now
point to it, preserving historical sections. The default-portion gate and v1
validators remain intact; exact six-batch/exact-60 replacement needs explicit
owner activation before population.

[FOOD_DATA_PRIORITY_V2.md](FOOD_DATA_PRIORITY_V2.md) has 100 planning rows and
pending c51–c60 proposals. Frequency/quantifiability/UX scores are assumptions,
not usage analytics. H-handles do not allocate IDs; no replacement has collision
clearance. Source screening from 4C5 remains the evidence authority.

[Pipeline README](../tools/food_catalog/pipeline/README.md) documents execution,
inputs and limits. New engine/test files are `dataset_draft.py` and
`test_dataset_draft.py`; Dart `strategy_v2_v1_boundary_test.dart` preserves the
v1 rejection boundary. Research artifacts under
`tools/food_catalog/research/strategy_v2/` are `baseline.json`,
`shadow_plan.json`, `shadow_draft.json` and `shadow_exceptions.json`.

## Invariant and content-audit conclusion

Twenty-three governed manifest/schema/research JSON files match their baseline
raw byte count and SHA-256 before/after shadow execution. The baseline also
records original Git blob byte counts/digests. Canonical manifest checkout:
110590 bytes, SHA-256
`8153c0e801889c94a31e6d22ce0cf38ff9af84ad7e81c06ba38d762df804af43`;
Git LF blob: 108217 bytes, SHA-256
`ff1d5dd2e9170532a4246e6808bd6895a1fd1d0a99f35765a92a1e8b817f7943`.

All 40 manifest item nutrition digests, review objects, source references,
numeric bytes, empty aliases/portions and 23/10/7 assignments are unchanged.
All ten c41–c50 candidate/source/nutrient acceptances, 42 nutrient rows and
source-constraint digests remain unchanged. No accepted ledger was rewritten.
Existing consistency/contract tests validate digest/binding semantics; the
frozen byte comparison protects every reviewed field in addition to those tests.

Shadow comparison of the 40 starter records (164 rows) plus c41–c50 (42 rows):
50/50 records and 206/206 rows match row ID, source numeric lexeme, unit and
Decimal canonical value. Archive pins bind release/provenance; expansion record
pointers also match. Both exact local archives pass byte count/SHA-256/ZIP
member/CRC/root checks. No rounding or nutrient correction occurs.

| Verified archive source | A | B | C |
|---|---:|---:|---:|
| Foundation April 2026 | 8 | 3 | 0 |
| SR Legacy April 2018 | 32 | 9 | 0 |
| No verified recipe record | 0 | 0 | 8 |
| **Total** | **40** | **12** | **8** |

The 40 A scopes inherit historical acceptance, not a new food-identity audit.
Ten B are c41–c50 with retained `acceptable_unspecified` limits. The other two
B are shortlist c56 FDC 175047 and c58 FDC 169064; values are draft extraction
only, not accepted source-v2/nutrient evidence. Topping/formula/fat and surface
salt/wash/material limits remain unresolved. No B is selectable or upgraded to
A based on USDA integrity.

Eight C are c51–c55, c57, c59 and c60: governed recipes lack complete accepted
ingredient pins, exact measured cooked edible yields and finalized provenance/
license evidence. Existing alternative archive records do not establish those
owner-bounded identities. They stay quarantined, with all reason codes in the
exception report. No recipe ID/hash/yield is fabricated. Ten shortlist entries
still require semantic owner review; no source or replacement is accepted.

Zero warnings preserve uncertainty: five `assumed_zero` and five
`published_zero_cause_unknown` rows across the shadow set. Twelve entries carry
preparation and edible-material representative warnings, two also identity
warnings. No source token is replaced with a calculated zero. All 60 outputs
have pending human review and `selectable: false`.

This content conclusion establishes regression comparison against previously
accepted records and visibility of shortlist gaps. It does **not** independently
approve nutrition, B limits, recipe formulas, new sources, aliases, portions,
publication or import. Software test success is a separate conclusion below.

## Software validation

Commands were run with existing SDK/dependencies, no upgrade or install:

| Check | Result |
|---|---|
| Python TEST ONLY pipeline tests | 16 passed; mapping, energy policy, zero/missing, units, preparation/materials, duplicate, outlier, provenance/license, A/B/C, token/value diff, hash/size and read-only behavior |
| Focused Dart boundary/draft/starter consistency tests | Passed; initial focused run skipped optional real-archive test, full run supplied both explicit archive environment paths |
| `dart format --set-exit-if-changed .` | 102 files, 0 changes |
| `flutter analyze --no-pub` | No issues |
| Package `dart analyze` | No issues |
| Full food-catalog `dart test`, both pinned archive paths supplied | 680 passed, including the real 42-row c41?c50 archive comparison |
| `flutter test --no-pub` | 288 passed |
| `flutter build web --no-pub` | Passed; Wasm dry-run passed; CupertinoIcons font-family warning remains visible, no UI changed or visual-accuracy claim |
| Manifest validator on explicit canonical path | STRUCTURE VALID, 0 errors, 3 coverage warnings; RELEASE NOT_READY |
| `git diff --check` | Passed before handoff |

The initial sandboxed full food-catalog attempt had child CLI failures/timeouts;
direct Dart also demonstrated a denied SDK telemetry-session write outside the
workspace. That attempt was stopped and rerun with SDK-cache access. No tests
were deleted or weakened. Commands used `--suppress-analytics`; Flutter wrapper
SDK/cache writes required execution escalation. No remote application access
was used. The accepted-record archive test was enabled for the full run.

## Owner decisions and release boundaries

Before population: explicitly activate snapshot-based prerequisites in place
of exactly six batches/exactly 60 additions; approve concrete membership and
coverage deficits, resolve B limits/label policy, decide gram-only versioned
contract versus evidenced defaults, approve shortlist deferrals/replacements
with new IDs and global normalized/semantic audit. Existing IDs are never reused.

Development import then separately needs accepted complete snapshot evidence,
owner manifest review/publication/import-ready lifecycle, licensing/provenance,
collision/portion/alias/readiness gates, reviewed renderer/import artifact and
explicit development environment authorization and verification plan. No such
artifact or authorization is produced by this milestone.

Production release additionally needs compatible production contract/UI,
visible B estimate/limits if approved, search/logging/snapshot/security and
performance verification, accepted development runtime evidence, owner release
approval and deployment/recovery plan. Development import never implies
production approval. Canonical/accepted files, review states and catalog release
status remain unchanged; no SQL/import artifact, Supabase, production key,
Flutter food UI, publish, push or merge occurred.
