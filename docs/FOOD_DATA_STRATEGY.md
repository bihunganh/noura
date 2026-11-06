# Food Data Strategy

## Version 2 draft strategy and policy precedence

`food-data-v2.0` is defined by [FOOD_DATA_POLICY_V2.md](FOOD_DATA_POLICY_V2.md),
including its clause-by-clause policy diff. Future draft work uses archive-pinned
bulk extraction, automated checks and exception-first human review. Source
integrity is separate from A/B/C identity fit; no automatic review promotion
exists. The approximately 100-item target is selective and demand-informed,
not a quota. See [priority hypotheses](FOOD_DATA_PRIORITY_V2.md).

The old six-batch / exact-60 population prerequisite is **proposed superseded,
activation pending owner**, not silently canceled. Atomic approved snapshots,
source eligibility, full-catalog collision review and lifecycle gates remain.
All default-portion clauses below remain binding for publication until owner
approves a tested versioned gram-only contract. B needs explicit owner-approved
limits and visible estimate labeling under a future contract; v1 is unchanged.
Earlier workflow steps below remain provenance/release obligations, while their
manual preparation order is superseded for intermediate drafts only. Historical
starter and c41?c50 reviews remain unchanged and do not approve v2 publication.

## Status

This policy defines source eligibility, provenance, review, naming, and licensing
gates. The 4B1 migration creates empty catalog tables and stored normalization
columns, but adds no catalog row, production API integration, or credential.
The 4C LOCAL SAFE foundation keeps the versioned Git manifest as the authoritative
curation/audit record. Category, reviewer role, curator note, and mixed-dish
rationale stay in that manifest; the database receives only existing 4B1
operational fields unless a later runtime contract approves a forward migration.

## MVP catalog target

The initial catalog is approximately 100 records:

- about 40 Vietnamese foods, ingredients, and familiar mixed dishes;
- about 30 common Western foods and dishes;
- about 30 fitness-oriented staples and basic ingredients.

The split is a curation target rather than a claim of completeness or a rigid
quota. Final counts may vary when duplicates are removed or a candidate lacks an
eligible source. Schema/security work in 4B is not blocked by the exact list.
Before 4C seed/import, NOURA must create and review a complete catalog manifest.
Every published record needs a useful default portion, grams entry, aliases
where justified, and source/review metadata.

### Coverage expansion contract

Milestone 4C1 retains 40/30/30 as governance targets while preserving the
current 40 assignments. The objective taxonomy applies prospectively: a
specifically identifiable Vietnamese or Western dish requires independent
cultural evidence; otherwise a culturally neutral, stable, gram-loggable staple
may qualify as `fitness_basic`. Translation, localization, availability, use in
a cuisine, or an English USDA description is not sufficient cultural evidence.
Every item has exactly one coverage group, and normalized-name plus semantic-
duplicate review covers the full catalog.

The 60-slot `coverage-expansion-v1` research plan reserves 30 Vietnamese, 23
Western, and 7 fitness/basic candidates across six ten-item batches. Candidate
identifiers begin at `c41`, are never reused, and use `c101` or later for
replacements after the initial allocation. Research evidence does not approve a
food or change the canonical manifest. The exact taxonomy, allocation, source
variants, versioning, dependency order, and later atomic population gate are
defined in `FOOD_CATALOG_EXPANSION_SPEC.md`.

The isolated validator preserves the original numeric lexemes, rejects exponent
notation and database-incompatible scale, and applies NFC plus the exact pinned
PostgreSQL 17 `unaccent.rules` contract for identity checks. It never rewrites
manifest text. Unproven Unicode identity behavior blocks release.

Each manifest item must include:

- a stable internal slug/key and canonical display name;
- category, aliases, and preparation state;
- nutrition per 100 g and a default portion;
- source type, reference, and version;
- license/usage note, estimated flag, and review status;
- curator rationale for a mixed dish.
- structured evidence locator/digest, source-specific identity, publication and
  retrieval chronology, and an explicit role-based license-review decision;
- for recipes, final edible yield, the single approved
  `mass_weighted_no_retention` method, and pinned ingredient item versions and
  nutrition digests.

## Source hierarchy

### 1. NOURA-curated catalog

NOURA owns the final product record and review decision, not necessarily the
underlying measurement. Each record identifies the underlying reference and
whether values are analytical, label-derived, recipe-derived, or estimated.

