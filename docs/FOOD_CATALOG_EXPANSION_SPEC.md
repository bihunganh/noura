# Food Catalog Coverage Expansion Specification

## Prospective v2 amendment ? population activation pending owner

[FOOD_DATA_POLICY_V2.md](FOOD_DATA_POLICY_V2.md) versions the future draft strategy
as `food-data-v2.0`. This document's six-batch and exact-60 rules (Status,
Candidate allocation, Dependency and audit order steps 7?8) are explicitly
**proposed superseded for future population**, subject to owner activation and
approval of exact snapshot membership. Until then they continue blocking
population. Existing schemas, ten-candidate evidence closure, reserved IDs and
accepted ledgers remain unchanged; a partial draft is not a partial accepted
source-v2 batch.

The original allocations and history below remain traceable. IDs are never
reused; new replacements start at the next unused ID no earlier than c101 and
require supersession history plus full-catalog normalized AND semantic collision
audit. Approx. 100 foods and coverage targets guide selection rather than force
poor source matches. Atomicity remains mandatory for an approved snapshot.

Batch drafts receive separate integrity and A/B/C fit screening; B never becomes
A from USDA reputation. C is quarantined. Human exception review and owner
snapshot sign-off do not bypass lifecycle, licensing, nutrition, default-portion,
publication/import gates. A gram-only pilot or selectable B requires the
versioned next-contract proposal and owner decisions in the v2 policy; current
v1 schemas/validators are not relaxed. c41?c50 acceptance and 4C5 research below
are historical evidence, not fresh review or a manifest population authorization.

## Status and scope

This document is the owner-approved research contract for
`coverage-expansion-v1`. It defines the prospective coverage taxonomy, the
60-slot evidence plan, eligible source families, and evidence requirements for
future catalog research. It does not select a food, source record, nutrient
value, alias, portion, recipe, product, or manifest item.

The canonical manifest remains `4d3c-reviewed-v1` with 40 reviewed but
unpublished items and `catalog_status: curation`. Its existing coverage
assignments are grandfathered and are not reclassified by this specification.
No expansion record may enter the manifest until all six evidence batches and a
full-catalog collision audit pass, followed by a separately authorized atomic
population milestone.

## Governance target and executable readiness

The catalog keeps these governance targets:

| Coverage group | Existing | Target | Expansion slots |
|---|---:|---:|---:|
| `vietnamese` | 10 | 40 | 30 |
| `western` | 7 | 30 | 23 |
| `fitness_basic` | 23 | 30 | 7 |
| **Total** | **40** | **100** | **60** |

The validator reports deficits as `coverage.below_soft_target` warnings. They
are governance gates for this expansion, not executable release-blocking
warnings and not waivable exceptions. Catalog approval, publication, and import
readiness remain separate decisions.

## Prospective coverage taxonomy

Every future item belongs to exactly one coverage group. Assignment uses this
precedence:

1. A specifically identifiable Vietnamese or Western dish belongs to that
   cultural discovery group when independent evidence supports the identity.
2. Otherwise, a culturally neutral, stable, gram-loggable staple may belong to
   `fitness_basic` when its logging role is documented.
3. Localization, availability, translation, or use within a cuisine does not
   independently establish Vietnamese or Western classification.
4. A USDA English description does not independently establish cultural
   identity.
5. Full-catalog normalized-name and semantic-duplicate review is required. A
   batch-local comparison is insufficient.

### `vietnamese`

A recognizable Vietnamese dish, beverage, condiment, or ingredient whose
Vietnamese culinary and discovery identity is supported by a cultural identity,
culinary, or search-intent reference. Mixed dishes require exact eligible source
evidence or a versioned NOURA recipe.

### `western`

A recognizable Western dish or food with independently supported Western
culinary and discovery identity. Generic availability or an English name is not
enough.

### `fitness_basic`

A culturally neutral food with a stable identity and preparation basis that is
useful for repeatable gram-based logging. This is a discovery classification,
not a health claim, recommendation, or nutrient threshold. Supplements and whey
are excluded unless a later owner decision changes the policy.

