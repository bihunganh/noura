# NOURA food catalog tooling

## Food dataset strategy v2

See [the offline pipeline](pipeline/README.md) for explicit-path arbitrary-size
bulk drafts, A/B/C exceptions, immutable baseline and accepted-evidence shadow
comparison. It is a separate intermediate contract; all v1 validators and 4C5
tools documented below remain intact. [Policy v2](../../docs/FOOD_DATA_POLICY_V2.md)
records pending owner population/gram-only/B decisions; no import is enabled.

This isolated Dart package validates the repository's catalog manifest. Its
dependencies never enter the Flutter application's dependency graph.

## Expansion source screen (4C5 research only)

`bin/screen_expansion_sources.dart` reads the accepted batch-02 candidate
identities, a typed research-only plan, the accepted batch-01 source ledger
for archive pins, and explicit local ZIP paths. It verifies the pinned USDA
HTTPS URL/filename binding, byte size, SHA-256,
single-member ZIP structure and extraction integrity before reporting exact
record descriptions, FDC IDs, nutrient IDs and food-nutrient row IDs. It
omits nutrient amounts. It prints a JSON report to stdout and writes no files.
It requires `tar` on `PATH`.

From this package directory, redirect stdout only when a report artifact is
wanted; never pass a governed ledger or manifest as the output path:

```text
dart bin/screen_expansion_sources.dart --candidate ../../data/food_catalog/research/expansion_v1/candidate_spec.batch_02.json --pin-ledger ../../data/food_catalog/research/expansion_v1/source_selection.batch_01.json --plan research/batch_02_source_screen_plan.json --archive C:/verified/FoodData_Central_sr_legacy_food_json_2018-04.zip --archive C:/verified/FoodData_Central_foundation_food_json_2026-04-30.zip
```

The committed `research/batch_02_source_screen_report.json` is a reproducible
22-record research snapshot, with exceptions for all ten candidates. It is
**not** a source-v2 proposal or an accepted selection. The v2 validator now binds the
proposed key from structured candidate ID and source fields without reading
owner-review prose. No schema version change or migration of the accepted
c41-c50 ledger was needed. The existing v2 contract supports pending
`noura_recipe` research, but requires a genuine governed
recipe ID/version, evidence URI/hash and internal license review. The eight
recipe routes have no such approved source identity, complete ingredient pins
or measured finished yield. Do not alter accepted candidate rationales or
mark sources accepted to pass the validator. The amendment's CLI proof and
remaining production blockers are in
`docs/FOOD_CATALOG_SOURCE_V2_BINDING_AMENDMENT.md`.
The [batch-02 evidence matrix](../../docs/FOOD_CATALOG_BATCH_02_SOURCE_EVIDENCE_MATRIX.md)
compares the two conditional generic leads with excluded records and eight
recipe routes; the screen no longer treats owner-rationale wording as a
source-binding blocker.

## Expansion nutrient draft from pinned archives (4C5)

`bin/draft_expansion_nutrients.dart` reads an accepted source-v2 batch, its
matching accepted candidate batch, explicitly named local USDA ZIP archives,
and the four existing research schemas. It checks the source contract, actual
ZIP byte size/SHA-256, single JSON member and extraction integrity before
transcribing only selected FDC records. It requires `tar` on `PATH` (the
Windows-provided bsdtar or a compatible implementation). From this package:

```text
dart bin/draft_expansion_nutrients.dart --candidate ../../data/food_catalog/research/expansion_v1/candidate_spec.batch_01.json --source ../../data/food_catalog/research/expansion_v1/source_selection.batch_01.json --candidate-schema ../../data/food_catalog/research/expansion_v1/candidate_spec.v1.schema.json --source-schema ../../data/food_catalog/research/expansion_v1/source_selection.v2.schema.json --recipe-schema ../../data/food_catalog/research/expansion_v1/recipe_evidence.v1.schema.json --manufacturer-schema ../../data/food_catalog/research/expansion_v1/manufacturer_label_evidence.v1.schema.json --archive C:/verified/FoodData_Central_sr_legacy_food_json_2018-04.zip --archive C:/verified/FoodData_Central_foundation_food_json_2026-04-30.zip --compare-ledger ../../data/food_catalog/research/expansion_v1/nutrient_curation.batch_01.json --out-dir C:/draft-output
```