Publicly viewable data is not automatically licensed for redistribution. NOURA
must not copy, scrape, or bulk-ingest nutrition values from the Vietnam National
Institute of Nutrition (NIN) or FAO INFOODS without explicit reuse permission
that covers the intended use. They may be candidate or cross-check references,
but are not currently approved ingested sources. Catalog provenance must never
attribute a value to NIN/FAO unless that value is actually permitted for use.

Vietnamese mixed dishes in the MVP use a versioned NOURA reference recipe. Each
recipe records reproducible ingredients and weights, derives nutrition from
eligible ingredient records (preferably USDA FoodData Central CC0 records or a
verified manufacturer label), and preserves recipe version and estimated flags.
Regional and household variation is presented as an estimate. AI cannot create
or invent calories/macros, and copyrighted recipe expression or instructions
must not be copied verbatim. This is a product/data policy, not legal advice.

Mixed-dish records store a recipe/portion version and an `estimated` flag. A
regional name such as `Phở bò` remains canonical; English and unaccented terms
are aliases, not replacements or automatic translations.

### 2. USDA FoodData Central

USDA FoodData Central is preferred for generic ingredients, minimally processed
foods, and suitable Western records. Its official API documentation states that
FDC data is public domain under CC0 and requests source attribution. FDC exposes
distinct Foundation, FNDDS, Branded, and legacy data types with different
origins and update schedules, so NOURA must preserve the FDC ID, data type,
publication/release date, and retrieval date rather than treating all records as
equivalent.

For coverage expansion, the pinned Foundation April 2026 and SR Legacy April
2018 archives remain eligible. Survey/FNDDS requires a separately approved exact
release, archive, digest, licensing, and policy contract before selection. USDA
Branded may represent only an exact retained branded product, never a generic
proxy. Manufacturer labels similarly bind an exact product, formulation, and
market. Supplements and whey are excluded from this expansion unless separately
approved.

Milestone 4A performs no API calls. Any future runtime ingestion or refresh runs
server-side with caching and rate-limit handling. The data.gov API key is private
operational configuration and must never enter Flutter, a web bundle, logs, or
repository files.

Suggested UI attribution: `Source: USDA FoodData Central`, with the stored FDC
identifier/version available in details.

### 3. Open Food Facts - deferred candidate

Open Food Facts is reserved for a later barcode/packaged-food evaluation. It is
not a Milestone 4 search-as-you-type backend and is not copied into the curated
catalog yet.

Official Open Food Facts documentation states that the database is licensed
under ODbL, individual contents under the Database Contents License, and product
images under CC BY-SA; it also warns that community data may be inaccurate,
incomplete, or unreliable. Before use, NOURA needs a documented legal/technical
review covering attribution, share-alike obligations, database combination,
image rights, cache/redistribution behavior, and correction provenance.

### 4. AI - never nutrition authority

AI may later propose visible foods and portions. It cannot invent authoritative
calories/macros or publish catalog rows. A user must confirm the match and amount,
and the final snapshot must map to a reviewed catalog food or validated private
food with provenance. Hidden oils, sauces, ingredients, and portion assumptions
remain explicit uncertainty.

## Required provenance fields

Every catalog record must carry:

- `source_type`: exactly one of `usda_fdc`, `noura_recipe`, or
  `manufacturer_label` for the MVP;
- `source_reference`: stable FDC ID, publication/table citation, label reference,
  or internal recipe identifier;
- `source_version` and/or publication date;
- retrieval date where external data can change;
- review status: `draft`, `reviewed`, `published`, `retired`;
- review date and reviewer role;
- calculation/recipe version for derived dishes;
- license/usage note and required attribution;
- estimated flags for nutrients and portions;
- free-text curator note for assumptions, without personal data.

`noura_recipe` requires a non-null recipe version, and other source types must
leave `recipe_version` null. USDA FDC requires attribution and retrieval time;
publication date remains optional where the record/release has no suitable date.
NIN, FAO, Open Food Facts, AI, `unknown`, and generic `other` are not permitted
catalog source types. A catalog portion may inherit its provenance from the
parent food/recipe; otherwise its source reference and version must both be set.

Source metadata is immutable for a published version. Material nutrition or
recipe changes create a new version; existing diary snapshots remain unchanged.

## Curation workflow