## Candidate allocation

The initial allocation is immutable:

| Batch | Candidate identifiers | Required allocation |
|---|---|---|
| `batch_01` | `c41`-`c50` | 7 `fitness_basic`, then 3 `western` |
| `batch_02` | `c51`-`c60` | 10 `western` |
| `batch_03` | `c61`-`c70` | 10 `western` |
| `batch_04` | `c71`-`c80` | 10 `vietnamese` |
| `batch_05` | `c81`-`c90` | 10 `vietnamese` |
| `batch_06` | `c91`-`c100` | 10 `vietnamese` |

Specifically, `c41`-`c47` are `fitness_basic`, `c48`-`c70` are `western`, and
`c71`-`c100` are `vietnamese`. An allocated identifier is never reused, even
after rejection. Once `c41`-`c100` have been allocated, replacements use the
next unused identifier beginning at `c101` and retain an explicit reference to
the superseded allocation. Replacement group and batch remain subject to
independent review.

Proposed future manifest keys are `starter-v1-c41` onward. New item versions
begin at `"1"`. Research artifacts do not change the manifest or catalog
version. The proposed later population and review versions are
`4c-expansion-curation-v1` and `4c-expansion-reviewed-v1`; neither is approved by
this contract milestone.

## Evidence contracts

All evidence schemas under `data/food_catalog/research/expansion_v1` are closed:
unknown properties are rejected, required evidence is explicit, and bounded
formats are used for identifiers, versions, dates, hashes, URLs, decimal
strings, and JSON pointers.

Schema validity establishes only the structure of one document. The isolated
`ExpansionResearchContractValidator` receives explicit candidate, source,
optional recipe/label, schema, and Survey approval artifact bytes. It checks
cross-document identity, group, source family, review, dependency, and evidence
bindings. It does not read a repository path implicitly or verify the truth of
an external USDA archive or cultural reference. A `clear` collision decision
requires a full-catalog scope, evidence pointer, reviewer role, and UTC review
timestamp; accepted or rejected candidate review also requires recorded review
evidence.

### Candidate evidence

Each future candidate records its immutable allocation, proposed Vietnamese and
English identities, exactly one coverage group, objective rationale and
evidence, preparation and edible-basis requirements, dependency state,
full-catalog normalized-name and semantic-duplicate review, and independent
review state. Candidate evidence always records that nutrients, source
selection, aliases, portions, and manifest readiness are not approved by the
candidate contract itself.

### Source selection

The historical `source_selection.v1.schema.json` remains unchanged, but its
closed source object cannot express proposed-key binding, structured rejected
alternatives, nutrient-identifier presence, preparation/edible-basis
dispositions, unresolved risks, or source-selection review. All new expansion
source evidence therefore uses `source_selection.v2.schema.json`; v1 is not
silently reinterpreted. V2 requires an immutable document ID, batch ID,
explicit candidate document hash and review binding, exact proposed key,
selected and rejected source identities, and independent entry and batch
reviews. An empty rejected-alternative list or risk list needs an explicit
reviewed explanation. A selected source cannot also be a rejected alternative
for any candidate in the submitted batch.

For USDA records, v2 records presence and archive location of protein 1003,
fat 1004, carbohydrate 1005, and eligible energy 1008 and/or 2047/2048. It
does not store nutrient amounts or approve nutrient values. Required
preparation and edible material, relevant qualifiers, and blocking risks are
reviewed structurally. A license review cannot substitute for source-selection
review. Accepted selection is research-only: it does not approve the manifest,
publication, import, or release. Candidate batch 01 has 10/10 owner-accepted
identities and complete source research for `c41`-`c50`. All ten selected
sources and the batch review were accepted by `project_owner` at
`2026-10-11T17:40:00Z`; accepted source-selection coverage is 10/10. This
acceptance covers selected USDA record identity, archive/provenance evidence,
rejected alternatives, recorded preparation/edible-basis dispositions,
unresolved risks, and required nutrient-identifier presence, not nutrient
amounts or canonical energy selection. `c44` and `c45` still have both 2047
and 2048 evidence without a selected energy value. All ten source entries retain
`acceptable_unspecified`; aliases, portions, edible-material and formulation
resolution, nutrient-curation review, manifest population, SQL/migrations,
database import, deployment, and Supabase access remain unapproved. The
canonical 40-item manifest and its 23/10/7 coverage are unchanged; none of
`c41`-`c50` is in it, and release remains NOT_READY. After merge, a
separately reviewed nutrient-amount curation contract or batch is the next
logical stage, not further source acceptance or manifest population.