Create the output directory first, outside governed catalog evidence. The tool
refuses to overwrite `nutrient_draft.json` or `exceptions.json`. The draft is
**intermediate, pending human review, not a schema-valid production nutrient
ledger**: no review status, missing rationale, risk disposition or canonical
value is fabricated. The exception report distinguishes informational source
uncertainty, metadata and governed energy choices from blocking missing or
ambiguous rows and comparison differences. A blocking result exits 1. Fatal
archive or identity failures write a blocking exception report without a draft.
The source's preparation, edible-basis, risk and approval limits remain binding;
an expert must review identity/material scope, every row and metadata state,
published zero, energy and unresolved risks, then independently prepare and
validate any later production ledger. The optional comparison reports row-ID,
original-token and source-constraint differences; it never changes the ledger.
For the real-archive regression test, set `NOURA_SR_ARCHIVE` and
`NOURA_FOUNDATION_ARCHIVE` to the two locally verified ZIP paths before running
`dart test test/expansion_nutrient_draft_test.dart`.

Current state: c41-c50 candidate, source and nutrient evidence are 10/10
accepted; c51-c60 are ten identity-accepted candidate-only research
records. Their identity, route and
completeness matrices are in `docs/FOOD_CATALOG_BATCH_02_RESEARCH.md`.
The generator deliberately rejects batch 02 until a matching accepted
source-v2 ledger exists. Expansion manifest items are
0/60, while the canonical curation manifest still has 40 reviewed items. All
six batches and the global collision audit must close before a separately
authorized atomic 60-item manifest population.

## Expansion nutrient curation (4C3 contract)

`bin/validate_expansion_nutrient_curation.dart` is a separate, read-only CLI
for `noura.expansion_nutrient_curation.v1`. Supply the expansion nutrient,
candidate, and source-v2 schemas; the accepted candidate and source ledgers;
the proposed nutrient ledger; and exactly five explicit accepted starter
nutrient ledgers. For example, from this package directory:

```text
dart run bin/validate_expansion_nutrient_curation.dart --nutrient-schema ../../data/food_catalog/research/expansion_v1/expansion_nutrient_curation.v1.schema.json --candidate-schema ../../data/food_catalog/research/expansion_v1/candidate_spec.v1.schema.json --candidate ../../data/food_catalog/research/expansion_v1/candidate_spec.batch_01.json --source-schema ../../data/food_catalog/research/expansion_v1/source_selection.v2.schema.json --source-selection ../../data/food_catalog/research/expansion_v1/source_selection.batch_01.json --ledger <TEST_ONLY-or-future-reviewed-ledger.json> --existing-nutrient-ledger ../../data/food_catalog/research/starter_v1/nutrient_curation.batch_01.json --existing-nutrient-ledger ../../data/food_catalog/research/starter_v1/nutrient_curation.batch_02.json --existing-nutrient-ledger ../../data/food_catalog/research/starter_v1/nutrient_curation.batch_03.json --existing-nutrient-ledger ../../data/food_catalog/research/starter_v1/nutrient_curation.batch_04.json --existing-nutrient-ledger ../../data/food_catalog/research/starter_v1/nutrient_curation.batch_05.json
```

Only `--existing-nutrient-ledger` may repeat. Five distinct paths are required
and sorted deterministically; no directory is scanned. Production validation
pins the accepted baseline batch IDs, all 40 reviewed candidates, and the
raw SHA-256 of the actual supplied candidate, source, and five starter nutrient
ledgers. Each logical ledger has exactly two reviewed byte representations:
the LF Git blob and the CRLF bytes derived from that blob solely by inserting
`0x0D` before every `0x0A`. Both preserve all other bytes, including UTF-8,
numeric lexemes, whitespace, and terminal-newline state. The submitted nutrient
document declares the logical ID, `lf`/`crlf` representation, and actual
SHA-256 for candidate and source, plus five closed baseline pin objects. The
validator matches each declaration to its actual input bytes; it never hashes
normalized ledger bytes or accepts semantic-equivalent JSON, mixed endings,
bare CR, BOM, or a third serialization. Successful matches print sanitized
`PIN <logical-id> <representation> sha256:<digest> bytes=<count>` lines. Add
`--allow-test-fixtures` only for a marked `TEST_ONLY` ledger. Valid contracts,
including warning-only contracts, exit 0; contract failures and unavailable
files exit 1; usage errors exit 64. Other output contains only severity, stable
code, and composite RFC 6901 pointer. The CLI reads local files only and never
writes, downloads, imports, deploys, or contacts Supabase.

