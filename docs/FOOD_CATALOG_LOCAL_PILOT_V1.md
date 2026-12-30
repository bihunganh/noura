# Local catalog pilot v1 (2026-11-07)

Contract: `local-catalog-pilot.v1`. Owner explicitly approved local debug
consumption of exactly `starter-v1-c01` through `starter-v1-c40` from the
unchanged `manifest.v1.json`, catalog version `4d3c-reviewed-v1`. The reference
manifest LF SHA-256 is
`ff1d5dd2e9170532a4246e6808bd6895a1fd1d0a99f35765a92a1e8b817f7943`.
This narrow authorization supersedes the earlier pending local-pilot decision;
it does not activate expansion population, publication or import policy.

## Executable boundary

`main_food_dev.dart` remains fail-closed outside debug. Its Android branch uses
`LocalCatalogPilot` and the accepted SQLite adapter, database
`noura_food_development.v1.db`, and owner `offline-development-profile-v1`.
The adapter also rejects non-debug use. The non-Android six-fixture memory
prototype A remains historical and unchanged. Normal `main.dart` never imports
the pilot; the projection is Dart development source, not a Flutter asset or a
production catalog. No dependency or SQLite schema/snapshot version changes.

`tool/render_local_catalog_pilot.py` reads the pinned manifest and emits only
the debug Dart projection to stdout. It is not a SQL/import renderer. Membership,
version and manifest pin are closed. The checked-in projection preserves exact
names, preparation, item/catalog versions, digest, complete source object,
decimal nutrition lexemes, and original curator note. Tests compare all 40
records to the original manifest and verify deterministic regeneration. A new
snapshot needs a separately versioned owner-approved contract, not silent data
refresh. No evidence, manifest, aliases, portions or review state is changed.

Runtime validates the complete projection atomically: exactly the c01-c40 ID
set, no duplicate/unknown/missing IDs, catalog version `4d3c-reviewed-v1`, item
version `1`, nonempty curator notes, and existing FoodBasis validation for each
record. Reference hashing and byte-for-byte re-render verification run in the
generator/tests; runtime consumes the bundled Dart constant, not a caller file.

The Android host catches both projection-loader and decode/validation failures.
It keeps the independent SQLite diary open, shows a catalog error and disables
new logs; historical viewing, date navigation, gram edits and deletion retain
their saved snapshots. Retry rebuilds the whole catalog without reopening,
clearing, migrating or otherwise repairing storage. No partial catalog or empty
success fallback is published. The injected loader is a local debug test seam.

Search is bounded local name/preparation matching, with Vietnamese accent
folding inherited from the prototype. It creates no aliases and promises no
backend ranking equivalence. Raw/cooked identities remain separate records;
substring matching is not a preparation classification or conversion. Search
does not query provenance text. c41-c50 evidence is not pilot membership;
c51-c60 is not newly approved.

## Quantity, disclosure and history

New selections show original name/preparation, reviewed/unpublished state,
curation/NOT_READY notice, original curator note, source reference and
item/catalog versions. Expand source details for the complete original
provenance, including dataset release, attribution, license and evidence.
Qualifiers are copied verbatim; no new exact/estimated fit label is assigned.
Source identity and scope do not establish raw/cooked equivalence, yield or
edible trim. There is no conversion between those states.

New pilot quantities start blank and require explicit grams: >0 and <=5000,
at most four decimals. Per 100 g is the source calculation basis, not an
approved/default serving or portion. Existing deterministic fixed-decimal
calculation and rounding apply. No household serving inference is introduced.

Every diary entry still saves its complete `FoodBasis` snapshot. Opening,
totalling and gram edits use that saved name/source/version/digest/nutrition,
never a live catalog replacement. Current qualifier/provenance presentation
callbacks are only for new selections; old edits show their saved provenance
and basis. The display-only curator note is not retroactively added to old
snapshots. No app-data clearing, history migration, automatic upload or merge.

SQLite remains local plaintext, one fixed offline development profile, no real
authentication or sync. This does not establish multi-account security. Keep
the accepted Android application/database identity and storage failure behavior.

## Gates retained

The manifest remains 40 reviewed/unpublished items, `curation`,
`RELEASE NOT_READY`. Structural validation and its three soft coverage warnings
remain visible. The publication/default-portion/import-ready requirements of
FOOD_DATA_POLICY_V2 and the validator are unchanged. This contract permits
gram-only **local debug consumption**, not a gram-only publication waiver.

C-import (including any development database), SQL/migration execution,
Supabase access and E production release require separate owner authorization
and their existing contracts/tests. No backend adapter is connected. Before
one is proposed, reconcile the conflicting applied-state descriptions in
`supabase/README.md` and `docs/BACKEND_SCHEMA.md`, and reconcile the backend
update RPC's current-source refresh with local saved-basis gram edits. Do not
infer remote state or silently refresh historical snapshots.

## Acceptance

- Exact 40-record projection/provenance/qualifier/nutrient binding and
  deterministic generation from the pinned unchanged manifest.
- Accent-insensitive search with raw/cooked identity retained, no c41+ or
  provenance-only matches; empty/error handling retained.
- Pilot UI: blank grams cannot save, explicit grams save correct totals,
  qualifier/provenance display, historical edits cannot query the new catalog.
  Separate real-file SQLite tests persist/reopen all 40 pilot items plus an
  existing historical snapshot and retain old basis on gram edits. These are
  component tests, not an Android device end-to-end run.
- Production Android widget/adapter path with controlled loader failure,
  malformed JSON, missing/duplicate/unknown IDs, wrong catalog/item versions,
  and a malformed final record: every failure blocks new logs, keeps historical
  edits usable, and can retry with valid bundled data without reopening SQLite.
  The widget regression uses a real temporary SQLite file and verifies reopen
  after logging with the recovered catalog. This is still host automation,
  not manual Android/device acceptance.
- Existing profile isolation, snapshot, storage failure and normal-entrypoint
  import-isolation regressions remain required.
- Repository format/analyze/full Flutter tests/normal Web build gates. These
  tests are not a new Android device acceptance or production approval; no AVD
  operation is authorized for this task.
