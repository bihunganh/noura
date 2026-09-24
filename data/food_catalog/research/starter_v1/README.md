# USDA source-selection research: starter catalog

## Research index

- Batch 01: candidates 1-5 (`source_selection.batch_01.json`)
- Batch 02: candidates 6-15 (`source_selection.batch_02.json`)
- Batch 03: candidates 16-25 (`source_selection.batch_03.json`)
- Batch 04: candidates 26-35 (`source_selection.batch_04.json`)
- Batch 05: candidates 36-40 (`source_selection.batch_05.json`)
- Nutrient-curation batch 01: candidates 1-5
  (`nutrient_curation.batch_01.json`)
- Nutrient-curation batch 02: candidates 6-15
  (`nutrient_curation.batch_02.json`)
- Nutrient-curation batch 03: candidates 16-25
  (`nutrient_curation.batch_03.json`)
- Nutrient-curation batch 04: candidates 26-35
  (`nutrient_curation.batch_04.json`)
- Nutrient-curation batch 05: candidates 36-40
  (`nutrient_curation.batch_05.json`)

Source-selection evidence across batches 01-05 now covers exactly 40/40 starter
candidates. Production nutrient curation covers 40/40 candidates in draft
batches 01-05, and all five nutrient-curation ledgers now exist. Curation
remains pending final cross-batch review, and its nutrient values are not yet
approved for canonical-manifest population. The canonical manifest still
intentionally contains zero foods. No aliases or household portions are
approved. No manifest import or Supabase deployment has occurred, and the
catalog remains not release-ready. All identity, provenance, and portion gates
remain active, including every earlier unresolved mapping or
material-qualifier warning.

## Pre-manifest gates and next steps

The 40/40 selections remain research evidence, not approved manifest entries.
Source-distinguishing qualifiers remain binding and must enter the canonical
identity or receive an explicit reviewed disposition; absent qualifiers remain
unspecified. Identity reconciliation is required before manifest population.
Records must not be combined and default portions remain unapproved. Milestone
4D3a approves a NOURA energy-selection rule and published-zero policy. Batches
01-05 directly transcribe candidate 1-40 nutrient evidence under those rules,
with draft review status. All five ledgers now exist; curation remains pending
final cross-batch review before later manifest population. A waiver cannot
erase an identity mismatch.

Before later manifest population and import, the remaining gates are:

1. Final identity and qualifier disposition.
2. Final cross-batch review of draft nutrient curation under the approved 4D3a
   energy and zero policies.
3. Provenance/evidence binding.
4. Alias and default-portion review.
5. Manifest population.
6. Repository validator execution.
7. Release-readiness validation.
8. Import tooling.
9. Development import/runtime verification.
10. Supabase deployment only in a separately authorized scope.

The repository validator already exists; step 6 means running it against the
populated manifest, not creating replacement validation tooling.

## Status and scope

Source-selection batches 01-05 cover all 40 NOURA starter candidates.
Nutrient-curation batch 01 holds exact USDA nutrient evidence for candidates
1-5, batch 02 covers candidates 6-15, batch 03 covers candidates 16-25, and
batch 04 covers candidates 26-35; batch 05 covers candidates 36-40. All remain
draft and pending final cross-batch review. None of these files are approved
catalog foods or authorize publication or import.
No nutrient quantity from this research has entered
`data/food_catalog/manifest.v1.json`; no import or Supabase work occurred.

The pilot used only these official USDA FoodData Central JSON releases from the
[downloadable datasets page](https://fdc.nal.usda.gov/download-datasets/):

- Foundation Foods, April 2026:
  `FoodData_Central_foundation_food_json_2026-04-30.zip`
- SR Legacy, April 2018:
  `FoodData_Central_sr_legacy_food_json_2018-04.zip`

The archive URLs, byte sizes, retrieval date, and SHA-256 digests are recorded
in `source_selection.batch_01.json`. Branded Foods, FNDDS/Survey Foods, the
FoodData Central API, and unofficial sources were not used.

## Selection rules

Each candidate was compared against both permitted releases. A Foundation Foods
record was selected only when its food identity, raw/cooked state, preparation,
and edible material matched the candidate. Otherwise, an exact SR Legacy record
was selected. Records were rejected when they changed the cut, included skin or
separable fat, used an added solution, were raw instead of cooked, used a
different cooking method, or represented branded, restaurant, breaded, survey,
or recipe food.

The source-selection pilot does not combine or average records, derive cooked
nutrition from raw nutrition, weaken a candidate identity, or fill a missing
qualifier by inference. Its required nutrient checks are presence-only; the
source-selection ledgers contain no nutrient amounts. The separate draft
nutrient-curation ledgers hold batch 01-05 quantities and row metadata.

## Reproduction

1. Visit the official USDA FoodData Central downloadable datasets page linked
   above.
2. Download the two exact JSON archives named above.
3. Verify their byte sizes and SHA-256 digests against the dataset entries in
   `source_selection.batch_01.json`.
4. Extract each archive outside the repository and confirm the JSON root is
   `FoundationFoods` or `SRLegacyFoods`, respectively.
5. Locate a selected record by its string-valued `selected_fdc_id` and compare
   its `dataType`, exact `description`, `foodCategory.description`,
   `publicationDate`, portions where cited, and required `foodNutrients`
   identifiers with the corresponding selection object.
6. Review every listed rejected alternative against the same identity,
   preparation, and edible-portion rules.

This process needs no API key and makes no network request other than obtaining
the two public archives from the official USDA host.

## 4D3b draft nutrient curation

The closed `nutrient_curation.v1.schema.json` and local validator are 4D3a
infrastructure. Draft `nutrient_curation.batch_01.json` covers candidates 1-5,
batch 02 covers candidates 6-15, batch 03 covers candidates 16-25, and batch 04
covers candidates 26-35; batch 05 covers candidates 36-40: 40/40 direct USDA
transcriptions from the two pinned official archives. All five ledgers now
exist and remain draft pending final cross-batch review. Their nutrient values
are not yet approved for canonical-manifest population. The canonical manifest
remains at zero foods; aliases and household portions remain unapproved. No
import, deployment, or Supabase work occurred. No item is approved, published,
or release-ready.

## Relationship to the manifest contract

If a later curation milestone promotes one of these selections, the complete
manifest item still needs all schema-required identity and version fields,
source provenance and dates, evidence and license review, four per-100-g
nutrients and raw-source evidence, aliases, portion disposition, lifecycle
review, and a valid nutrition digest. For this generic, non-composite batch,
that later item must set `brand` to null, `mixed_dish` to false, and `recipe` to
null. The `nutrition_estimated` disposition recorded here assumes direct
transcription from the one selected record; it must be revisited if any
conversion or derivation is proposed.

Portion weights and aliases are not approved by this pilot. In particular, a
future default portion must be reviewed independently and must not be inferred
from a label alone.

## Attribution and reuse

Data source: U.S. Department of Agriculture, Agricultural Research Service,
FoodData Central. FoodData Central data are public-domain data made available
under CC0; USDA requests source attribution. This repository records that
attribution while preserving the exact source release and FDC identifier.
