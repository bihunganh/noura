# Coverage expansion v1 research contracts

This directory contains the closed schema contracts for the owner-approved
`coverage-expansion-v1` research plan and the candidate-only batch 01 ledger
`candidate_spec.batch_01.json`. Its ten project-owner-accepted identities and
coverage groups (`c41`-`c50`) may progress to research, but are not source or
manifest approvals. Prospective keys `starter-v1-c41` through
`starter-v1-c50` are not manifest entries. The candidate objects retain
`allocation.state: proposed` and `independent_review.status: accepted`;
acceptance has only the limited meaning stated in their `approval_limits`.
There is no source selection, nutrient value, alias, portion, recipe instance,
manufacturer product, or manifest item here.

Batch 01 compares the full `4d3c-reviewed-v1` 40-item catalog, its 40
English lookup identities, and all ten new Vietnamese and English identities.
Each collision-review pointer addresses its recorded audit note in the
composite candidate list (`/candidates/<index>/...`). The batch-specific test
recomputes pinned normalization from the actual ledger and current manifest;
semantic distinctions are independently recorded in each candidate note.
Western cultural references establish classification only, not nutrient data.

The current 40 manifest assignments are grandfathered. Future allocations are
fixed as follows:

- `c41`-`c47`: `batch_01`, `fitness_basic`;
- `c48`-`c50`: `batch_01`, `western`;
- `c51`-`c60`: `batch_02`, `western`;
- `c61`-`c70`: `batch_03`, `western`;
- `c71`-`c80`: `batch_04`, `vietnamese`;
- `c81`-`c90`: `batch_05`, `vietnamese`;
- `c91`-`c100`: `batch_06`, `vietnamese`.

Allocated identifiers are never reused. Replacements begin at the next unused
identifier, no earlier than `c101`, and explicitly identify the superseded
allocation.

The schemas are:

- `candidate_spec.v1.schema.json`: identity, allocation, coverage,
  dependencies, collision review, and independent-review contract;
- `source_selection.v1.schema.json`: historical discriminated eligible-source
  evidence, preserved byte-for-byte;
- `source_selection.v2.schema.json`: required for all new expansion source
  evidence. It adds exact candidate/key and document binding, structured
  rejected alternatives, nutrient-identifier presence (never amounts),
  preparation/edible-basis/qualifier dispositions, risks, and separate source
  and batch reviews;
- `recipe_evidence.v1.schema.json`: versioned no-retention recipe evidence; and
- `manufacturer_label_evidence.v1.schema.json`: exact formulation and label
  conversion evidence.

Foundation April 2026 and SR Legacy April 2018 retain their existing pinned
archive contracts. Survey/FNDDS requires a separately supplied approval
artifact bound by hash to its selection. Its downloadable archive must use the exact
`FoodData_Central_survey_food_json_<release-token>.zip` family, where the token
is a valid `YYYY-MM-DD`, `YYYY-MM`, or ordered `YYYY-YYYY` identifier. The
selected and approved releases must each equal that entire ASCII token, with
no descriptive label, whitespace, or normalization. The
canonical URL is the unencoded HTTPS USDA `fdc-datasets` path plus that exact
filename; a matching approval artifact cannot legitimize `latest.zip` or
another moving name. No real Survey release is approved here. USDA Branded must
retain exact brand/product identity and cannot be a generic proxy. V2 Branded
archives additionally require an ASCII calendar-valid `YYYY-MM` or
`YYYY-MM-DD` release, an exact
`FoodData_Central_branded_food_json_<release>.zip` filename, and a canonical
unencoded HTTPS USDA `fdc-datasets` URL. The reviewed archive binds its release,
filename, byte count, SHA-256, JSON root, and record locator; moving names such
as `latest.zip` fail even if all fields agree. An accepted Branded v2 entry also
requires `branded_exact_identity`: a closed, independently reviewed block for
manufacturer, brand, product, formulation, and market. Each dimension records
an exact identity text, selected-record text, field locator beneath the pinned
Branded record, and evidence naming the selected FDC ID and text. The block
binds the complete candidate, selected record, brand-owner/name/product/code,
archive family/release/filename/URL/bytes/SHA-256/root, and the complete
source review.
For accepted Branded selections, the asserted product `identity_text` must
equal `selected.source.record.exact_description` exactly, as must the copied
binding description. No trimming, case folding, punctuation or Unicode
normalization, substring, or semantic match substitutes for this equality.
Contradicted, absent, generic, unrelated-record, or preparation-only evidence
cannot establish acceptance. Missing formulation or market evidence is not
inferred; that source stays pending or rejected. No real Branded release or
product is approved here. NOURA
recipes and manufacturer labels reference their dedicated evidence contracts.
An English USDA description alone cannot support Vietnamese or Western coverage.

These contracts do not authorize downloads, live APIs, Open Food Facts, NIN,
FAO, supplements, whey, SQL, import/rendering, Supabase, or Flutter work.

Use the read-only tool documented in `tools/food_catalog/README.md` with every
document and schema path supplied explicitly. JSON Schema alone checks one
document's structure. The reusable validator additionally checks bindings,
Survey approval bytes, and exact-decimal manufacturer conversion. Neither
check replaces independent archive, identity, licensing, or source review.
The v2 contract was required before the first production source batch because
v1's closed source object could not validate these decisions. No v2 source
batch or real FDC selection is committed here. Candidate batch 01 remains
accepted for research, while source coverage is 0/10. Presence of nutrient
identifiers is not approval of nutrient values; license review and source
selection review are distinct. The manifest remains at 40 reviewed curation
items with coverage 23/10/7 and release NOT_READY.