An `exact_match` preparation or edible-basis disposition additionally binds
each full assertion to a verbatim contiguous excerpt of the same selected FDC
record's `exact_description`, with selected ID and complete description copied
into a closed support object. Each included or excluded material needs separate
support. A generic word in the description cannot establish a different material
claim. The validator uses exact code-point comparison without normalization;
archive truth still requires independent review. Pending
`acceptable_unspecified` evidence needs no fabricated support and cannot assert
included or excluded selected-record materials.
The v2 validator does not accept a recipe or manufacturer-label selection
without a separately governed v2 binding to its dedicated evidence document;
those families remain blocked in this contract-only slice.

Eligible variants are:

- the already pinned USDA Foundation April 2026 archive;
- the already pinned USDA SR Legacy April 2018 archive;
- a separately owner-approved, immutable Survey/FNDDS release;
- an exact USDA Branded product whose brand and product identity are retained;
- a versioned NOURA recipe bound to recipe evidence; or
- an exact manufacturer product bound to label evidence.

Survey/FNDDS cannot be selected before its exact release, archive URL, filename,
byte count, SHA-256 digest, JSON root, retrieval date, licensing disposition,
and separate policy approval are recorded. The selection binds a repository-
relative approval artifact path and SHA-256 to a decision ID, release, approver
role, and UTC timestamp. The validator requires the caller to supply those
artifact bytes and checks the digest and approved content. Survey archive URLs
must name an immutable HTTPS ZIP under USDA's `fdc-datasets` path. USDA Branded
and manufacturer-label evidence
must never serve as a generic-food proxy. Open Food Facts, NIN, FAO, live USDA
API use, generic `other`, and AI-derived nutrition remain ineligible.

An accepted USDA Branded v2 source needs a closed `branded_exact_identity`
record, separate from preparation qualifiers and free-text rationale. Five
independently required dimensions—manufacturer, brand, product, formulation,
and market—must each cite a selected-record field and exact text. The
independent review and complete candidate, FDC record, brand/product fields,
and immutable archive identity must agree with the selection. A generic
candidate name cannot be promoted using a brand-specific record. A pinned
record's `exact_description` is authoritative for the asserted Branded product
identity: the assertion and its copied binding description must equal it
exactly, without normalization or an alternate-description exception. A pinned
record without formulation or market evidence cannot support acceptance;
pending research remains representable. This contract grants source research
acceptance only, never nutrient, manifest, import, or release approval.

For Survey/FNDDS, the archive filename is exactly
`FoodData_Central_survey_food_json_<release-token>.zip`. The release token is
one of `YYYY-MM-DD`, `YYYY-MM`, or `YYYY-YYYY`; calendar dates and year ranges
must be valid. The selected `release` and separately approved
`approved_release` are each exactly that ASCII identifier, with no label,
prefix, suffix, whitespace, or normalization. Both must equal the entire
filename token, not a substring. The URL
must be the canonical, unencoded
`https://fdc.nal.usda.gov/fdc-datasets/<archive-filename>` with no query,
fragment, user-info, or explicit port. The validator parses the URI and binds
the approval artifact's family, filename, URL, archive digest, release, decision,
role, and timestamp. Agreement on a moving name such as `latest.zip` remains
invalid. These rules do not approve any actual Survey/FNDDS release.