Diagnostic families are `schema`, `json`, `ledger`, `candidate`, `source`, `review`,
`archive`, `constraints`, `nutrient`, `energy`, `decimal`, `canonical`, `zero`,
`metadata`, `baseline`, `fixture`, and `nutrition`. The stable codes are:

- Schema/JSON: `schema.invalid`, `schema.definition_invalid`,
  `schema.hash_mismatch`, `schema.version_invalid`,
  `schema.candidate_version_invalid`, `schema.source_version_invalid`,
  `json.invalid`, `json.invalid_utf8`.
- Ledger byte identity: `ledger.bom_forbidden`, `ledger.mixed_line_endings`,
  `ledger.representation_unsupported`, `ledger.wrong_logical_ledger`,
  `ledger.hash_mismatch`.
- Candidate: `candidate.set_invalid`, `candidate.duplicate_id`,
  `candidate.duplicate`, `candidate.binding_mismatch`,
  `candidate.wrong_logical_ledger`,
  `candidate.declared_representation_mismatch`,
  `candidate.declared_digest_mismatch`.
- Source/provenance: `source.set_invalid`, `source.version_invalid`,
  `source.duplicate_candidate`, `source.duplicate_fdc`,
  `source.candidate_mismatch`, `source.binding_mismatch`,
  `source.wrong_logical_ledger`,
  `source.declared_representation_mismatch`,
  `source.declared_digest_mismatch`, `archive.attribution_missing`,
  `archive.provenance_mismatch`.
- Constraint/review: `constraints.snapshot_mismatch`,
  `constraints.digest_mismatch`, `review.source_batch_unaccepted`,
  `review.source_unaccepted`, `review.status_mismatch`,
  `review.rows_incomplete`, `review.batch_incomplete`.
- Nutrient identity: `nutrient.row_id_invalid`,
  `nutrient.source_row_mismatch`, `nutrient.identity_mismatch`,
  `nutrient.duplicate_role`, `nutrient.required_missing`,
  `nutrient.source_inventory_mismatch`.
- Energy: `energy.source_inventory_mismatch`, `energy.combination_invalid`,
  `energy.selection_invalid`, `energy.manual_review_pending`,
  `energy.macro_derived`, `energy.dual_difference_retained`.
- Decimals/canonical values: `decimal.lexeme_invalid`,
  `decimal.amount_invalid`, `decimal.canonical_mismatch`,
  `decimal.source_mismatch`, `decimal.scale_exceeded`,
  `decimal.exponent_forbidden`, `decimal.negative_zero`,
  `decimal.negative_amount`, `canonical.source_mismatch`,
  `canonical.amount_invalid`.
- Metadata/zero: `metadata.source_state_inconsistent`,
  `metadata.optional_absent`, `metadata.derivation_empty`,
  `metadata.derivation_details_absent`, `metadata.nutrient_source_empty`,
  `zero.classification_invalid`, `zero.published_cause_unknown`.
- Baseline/fixture/nutrition: `baseline.set_invalid`, `baseline.invalid`,
  `baseline.wrong_logical_ledger`, `baseline.declared_pin_missing`,
  `baseline.declared_representation_mismatch`,
  `baseline.declared_digest_mismatch`, `baseline.collision`,
  `fixture.production_forbidden`, `nutrition.macro_energy_plausibility`.

All codes are errors except `energy.dual_difference_retained`,
`metadata.optional_absent`, `metadata.derivation_empty`,
`metadata.derivation_details_absent`, `metadata.nutrient_source_empty`,
`zero.published_cause_unknown`, and `nutrition.macro_energy_plausibility`,
which are warnings. Errors are non-waivable.
The source-constraint digest follows the canonical UTF-8 JSON algorithm in
`data/food_catalog/research/expansion_v1/README.md`; caller snapshots and
digests are compared against the separately submitted accepted source. The
three explicit schema inputs are separately pinned by SHA-256 after CRLF-to-LF
normalization, so cross-platform checkout remains valid but reusing a schema
ID with altered validation rules is rejected. This schema-file policy does not
apply to evidence ledgers: their exact supplied bytes are always hashed.
Candidate, source and production nutrient evidence for c41-c50 are each
accepted 10/10; expansion manifest items remain 0/60. Nutrient acceptance
cannot approve source-risk resolution, aliases, portions, manifest population,
publication, import, SQL, deployment, or Supabase access.

