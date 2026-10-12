# Coverage expansion v1 research contracts

This directory contains the closed schema contracts for the owner-approved
`coverage-expansion-v1` research plan and the candidate-only batch 01 ledger
`candidate_spec.batch_01.json`. Its ten project-owner-accepted identities and
coverage groups (`c41`-`c50`) may progress to research, but are not source or
manifest approvals. Prospective keys `starter-v1-c41` through
`starter-v1-c50` are not manifest entries. The candidate objects retain
`allocation.state: proposed` and `independent_review.status: accepted`;
acceptance has only the limited meaning stated in their `approval_limits`.
Candidate approval does not approve a source selection, nutrient value, alias,
portion, recipe instance, manufacturer product, or manifest item.

Milestone 4C2c adds `source_selection.batch_01.json`, the first production v2
source-research ledger. It binds all ten candidates to archive-backed Foundation
or SR Legacy records and records 30 rejected alternatives, nutrient-identifier
presence, dispositions, and unresolved risks. All ten source reviews and the
batch review are **accepted** by `project_owner` at the shared UTC timestamp
`2026-10-11T17:40:00Z`. This is 10/10 accepted source selections, distinct
from the earlier 10/10 accepted candidate identities. Acceptance covers the
selected USDA record identities, archive and provenance evidence, 30 rejected
alternatives, preparation and edible-basis dispositions, unresolved risks, and
required nutrient-identifier presence only. It is not nutrient-amount curation,
manifest population, or release authorization.
V2 exact preparation or edible-basis claims now require closed, selected-record
support for the full assertion and each included/excluded material. The current
batch remains `acceptable_unspecified` where the selected descriptions do not
establish the full candidate-required detail; it does not fabricate exact
support or approve a material handling state.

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

The schemas and production research document are:

- `candidate_spec.v1.schema.json`: identity, allocation, coverage,
  dependencies, collision review, and independent-review contract;
- `source_selection.v1.schema.json`: historical discriminated eligible-source
  evidence, preserved byte-for-byte;
- `source_selection.v2.schema.json`: required for all new expansion source
  evidence. It adds exact candidate/key and document binding, structured
  rejected alternatives, nutrient-identifier presence (never amounts),
  preparation/edible-basis/qualifier dispositions, risks, and separate source
  and batch reviews;
- `source_selection.batch_01.json`: ten owner-accepted source-research entries for
  `c41`-`c50`, bound to the candidate ledger by its raw-file SHA-256;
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

The contract-only milestone did not authorize downloads. Milestone 4C2c
separately authorized fresh downloads of the two exact pinned USDA archives
for local research. Their official final URLs, filenames, byte counts,
SHA-256 digests, ZIP CRCs, single JSON members, roots, slot and record counts,
`FinalFood` classes, and dataset types were verified before recording entries.
The archives and extracted contents are not committed. No live API, Open Food
Facts, NIN, FAO, supplements, whey, SQL, import/rendering, Supabase, or Flutter
work is authorized by this research batch.

Use the read-only tool documented in `tools/food_catalog/README.md` with every
document and schema path supplied explicitly. JSON Schema alone checks one
document's structure. The reusable validator additionally checks bindings,
Survey approval bytes, and exact-decimal manufacturer conversion. Neither
check replaces independent archive, identity, licensing, or source review.
The v2 contract was required before the first production source batch because
v1's closed source object could not validate these decisions. Candidate batch
01 has 10/10 accepted identities; source research is complete for `c41`-`c50`,
and accepted source-selection coverage is 10/10. The source and batch reviews
share the owner timestamp above. All ten entries retain
`acceptable_unspecified` dispositions and unresolved risks; in particular,
`c44` and `c45` retain both 2047 and 2048 energy identifiers without a
canonical energy choice. Nutrient amounts, aliases, household or default
portions, edible-material and formulation resolutions, nutrient-curation review,
and manifest population remain pending. Publication/import readiness, SQL or
migration generation, development or production database import, deployment,
and Supabase access are not approved. After this branch is merged, the next
logical stage is separately reviewed nutrient-amount curation for `c41`-`c50`,
not another source-acceptance step or manifest population. License and source
reviews are distinct. None of `c41`-`c50` is a canonical manifest food; the
manifest remains at 40 reviewed curation items with coverage 23/10/7 and
release NOT_READY.
