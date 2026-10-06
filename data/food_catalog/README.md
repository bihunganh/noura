# NOURA food catalog manifest

`manifest.v1.json` is the authoritative, versioned curation and audit record for
Milestone 4C. Milestone 4D3c atomically populated it with 40 production
curation items. The owner-approved manifest-item review advances all 40 items
to `reviewed` in catalog version `4d3c-reviewed-v1` while catalog status remains
`curation`. The items are not published, and the catalog is not approved,
import-ready, or release-ready.

The closed USDA nutrient-curation contract under `research/starter_v1` now
contains 40/40 reviewed and accepted records bound to 40/40 source selections.
The manifest directly transcribes those selected per-100-g tokens, retains
archive provenance and the reviewed CC0/public-domain decision, and keeps
nutrient-evidence review separate from the now-complete 40/40 manifest-item
review.

The natural Vietnamese display names keep material source qualifiers in
`preparation_state` and deterministic curator notes. Coverage groups are
discovery labels, not origin claims; counts are fitness/basic 23, Vietnamese
10, and Western 7 against unchanged 30/40/30 soft targets. Aliases and
household/default portions are empty and unavailable, but direct gram logging
is technically supported by the backend contract. Production validation is
structurally valid with exactly
three `coverage.below_soft_target` warnings and `releaseReady == false`.
There is no renderer, generated SQL, seed/import, Supabase contact or
deployment, publication, or Flutter food repository, RPC adapter, state, or
UI. No catalog import or remote verification occurred in this milestone.

Lifecycle states are intentionally separate. Reviewed nutrient evidence can
support a reviewed manifest item without publishing it. Publication is a later
item lifecycle decision; `import_ready` is a later catalog decision; an
authorized and verified development database import is a separate operational
state; and production release requires its own authorization. None is implied
by this review.

The contract is defined by `manifest.v1.schema.json` and enforced more strictly
by the isolated package command
`cd tools/food_catalog && dart run bin/validate_food_catalog.dart`. The validator is fail-closed:
unknown fields and malformed values are blocking errors. Coverage shortfalls and
macro-energy plausibility findings are warnings requiring review, not automatic
data corrections.

`STRUCTURE VALID` and `RELEASE READY` are separate decisions. Foundation and
curation manifests may be structurally valid while always remaining not ready.
Approved/import-ready manifests require completed lifecycle/source/license
evidence and no unwaived release-blocking finding. Only macro-energy
plausibility warnings are waivable, using an exact code/path, rationale,
reviewer role, UTC review timestamp, and catalog-version binding. Schema,
normalization, database, decimal, provenance, recipe, and sensitive-data errors
are never waivable. A future renderer must require `releaseReady == true`.

Catalog items must keep stable `catalog_key` values and Unicode display text.
The manifest retains category, reviewer role, curator note, recipe definitions,
and mixed-dish rationale as audit metadata. A future renderer may emit only the
operational fields already accepted by the applied 4B1 schema. This phase has no
renderer and creates no SQL or database migration.

JSON Schema Draft 2020-12 performs structural validation, including required
fields, types, enums, bounds, patterns, references, and closed object shapes.
The Dart layer performs cross-field and database semantics: exact source
chronology, fixed-decimal compatibility, normalization/collisions, lifecycle,
waivers, recipe calculation and graph integrity, and privacy checks. Schema
keywords are allow-listed so a misspelled unsupported keyword fails closed.

Numbers use plain JSON decimal notation only; exponent notation and negative
zero are forbidden. Values destined for PostgreSQL `numeric(...,4)` may contain
at most four fractional digits and are never silently rounded. Recipe
calculations use exact integer/rational arithmetic and PostgreSQL-compatible
half-away-from-zero rounding only for the calculated four-decimal comparison.

Identity normalization uses Unicode 17 NFC plus the vendored PostgreSQL 17
`unaccent.rules` pinned in `tools/food_catalog/vendor/postgresql/PROVENANCE.md`,
then explicit D-stroke handling, lowercase, ASCII-space collapse, and trim in
the same order as 4B1. Control characters and non-ASCII whitespace are rejected.
Remaining non-ASCII output blocks release because lower/collation parity is not
proven. Manifest text is never rewritten automatically.

Test fixtures belong under `tools/food_catalog/test/fixtures`, must have a
`fixture_id` beginning with `TEST_ONLY`, and are accepted only with the explicit
`--allow-test-fixtures` option. Production validation rejects them.

Never store user UUIDs, emails, credentials, JWTs, API keys, Supabase project
hosts, or protected raw source payloads in a manifest or evidence reference.
The local scanner is defense-in-depth only: it checks common field-name,
JWT/email/project-host and URL-parameter patterns, but cannot prove detection of
every split, encoded, or novel secret. External repository secret scanning
remains mandatory. Diagnostics contain only severity, code, and a safe
path/index; they never echo submitted values.