Run from this directory:

```text
dart run bin/validate_food_catalog.dart ../../data/food_catalog/manifest.v1.json
dart test
```

Milestone 4C1 expansion evidence uses a separate read-only contract validator.
Supply every file path explicitly from this package directory:

```text
dart run bin/validate_expansion_research_contract.dart --candidate <candidate.json> --source-selection <source.json> --candidate-schema ../../data/food_catalog/research/expansion_v1/candidate_spec.v1.schema.json --source-schema ../../data/food_catalog/research/expansion_v1/source_selection.v1.schema.json --recipe-schema ../../data/food_catalog/research/expansion_v1/recipe_evidence.v1.schema.json --manufacturer-schema ../../data/food_catalog/research/expansion_v1/manufacturer_label_evidence.v1.schema.json [--recipe <recipe.json>] [--manufacturer <label.json>] [--survey-approval-artifact <approval.json> --survey-approval-repository-path <repo-relative-path>]
```

The command above preserves the historical v1 contract. All new expansion
source-selection evidence must explicitly supply
`source_selection.v2.schema.json` via `--source-schema` and a v2 batch document
via `--source-selection`; `--candidate` must explicitly supply the matching
candidate document. V2 binds candidate ID, number, key, group, identities,
review, and document SHA-256; validates rejected alternatives and cross-entry
source conflicts; and records nutrient-identifier presence without nutrient
amounts. It also checks preparation, edible basis, qualifiers, risks, and
distinct source-selection and batch review. These checks are research-only and
do not approve nutrient values, manifest population, publication, or import.
The earlier 4C2b contract-only milestone committed no real v2 source batch.
Milestone 4C2c now contains the separately owner-accepted `c41`-`c50`
source-research ledger; this tooling does not approve nutrient amounts or
manifest population.

V2 `exact_match` compares `candidate_required` and `selected_record` with
exact Dart string equality and requires a closed `record_support` array. Each
support object names `exact_description`, the selected FDC ID, a copy of that
record's full exact description, the governed assertion (`selected_record`,
`included_material`, or `excluded_material`), and a verbatim supporting excerpt.
The entire assertion must equal that excerpt and occur contiguously in the
same selected description; every included or excluded material needs its own
support. No trimming, case folding, Unicode normalization, punctuation rewrite,
translation, or keyword-level semantic inference is performed. The validator
binds submitted evidence to the selected description; independent archive
review still establishes whether that submitted description matches USDA.
Missing or mismatched support produces `record_support.required`,
`record_support.record_mismatch`, `record_support.text_mismatch`, or
`record_support.assertion_uncovered` at the affected RFC 6901 field; an unknown
support field fails the closed schema. `acceptable_unspecified` requires the
literal `unspecified` on the candidate or selected-record side, evidence naming
that side (`candidate requirement unspecified` or `selected record
unspecified`), and a nonempty `unspecified_states` list for edible basis.
An unspecified selected edible basis cannot assert included/excluded materials;
an exact match cannot retain unspecified edible states.
Included and excluded edible-material claims cannot overlap. Contradictions
produce `preparation.exact_match_inconsistent`,
`edible_basis.exact_match_inconsistent`, the corresponding
`*.unspecified_inconsistent`, or `edible_basis.material_conflict` at the
conflicting field or enclosing object.

Each non-null `food_nutrient_row_id` is unique within one selected source
record; null can repeat where the source has no row ID. IDs are not compared
across records or archives, whose ID spaces are not governed as shared here.
The later duplicate row receives `nutrient_presence.row_id_duplicate`.
Candidate numbers and proposed keys also have cross-entry uniqueness checks.