1. Select a candidate from the reviewed 4C manifest and record its category.
2. Confirm source eligibility and record license/attribution requirements.
3. Normalize energy and the three macros to edible 100-g basis without
   intermediate rounding.
4. Record the preparation state: raw/cooked, drained, recipe variant, brand, or
   other material qualifier.
5. Add canonical display name and reviewed English, Vietnamese, unaccented, and
   common-name aliases as applicable.
6. Add grams and reviewed common portions; mark mixed-dish portions estimated.
7. Run numeric, duplicate, alias-collision, portion, and macro-energy plausibility
   checks. A plausibility check is a review signal, not an automatic correction.
8. Complete human review before publishing. Draft rows are not client-visible.
9. Retire rather than destructively replace published records; version material
   corrections and document the reason.

## Naming and search policy

- Store Unicode canonical and alias text unchanged for display.
- Store a deterministic lowercase, accent-stripped, whitespace-normalized search
  form separately. Normalization must be tested with Vietnamese `đ`/`Đ` as well
  as combining and precomposed diacritics.
- Aliases identify the language/locale and kind (`translation`, `unaccented`,
  `common`, or `brand`). They do not imply nutrition equivalence across recipes.
- Search can match an alias, but results always show the canonical food name and
  source/type to prevent a translated alias from masquerading as a separate food.

The applied and verified 4B1 migration requests the trusted `unaccent` extension
in the
`extensions` schema and creates a `STABLE`, client-inaccessible helper plus
trusted triggers that maintain stored normalized columns. It explicitly handles
`đ`/`Đ`, NFC normalization, lowercasing, trim, and repeated whitespace. Static
tests pin this composition and the required Vietnamese fixtures, but extension
availability and actual precomposed/combining behavior require PostgreSQL runtime
verification evidence is retained with 4B. Future preflight must continue to
confirm the `extensions` schema,
that `unaccent` is available/installable there, and that an existing extension in
another schema does not break the qualified helper call. No `pg_trgm` dependency
is added for the MVP catalog. Current prefix/substring expressions are accepted
for approximately 100 catalog foods and bounded representative private-food
data, even though B-tree indexes do not efficiently serve every substring.
The approved 4B2a runtime plan captures representative warm and cold-ish
`EXPLAIN (ANALYZE, BUFFERS)` evidence; trigram/full-text redesign is deferred
until measured performance warrants it.

## Portion policy

- Per-100-g nutrition and direct grams are always available.
- Common portions use a label, finite positive gram equivalent, default flag,
  estimated flag, source/review version, and deterministic sort order.
- Only one active default portion exists per food.
- Generic labels include bowl, serving, piece, slice, cup, tablespoon, teaspoon,
  scoop, and egg only where their reviewed gram weight is meaningful.
- A label without a defensible gram equivalent is not published.
- Mixed-dish and variable household measures display `Estimated serving`.

## Quality and release evidence

Before the catalog is accepted, report:

- exact item counts by Vietnamese, Western, and fitness/basic category;
- percentage with reviewed aliases and default portions;
- source-type/version distribution and missing provenance count;
- duplicate canonical/alias collision review;
- finite/range validation and macro-energy plausibility exceptions;
- search fixtures for accented, unaccented, English, Vietnamese, and common names;
- reviewer sign-off and unresolved licensing exceptions.

No record with unknown reuse rights, missing required provenance, invalid
nutrition, or unresolved identity ambiguity can be `published`.

## Official references

- [USDA FoodData Central API Guide](https://fdc.nal.usda.gov/api-guide/)
- [USDA FoodData Central data-type documentation](https://fdc.nal.usda.gov/data-documentation/)
- [USDA FoodData Central downloadable releases](https://fdc.nal.usda.gov/download-datasets/)
- [Vietnam National Institute of Nutrition food lookup](https://viendinhduong.vn/vi/cong-cu-va-tien-ich/gia-tri-dinh-duong-thuc-pham)
- [FAO INFOODS: Vietnam food-composition tables](https://www.fao.org/infoods/infoods/tables-and-databases/vietnam/en/)
- [Open Food Facts licensing documentation](https://openfoodfacts.github.io/documentation/docs/Product-Opener/api/tutorials/license-be-on-the-legal-side/)
- [Open Food Facts API introduction and data-quality notice](https://openfoodfacts.github.io/openfoodfacts-server/api/)
- [PostgreSQL `unaccent`](https://www.postgresql.org/docs/current/unaccent.html)
