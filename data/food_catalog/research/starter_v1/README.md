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
candidates. Production nutrient curation covers 40/40 candidates and all five
ledgers are reviewed/accepted after independent archive and cross-batch review.
Milestone 4D3c atomically transcribed the selected evidence into 40 canonical
manifest items. The separate 4C owner review marks all 40 items reviewed in
`4d3c-reviewed-v1`; catalog status remains `curation`, and every item remains
unpublished. Aliases and household/default portions remain
unavailable and empty. No manifest import, publication, or Supabase deployment
has occurred, no remote verification was performed, and the catalog remains
not release-ready.

## Completed local curation and next steps

The 40/40 selections remain research evidence that binds the reviewed curation
manifest; the reviewed items are not approved or published catalog rows.
Source-distinguishing qualifiers remain binding and must enter the canonical
identity or receive an explicit reviewed disposition; absent qualifiers remain
unspecified. Records were not combined, no default portion was inferred, and a
waiver cannot erase an identity mismatch. The natural display-name layer keeps
technical qualifiers in `preparation_state` or the curator note. Coverage
groups are discovery labels, not origin claims.

The remaining dependency order is:

1. Resolve the three soft-target coverage deficits.
2. Review aliases independently.
3. Review portion applicability and gram weights independently.
4. Obtain catalog approval and release readiness.
5. Publish items and promote the catalog to `import_ready`.
6. Implement and independently review a deterministic renderer and generated
   migration.
7. Obtain separate development Supabase authorization.
8. Apply the migration and remotely verify the development catalog.
9. Implement Flutter repository, RPC adapter, state, and UI integration.
10. Obtain separate production authorization.

## Status and scope

Source-selection batches 01-05 cover all 40 NOURA starter candidates.
Nutrient-curation batch 01 holds exact USDA nutrient evidence for candidates
1-5, batch 02 covers candidates 6-15, batch 03 covers candidates 16-25, and
batch 04 covers candidates 26-35; batch 05 covers candidates 36-40. All remain
reviewed/accepted evidence. That acceptance authorizes their exact local
curation use. The later item review records all 40 as reviewed, but neither
evidence acceptance nor manifest review makes them approved catalog foods or
authorizes publication or import. Their 160 selected canonical nutrient
tokens now appear exactly in `data/food_catalog/manifest.v1.json`; no renderer,
SQL/seed generation, import, publication, Supabase work, or remote verification
occurred.

The pilot used only these official USDA FoodData Central JSON releases from the
[downloadable datasets page](https://fdc.nal.usda.gov/download-datasets/):

- Foundation Foods, April 2026:
  `FoodData_Central_foundation_food_json_2026-04-30.zip`
- SR Legacy, April 2018:
  `FoodData_Central_sr_legacy_food_json_2018-04.zip`

The archive URLs, byte sizes, batch-specific retrieval dates, and SHA-256
digests are recorded in each source-selection batch. Branded Foods,
FNDDS/Survey Foods, the FoodData Central API, and unofficial sources were not
used.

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

## 4D3b reviewed nutrient curation and 4D3c binding

The closed `nutrient_curation.v1.schema.json` and local validator are 4D3a
infrastructure. `nutrient_curation.batch_01.json` covers candidates 1-5,
batch 02 covers candidates 6-15, batch 03 covers candidates 16-25, and batch 04
covers candidates 26-35; batch 05 covers candidates 36-40: 40/40 direct USDA
transcriptions from the two pinned official archives. All five ledgers are
reviewed/accepted. The canonical manifest contains their 40 corresponding
reviewed, unpublished items with exact selected values, candidate-based keys,
and deterministic
archive-bound notes. Aliases and household/default portions remain empty. No
item is approved, published, imported, deployed, or release-ready.

## Relationship to the manifest contract

Each populated manifest item carries all schema-required identity/version,
source/date, archive evidence, license review, four per-100-g values and raw
values, portion disposition, reviewed lifecycle, and nutrition digest fields.
Every generic, non-composite item has `brand: null`, `mixed_dish: false`,
`recipe: null`, and `nutrition_estimated: false` because its values are direct
transcriptions from one selected record.

Portion weights and aliases were not approved by this milestone and therefore
remain empty. Direct grams remain usable. Any future alias or default portion
must be reviewed independently and must not be inferred from a label alone.

## Attribution and reuse

Data source: U.S. Department of Agriculture, Agricultural Research Service,
FoodData Central. FoodData Central data are public-domain data made available
under CC0; USDA requests source attribution. This repository records that
attribution while preserving the exact source release and FDC identifier.