V2 USDA Branded archives require a canonical ASCII `YYYY-MM` or valid
Gregorian `YYYY-MM-DD` release and the exact filename
`FoodData_Central_branded_food_json_<release>.zip`. The URL must be the
unencoded, port-free, query-free HTTPS USDA `fdc-datasets` path containing
that exact filename. The validator binds the release, release month, filename,
URL, Branded record locator, and the independently reviewed archive's byte
count, digest, root, record pointer, and FDC ID. Moving names such as
`latest.zip` are invalid even when the fields agree. Branded diagnostics use
`branded.release_noncanonical`, `branded.release_calendar_invalid`,
`branded.archive_filename_unqualified`, `branded.archive_family_mismatch`,
`branded.archive_release_mismatch`, `branded.archive_url_invalid`,
`branded.archive_url_filename_mismatch`,
`branded.selected_record_release_mismatch`,
`branded.record_locator_mismatch`, and `branded.reviewed_archive_mismatch` at
the offending field or its existing enclosing review object. This rule does
not approve any real Branded release or product.

Accepted Branded entries additionally require `branded_exact_identity` with
five record-supported dimensions: `manufacturer`, `brand`, `product`,
`formulation`, and `market`. Each has `identity_text`,
`selected_record_text`, `record_locator`, and `evidence`; the locator must
identify the corresponding field under the selected Branded record, and the
evidence must name its FDC ID and exact selected-record text. The closed
binding duplicates the full candidate binding, selected record, selected
brand-owner/name/product/code, archive identity, and complete source review;
its independent reviewer and timestamp must match the accepted source review.
The product `identity_text` and copied binding description must each equal the
authoritative selected record's `exact_description` byte-for-byte; no
normalization or substring match is permitted. Pending Branded entries may omit
the block. These diagnostics point to existing submitted fields or enclosing
objects (RFC 6901), in deterministic code/path order:

- `branded.identity_missing`: absent, null, or blank identity block/dimension/field;
- `branded.identity_contradicted`: a required dimension is not record-supported;
- `branded.identity_mismatch`: dimension text differs from selected-record text or exposed brand/product field;
- `branded.identity_record_mismatch`: dimension locator is outside the selected record or points to the wrong field;
- `branded.identity_evidence_unsupported`: evidence lacks the exact record text or FDC ID;
- `branded.candidate_binding_mismatch`: candidate binding differs;
- `branded.record_binding_mismatch`: selected FDC record binding differs;
- `branded.product_record_mismatch`: asserted product identity differs from the authoritative selected record description;
- `branded.source_binding_mismatch`: brand/product or archive binding differs;
- `branded.review_binding_mismatch`: independent reviewer or timestamp differs; and
- `branded.generic_product_proxy`: candidate identity does not retain the exact brand/product identity.

Branded identity evidence and independent-review narratives also undergo the
v2 nutrient-quantity scan; product identity text is not treated as a nutrient
value field.

V2 narrative evidence cannot carry nutrient quantities. The bounded English
policy rejects signed/decimal/fraction/exponent or spelled-number quantities
paired with mass, energy, or percent units (including g, mg, micrograms, kg,
kcal, cal, kJ, joules, oz, lb and `%`), as well as nutrient or amount terms
paired with a numeric token. It permits qualitative wording such as `protein
identifier present`. Only designated rationale, evidence, disposition, note,
material, qualifier, risk, and review fields are scanned; structured FDC IDs,
nutrient IDs, row IDs, dates, hashes, and archive sizes are not. Violations
receive `nutrient_presence.quantity_in_narrative` at the exact text field.

Use `--recipe` for a NOURA recipe source, `--manufacturer` for a manufacturer
label source, and both Survey approval flags for Survey/FNDDS. The repository
path must match the source selection's approval binding; the artifact file is
read only because the caller explicitly supplies it. Repeated, missing, or
unknown valued flags exit 64 before validation. Valid contracts exit 0; invalid
contracts exit 1 with only stable codes and RFC 6901 pointers printed. The
public Dart validator also accepts explicit lists for cross-document duplicate
checks and explicit schema contents and approval bytes.

JSON Schema validates the closed structure of each document. The reusable
validator then checks candidate/source/evidence links, review states, exact
Survey artifact bytes, and manufacturer per-100-g arithmetic using exact
decimals with an explicit output scale and `half_away_from_zero` rounding.
External archive integrity, source truth, cultural identity, and licensing
still require independent evidence review. This tool performs no network call,
write, import, or Supabase operation.

Milestone 4D3a adds a separate read-only pre-manifest nutrient-curation
validator. Run it with **explicit** local paths, from this package directory:

```text
dart run bin/validate_nutrient_curation.dart --schema ../../data/food_catalog/research/starter_v1/nutrient_curation.v1.schema.json --ledger <nutrient-ledger.json> --source-selection ../../data/food_catalog/research/starter_v1/source_selection.batch_01.json
```

For the clearly marked synthetic fixture only, add `--allow-test-fixtures` and
use `test/fixtures/valid_nutrient_curation.v1.json` as `--ledger`. The fixture
uses synthetic nutrient amounts bound to the existing batch-01 source-selection
identity evidence; no production nutrient amount is implied. The invalid
fixture exits nonzero. The command prints only severity, stable code, and JSON
pointer, never nutrient values or submitted text; it reads files but does not
write a ledger, fetch USDA data, generate SQL, or touch Supabase. It verifies
ledger/source-selection internal consistency, not the truth of claimed USDA
amounts. Milestone 4D3b performed the independent archive review; all 40
production entries are now reviewed/accepted.

Nested USDA metadata has explicit object-presence states. Derivation uses
`absent_from_pinned_record`, `present_empty`, `present_without_details` (no own
method fields, but a nested source object exists), `present` with code and
description, or `not_applicable` when derivation methodology does not apply to
the row. Nutrient source uses `absent_from_pinned_record`, `present_empty`,
`present` with ID, code, and description, or `not_applicable`. The latter state
is valid only when both derivation and nutrient source are `not_applicable`;
neither object has detail fields. It does not assert USDA object presence or
stand in for an absent or empty USDA object. The schema and semantic validator
reject conflicting states and unexpected fields. `metadata.optional_absent`
warns about genuinely absent optional metadata; `metadata.derivation_empty` and
`metadata.derivation_details_absent` distinguish empty and detail-free outer
objects; `metadata.nutrient_source_empty` identifies a present empty source.
Malformed shapes use `metadata.derivation_shape_invalid` or
`metadata.source_shape_invalid`; conflicting outer/source states use
`metadata.source_state_inconsistent`; unknown states use
`metadata.presence_invalid`. Diagnostics point to the affected object or
presence field. Local validation checks the ledger's internal claims; the
completed 4D3b archive review verified those claims against USDA JSON.

Milestone 4D3c adds
`test/starter_manifest_consistency_test.dart`. It binds the 40-item production
manifest to all ten source-selection and nutrient-curation ledgers, including
the exact 160 submitted nutrient tokens, energy decisions, digests, provenance,
names, coverage mapping, empty alias/portion policy, and reviewed-but-unpublished
lifecycle. The current catalog version is `4d3c-reviewed-v1`; all 40 item
reviews use role `project_owner` and timestamp `2026-10-06T10:30:51Z`, while
catalog status remains `curation`. The production validator reports structural
validity, exactly three coverage
warnings at 23/10/7, and `RELEASE NOT_READY`; these tools do not render SQL,
import data, contact or remotely verify Supabase, publish foods, implement
Flutter food features, or establish release readiness.

JSON Schema Draft 2020-12 owns structural validation. The Dart semantic layer
owns database compatibility, exact-decimal conversion, PostgreSQL-equivalent
identity normalization, provenance, recipe graph, release readiness, waivers,
and defense-in-depth sensitive-data checks.

Pinned dependencies:

- `mcp_dart 2.4.1` (MIT): offline Draft 2020-12 engine; same-document `$ref`,
  object closure, composition and numeric/string constraints are exercised by
  this package. Draft 2020-12 `format` remains annotation behavior, so the
  semantic layer explicitly validates calendar dates and UTC timestamps.
- `unorm_dart 0.3.2` (MIT): Unicode 17 NFC.
- `crypto 3.0.7` (BSD-3-Clause): SHA-256 integrity and nutrition digests.

`mcp_dart` is broader than this tool requires, but it is isolated here and was
selected because the smaller reviewed Dart validators were Draft 7, omitted
required `$ref`/composition behavior, ignored unknown keywords, or lacked a
clear license. Its resolved footprint is recorded in `pubspec.lock`.

The exact-number lexical pass reads the original JSON before binary floating
point can affect validation. It rejects exponent notation and negative zero;
semantic calculations use `BigInt`-backed exact decimals. PostgreSQL provenance
and artifact hashes are under `vendor/postgresql`.