### Expansion nutrient-curation contract

Milestone 4C3 defines `expansion_nutrient_curation.v1.schema.json` for a
complete c41-c50 batch. It is not the starter 4D3a nutrient schema: expansion
entries must bind the accepted candidate ledger and source-selection v2 ledger
by raw-file SHA-256, exact identities/reviews, selected FDC record, archive,
license, and source nutrient-row identifiers. Each entry carries a closed
source-constraint snapshot and its canonical SHA-256, checked against the
separately submitted source ledger. The canonical serializer sorts object keys
recursively, retains array order, emits compact JSON, encodes UTF-8, and
prefixes the lowercase SHA-256 hex with `sha256:`. This digest never replaces
deep comparison or independent USDA amount review.

The seven accepted evidence ledgers each permit only their committed LF bytes
or the exact CRLF materialization of those bytes. Their logical IDs, actual
representations, and actual raw-byte SHA-256 digests are bound in the nutrient
document; the CLI reads bytes, not normalized text. Mixed line endings, BOM,
newline edits, reserialization, and a digest from another logical ledger fail.
The separately pinned schema files may normalize CRLF to LF for schema
identity; that normalization is never applied to evidence ledgers.

The 4D3a energy decision is explicitly applied to expansion without changing
its rule: sole 1008 or, for dual 2047/2048, selected 2048 with complete
unselected 2047 evidence. The 4/4/9 check is warning-only. Nutrient rows
preserve exact submitted JSON decimals, optional metadata presence, and zero
uncertainty. Pending nutrient review is valid; accepted nutrient review is a
separate gate and never upgrades an `acceptable_unspecified` source disposition
or unresolved risk. This contract commits no production amounts: candidate
and source reviews are 10/10 accepted, nutrient curation is 0/10, and
expansion manifest items are 0. A separately audited nutrient batch is next;
manifest population, SQL/import, deployment, and Supabase remain unauthorized.

### Recipe evidence

NOURA recipes use only `mass_weighted_no_retention`. Evidence pins every
ingredient catalog key, item version, nutrition digest, and gram weight, plus
the final edible yield, recipe version, calculation formula/evidence, and
version history. Nutrition is explicitly estimated and no cooking-retention
adjustment is claimed. A recipe cannot be finalized until every ingredient
dependency has been accepted.

### Manufacturer-label evidence

Label evidence identifies the exact manufacturer, brand, product, formulation,
product code, and market. It records serving grams, label declarations,
per-100-g conversion evidence, retrieval date, evidence hash, reuse decision,
and version history. Conversion uses exact decimal tokens, an output scale from
zero to four places, and the explicit `half_away_from_zero` rounding mode.
The reusable validator calculates each derived nutrient as label amount times
100 divided by serving grams and requires an exact token match at that scale;
there is no binary floating point tolerance. Supplements and whey products are
rejected by this expansion contract.

## Dependency and audit order

1. Allocate the candidate identifier without reuse.
2. Review identity, preparation, edible basis, and objective coverage evidence.
3. Select and independently review an eligible source variant.
4. Accept all ingredient dependencies before finalizing recipe evidence.
5. Review source values and nutrition in a separately authorized milestone.
6. Complete global canonical-name, alias, and semantic-duplicate review against
   all existing and proposed items.
7. Close all six evidence batches.
8. Populate all 60 items atomically in a separately authorized manifest slice.
9. Perform owner item review and lifecycle promotion in a later slice.

Aliases, portions, approval/publication, renderer or generated SQL, import,
Supabase activity, and Flutter integration remain separately authorized work.

## Acceptance boundary

The original 4C1 contract-only milestone was complete only when documentation
and schema contract tests agreed on the 30/23/7 totals, exact `c41`-`c100`
allocation, identifier non-reuse,
closed schemas, rejected impossible states, unchanged first 40 assignments, and
the absence of any approved candidate, source record, nutrition value, alias,
portion, recipe instance, product instance, or manifest item.
