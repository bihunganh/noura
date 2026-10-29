# Food logging development: gate audit (2026-10-29)

Baseline: strategy-v2 checkpoint `85e1565`, parent `83eee3c`. Initial branch,
HEAD, 17-file checkpoint diff and clean index/worktree verified. New branch
`feat/food-logging-vertical-slice-dev` starts at that exact commit. All 23 raw
baseline JSON files match byte counts/SHA-256. Forty manifest items remain
reviewed/unpublished; c41-c50 are evidence only, and c51-c60 sources unaccepted.

This audit precedes food UI work. References below refer to checkpoint line
numbers unless stated otherwise. No schema, validator or lifecycle is changed.

| Class | Finding and exact reference | Effect now / owner decision |
|---|---|---|
| Blocks development catalog import | `data/food_catalog/manifest.v1.json:4` is `catalog_status: curation`; `tools/food_catalog/lib/src/food_catalog_validator.dart:313` requires structural validity AND approved/import_ready status AND no unwaived blocking warnings | Current NOT_READY is caused by lifecycle status, not the three soft coverage warnings. Structural validity alone grants no import permission |
| Blocks development catalog import | Validator `:279` requires all items published for import_ready; schema `data/food_catalog/manifest.v1.schema.json:18` and `:329` define separate catalog and review enums; current items are reviewed, not published | Owner must separately authorize exact snapshot, item publication and import-ready promotion. This task does none |
| Blocks development catalog import | `docs/FOOD_DATA_POLICY_V2.md:154` requires complete accepted snapshot evidence, collision clearance, aliases/portions or activated v2 policy, lifecycle, reviewed renderer/artifact and environment authorization | No renderer/import artifact or environment permission exists in this task; offline A/B fixtures do not satisfy or bypass these gates |
| Blocks publication and therefore current-policy development import too | `docs/FOOD_DATA_STRATEGY.md:44` requires useful default portions for published records; v2 `:14` explicitly retains this gate; validator `:1346` enforces one active default only IF default_portion_applicable is true | Structural support for false in curation is not a gram-only publication waiver. Owner must approve a versioned gram-only contract or evidenced defaults before C |
| Blocks expansion population, not independent A/B fixture work | V2 `:12` and `:143` propose replacing six-batch/exact-60 prerequisites, with owner activation still pending; expansion spec `:39` retains old gate | No expansion population or implicit policy cancellation. Owner must decide pilot membership and activation before a changed population path |
| Blocks release if encountered | Validator `:2397` names macro-energy plausibility and unproven Unicode as release-blocking warnings; `:2402` permits only the specified macro warning waiver | No blanket warning waiver. Owner audit plus exact permitted waiver if needed; Unicode findings cannot be casually waived |
| Nonblocking executable warning | Validator `:257` emits coverage.below_soft_target; it is absent from the blocking warning set at `:2397` | Current 23/10/7 vs 30/40/30 produces three warnings, not structural errors and not the direct cause of NOT_READY. Owner still reviews pilot coverage policy |
| Additional production-only gates | V2 `:163` requires production contract/UI, visible B estimates if approved, search/logging/snapshot/performance/security verification, accepted dev evidence, production owner authorization and recovery plan | These add to C; they do not grant an exception to development import prerequisites. There is no production-only exemption for unpublished catalog data |
| Owner approval for next schema/policy | V2 `:119` and `:133` describe manifest.v2-proposal.1, B limits/labels, gram-only mode, tested schema and runtime compatibility | No B selection or v1 weakening. Gram-only fixture A/B is an isolated development interaction, not manifest/import policy approval |
| Owner approval for B storage | `docs/ARCHITECTURE.md:11` is web-first; no existing local diary storage interface. pubspec.lock pins shared_preferences 2.5.5 as transitive, not a direct dependency | Requested approval before any dependency/security choice: add direct exact 2.5.5 without upgrade; owner-partitioned development storage, plaintext same-origin browser limits, no credentials/sync/multi-tab promises. A can proceed independently |

The current command outcome remains STRUCTURE VALID / RELEASE NOT_READY. A
renderer must require release readiness (`docs/DECISIONS.md:45`), and current
policy also requires published/import-ready lifecycle for development import.
Changing only status to approved might satisfy that boolean in v1, but would
not satisfy publication/import policy. This distinction must not become a
renderer/import loophole.

## A/B scope and precedence

Use a development-only fixture subset of the historical forty, including raw
and roasted chicken breast. Keep reviewed names, preparation, nutrition tokens,
digest and provenance. The normal `lib/main.dart` and production assets never
load it. A separate guarded development entrypoint initializes no Supabase.

The task's explicit snapshot instruction governs development gram-only edits:
editing grams retains the saved basis, name, source and version. This differs
from the backend update RPC's current-source refresh (`FOOD_LOGGING_SPEC.md:100`
and `:207`, plus `DECISIONS.md:60`); a future backend adapter must resolve that contract difference
explicitly rather than silently refresh old nutrition. Local audit timestamps
are device clock values, not server audit evidence.

Quantity input accepts plain decimals with at most four fractional places,
strictly >0 and <=5000 g. The backend rounds accepted quantity to four places
(`supabase/migrations/20260901000100_create_food_log_mutation_rpcs.sql:408`)
and final nutrient snapshots to four places (`:654`). This development UI
rejects excess precision before calculation, computes the product exactly and
rounds once at final snapshot storage, matching the backend's numeric scale.
It never creates energy by 4/4/9 or changes source nutrient values.

## C decision preparation (after A/B)

Owner chooses exact pilot members and coverage disposition, confirms existing
source/identity/license/collision evidence, resolves default-portion versus
versioned gram-only policy and any representative B scope, then separately
authorizes publication/import-ready lifecycle and a reviewed deterministic
renderer/import plan. Planned DB checks: exact member counts and IDs, source/
version/nutrient digests, per-100-g values, portion/alias references, published
visibility, owner RLS and write denial, RPC snapshot/idempotency/isolation and
rollback/replay evidence. No DB checks are executed here.

Replace the injected CatalogReader with a backend reader only after C is
authorized and verified; retain domain calculation and UI contracts. Resolve
the old-log gram-edit snapshot-basis mismatch before connecting update RPCs.
Switch diary adapters with an explicit local-to-backend history policy; no
automatic upload or merge. A, B, C and production release E remain separate.
