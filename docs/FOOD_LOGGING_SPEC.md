# Food Logging Product and Data Specification

## Status and scope

This began as the Milestone 4A design contract. Milestone 4B1 now has one
applied and verified forward-only schema migration implementing the tables,
constraints, indexes, normalization foundation, read grants, and SELECT RLS
described here. Applied and verified 4B2a/4B2b migrations implement authenticated
food search, owner-scoped custom-food lifecycle, and food-log mutation RPCs.
Their reviewed runtime and cleanup scopes passed. No Flutter food UI or catalog
import is implemented; Flutter consumption remains Milestone 4D.

Milestone 4 covers curated food search, portions, user-created foods, logging,
meal grouping, daily totals, and diary history. AI recognition, barcode scans,
recipes, restaurants, activity-calorie adjustment, workouts, micronutrient
recommendations, social features, and production food APIs remain out of scope.

## Diary and meal policy

- `diary_date` is an explicit user-local calendar date and is the authoritative
  grouping key. It is not re-derived later when the user's timezone changes.
- The approved MVP creation/move window is local today through the previous 365
  local dates. The UI rejects future diary dates because entries represent
  consumed food, not meal plans. Bulk historical import is not part of the MVP.
- The window limits new entries and date moves, not retention. An accepted entry
  remains visible after it ages beyond 365 days and its content may be corrected
  at its existing `diary_date`; it cannot be moved to a date outside the current
  creation/move window.
- Each entry has a server-generated `logged_at` (`timestamptz`). Optional
  `consumed_time` is a user-entered local wall-clock time for `diary_date`, with
  proposed PostgreSQL type `time without time zone`. It does not infer a meal
  number, is not inferred from `logged_at`, and is not converted if the user's
  timezone later changes. `created_at` and `updated_at` remain server-controlled.
- Every date projects Meal 1, Meal 2, Meal 3, and Snack even when empty. Empty
  slots are UI state and never database rows.
- Users may add Meal 4 through Meal 8. Custom labels and persistent default meal
  counts are deferred.

NOURA does not yet persist a verified IANA timezone. The client therefore owns
the exact local 365-day product check. The proposed database/RPC check uses the
UTC safety envelope `current_date - 366` through `current_date + 1`, inclusive,
only to avoid false rejection near timezone boundaries. This one-day expansion
does not replace or weaken the UI policy and does not claim that the database
knows the user's exact local today. Persisted IANA timezone and exact server-side
local-date enforcement are deferred.

The proposed invariant is accepted:

- `meal_kind` is exactly `meal` or `snack`.
- `meal` requires `meal_number` from 1 through 8.
- `snack` requires a null `meal_number`.
- Many entries may share the same date and meal number; Snack is also a
  multi-entry group.

This model is neutral about breakfast, lunch, and dinner. NOURA must never infer
that Meal 1 is breakfast.

## Chosen food model

NOURA will use separate catalog and user-food tables. A single table with a
nullable owner was rejected because it mixes curator and user trust levels,
requires more complex RLS predicates, and makes accidental publication of a
private food easier. Separate tables duplicate a small amount of structure but
make ownership, grants, provenance, moderation, and UI labeling explicit.

### 4B1 schema entities (applied and verified)

| Entity | Proposed fields and rules |
|---|---|
| `catalog_foods` | System UUID; canonical display name; optional brand; per-100-g calories, carbohydrate, protein, and fat; source type/reference/version/date; review status; estimated mixed-dish flag; active/retired state; server audit fields. Source type is exactly USDA FDC, NOURA recipe, or manufacturer label; recipe versions are exclusive to NOURA recipes, and USDA requires attribution/retrieval time. Authenticated read-only. |
| `catalog_food_aliases` | Catalog food FK; alias text; language/locale; normalized search text; alias type. Curator-controlled and unique within a food after normalization. |
| `catalog_food_portions` | Catalog food FK; label; gram equivalent; default flag; estimated flag; sort order; optional complete source reference/version pair. At most one active default per food. |
| `user_foods` | UUID; immutable owner; display name; optional brand; canonical per-100-g nutrients; original declaration basis (`per_100g` or `serving`); optional declared serving label/grams; archived state; server audit fields. Never shown as verified catalog data. |
| `user_food_aliases` | Owner-derived through user food; optional private aliases and normalized search text. |
| `user_food_portions` | Owner-derived through user food; private portion labels/gram equivalents/default flag. |
| `food_log_entries` | UUID; immutable owner; `diary_date`; meal kind/number; optional `consumed_time`; exactly one catalog-food or user-food reference at creation; selected portion context; quantity grams; immutable nutrition/name/provenance snapshot; optimistic version and server audit fields. Idempotency keys live in the server-only receipt ledger. |
| `food_mutation_receipts` | Owner plus UUID idempotency key, operation, canonical request payload, optional result ID/version, and server creation time. Payload must be a JSON object no larger than 16 KiB and contain no credentials. Server-only/default-deny; 4B2 owns replay behavior and retention remains future operations work. |

Catalog and user foods use grams as the canonical basis. A user may declare a
food per serving, but the trusted write boundary validates the serving grams and
normalizes it to per-100-g values while preserving the original declaration for
explanation and editing.

Food records are retired or archived instead of hard-deleted while referenced
by diary history. Account deletion remains a controlled backend operation that
removes food logs before private user foods and leaves shared catalog data
untouched.

## Immutable nutrition snapshot

Every log entry stores the values used at confirmation time:

- food display name and source kind;
- source identifier plus source/review version, always present;
- selected portion label, portion grams, and whether it was estimated;
- consumed grams;
- per-100-g calories, carbohydrate, protein, and fat used by the calculation;
- calculated calories, carbohydrate, protein, and fat for the entry.

The snapshot is mandatory. Catalog corrections, retirement, alias changes, and
user-food edits must not rewrite diary history. Editing an entry creates a new
validated snapshot from the then-selected food and quantity. Daily totals sum
the stored entry snapshots and never recalculate from the current catalog.
Catalog logs copy the catalog provenance contract. User-food logs use the stable
user-food UUID and version as text. The trusted 4B2 RPC derives both fields from
the selected source and does not accept arbitrary client-supplied snapshots.

## Calculation and validation policy

For each nutrient value `n` stored per 100 g:

```text
quantityFactor = consumedGrams / 100
loggedNutrient = nutrientPer100g * quantityFactor
```

- No intermediate rounding is allowed.
- Proposed storage precision is fixed decimal with at least four fractional
  digits for per-100-g nutrients and entry snapshots.
- Calories may display as a rounded integer and macros as one decimal place;
  display rounding never changes persisted totals.
- Quantity must be finite, greater than 0 g, and no more than 5,000 g per entry.
- Portion gram equivalents follow the same finite positive 5,000-g ceiling.
- Calories and macros must be finite and nonnegative. Proposed catalog/user-food
  guards are at most 2,000 kcal and 100 g of each macro per 100 g; the later
  migration review must verify these limits against the approved seed data.
- Client validation provides immediate feedback, but the trusted backend repeats
  all checks and computes the authoritative snapshot.
- Activity and workout calories never alter food totals or remaining targets in
  Milestone 4.

Mixed-dish nutrients and serving weights are estimates based on a documented
reference recipe/portion. UI and source metadata must say `Estimated serving`
where applicable and must not present the value as a medical measurement.

## Search strategy

- The Add Food search field trims input, debounces requests by approximately
  250 ms, cancels superseded work or ignores stale responses by request
  generation, and never searches the public internet per keystroke.
- Search is Unicode-aware, case-insensitive, accent-insensitive, and alias-aware.
  `phở`, `pho`, and `beef pho` must resolve to the same curated record.
- Canonical text remains human-readable; normalized text is a separate indexed
  search field. Vietnamese names are not replaced with guessed translations.
- Empty query shows owner-scoped recently logged foods. Non-empty search uses
  source-neutral match strength: a stronger match ranks ahead of a weaker match
  whether the food is catalog or owner-created. The seven tiers are, in order:

    1. a recent canonical-name or alias exact match;
    2. a non-recent canonical-name exact match;
    3. a non-recent alias exact match;
    4. a canonical-name prefix match;
    5. an alias prefix match;
    6. a brand exact or prefix match;
    7. any canonical-name, alias, or brand substring match.
- After match tier, ties are ordered by recent status, latest owner-scoped
  `logged_at`, normalized canonical display name, source kind (`catalog` before
  `user` by ascending text order), and stable food UUID. Thus recency cannot
  promote a prefix/substring above an exact tier, and unchanged data produces
  identical ordering.
- Recently logged foods are derived from `food_log_entries` using the latest
  owner entry per food. No materialized recent-food table is justified for the
  MVP; revisit only with measured performance evidence.
- Results show name, catalog/custom source label, default serving label, and
  calories for that serving or 100 g. Empty results offer `Create custom food`.
- Loading, offline, error, empty, and retry states preserve the query and never
  expose another user's recents or private foods.
- For the bounded MVP catalog of approximately 100 foods, `search_foods` uses
  deterministic offset pagination: trimmed query up to 120 characters, limit
  1-50 (default 20), and offset 0-500 (default 0). This supersedes the earlier
  cursor proposal for the MVP only. Keyset/cursor pagination must be reconsidered
  when measured catalog/search scale makes bounded offset unsuitable.
- The current `left`/`strpos` prefix and substring expressions are intentionally
  accepted only for the small MVP catalog and bounded per-user private data.
  Existing B-tree indexes do not efficiently serve every substring predicate.
  Runtime review must capture `EXPLAIN (ANALYZE, BUFFERS)` at representative
  sizes; trigram/full-text redesign remains deferred until measurements justify
  the added schema and operational cost.

The database design may use PostgreSQL's trusted `unaccent` extension or an
equivalent reviewed normalization function. The later migration must pin one
normalization contract and test Vietnamese diacritics rather than relying on
locale-sensitive client behavior alone.

## Logging flows

### Add catalog food

1. Open Add Food with diary date and meal context.
2. Search or choose an owner-scoped recent food.
3. Select a curated portion or enter grams directly.
4. Preview deterministic nutrients, estimated status, meal, and date.
5. Submit once with an idempotency key; the backend reloads the catalog values,
   validates grams, calculates the snapshot, and creates the entry.
6. Return to the origin and refresh diary totals from persisted snapshots.

### Add user-created food

1. Enter name, declaration basis, calories/macros, and serving grams when the
   basis is a serving.
2. Validate and normalize at the trusted boundary; create it as private and
   visibly `Custom`.
3. Continue through the same portion/meal/date confirmation flow.

### Edit, move, and delete

- Editing quantity, portion, food, meal, or date validates the latest entry
  version and atomically replaces its snapshot. Moving between Meal 1-8 and
  Snack applies the meal invariant. Content on an entry older than 365 days may
  be edited only while retaining its current `diary_date`; any date move must
  land within the current local creation/move window.
- Delete always asks for confirmation and disables duplicate submit while the
  request is pending. On a confirmed server failure, the entry remains visible
  or is restored in UI and retry is offered. A timeout is ambiguous, so the
  client reconciles with the server before declaring success or failure.
- The delete RPC treats an already-missing owner entry as idempotent success for
  safe retry. Successful deletion has no timed Undo in the MVP, and no
  soft-delete mechanism is added merely to simulate one. Timed Undo plus a
  restore RPC is a future enhancement.
- Mutations disable duplicate submit and use stable idempotency or optimistic
  version checks. A timeout is not treated as proof that a write failed; retry
  must safely return the existing result.
- Draft input remains local through recoverable network failures. Milestone 4
  does not promise offline mutation queues or multi-device conflict merging.
- Session restore reloads diary state from the backend. Empty, partial-target,
  and over-target states remain neutral and actionable; exceeding a target is
  information, not an application error or punishment.

## Proposed API and write boundary

The search and custom-food lifecycle names are implemented by the applied and
verified 4B2a migration. Food-log mutation names are implemented by the applied
and verified 4B2b migration. 4B1 itself grants no client mutation path:

| Operation | Boundary | Contract |
|---|---|---|
| List diary | Direct owner RLS read | Selected date and entries; domain code sums snapshots against the current target, with paginated history outside the selected day. |
| Search foods | `search_foods` read RPC | Normalized query plus bounded limit/offset; derives owner from `auth.uid()` and combines published catalog, caller-private foods, and caller-private recents with deterministic ranking. |
| Read food/portions | RLS read | Authenticated catalog rows or owner-created rows only. |
| Create/update/archive custom food | `save_user_food` / `archive_user_food` write RPCs | No owner parameter; validates basis and nutrients, derives owner, normalizes aliases, preserves portion/log history, uses expected versions and receipt-backed idempotency, and returns only ID/version/replay state. |
| Create food log | Write RPC | Source ID, grams/portion context, meal/date, optional `consumed_time`, idempotency key; derives owner, enforces the safety envelope, and computes the snapshot. |
| Update food log | Write RPC | Entry ID, expected version, changed selection/context, optional `consumed_time`, idempotency key; derives owner, distinguishes an unchanged historical date from a move, and replaces the snapshot atomically. |
| Delete food log | `delete_food_log_entry` write RPC | Entry ID plus expected version; derives owner and returns idempotent success when the caller's entry is already absent so timeout retries can reconcile safely. |

Catalog writes are migration/admin-controlled and never client-accessible. RPCs
must not accept owner identity or arbitrary catalog nutrition snapshots. RLS is
still required on every exposed table as defense in depth.

## Milestone acceptance split

### 4B1 - schema foundation

- One applied and verified forward-only migration implements the eight reviewed
  entities, meal/XOR/range/snapshot constraints, indexes, cascade/archive
  behavior, normalization triggers, SELECT-only grants, and RLS.
- Static tests pin all migration hashes and verify least privilege and structure;
  the approved PostgreSQL/runtime scope and cleanup have been verified.

### 4B2a - search and custom-food lifecycle (applied and verified)

- `search_foods` exposes published/non-retired catalog rows, caller-owned
  non-archived foods, deterministic aliases/default portions, and deduplicated
  caller recents. It never returns an owner ID.
- `save_user_food` creates version 1 server-side or updates the locked owner row.
  Per-100-g declarations may have one optional default portion; serving-basis
  declarations automatically use the declared serving as the default. Aliases
  are capped at 20 and compared as a normalized set. Semantic no-ops leave the
  food, aliases, portion, version, and update timestamp unchanged.
- Searchable display name, supplied brand, aliases, and default/declared-serving
  portion labels are trimmed and validated with the same 4B1 normalization
  helper before locking or writing. Supplied normalized-empty text and normalized
  values outside the 4B1 bounds fail with `22023`, create no receipt, and cannot
  partially mutate domain rows.
- `archive_user_food` soft-archives the current owner version and never removes
  aliases, portions, or history. Both mutations use canonical receipts and
  transaction advisory locks and return ID/version/replay state only.
- Supporting static checks and the approved runtime scope cover migration
  structure, concurrency, grants/RLS behavior, normalization, pagination, query
  plans, and two-user isolation. Catalog-dependent cases remain deferred to 4C.

### 4B2b - food-log mutations and runtime security (applied and verified)

- Trusted log functions derive `auth.uid()`, calculate snapshots, use a
  controlled search path, expose only required execution, and are retry-safe.
- Static checks and completed, separately approved two-user runtime tests cover
  catalog read-only behavior, private foods/logs, cross-user denial, snapshot
  integrity, the approved date/meal/time contract, UTC date safety envelope,
  audit immutability, retry-safe deletion, and account deletion ordering.

### 4C - curated catalog and search

- The LOCAL SAFE manifest-foundation phase defines a versioned Git manifest as
  the authoritative curation/audit record. Category, reviewer role, curator note,
  and mixed-dish rationale remain in that manifest; no database columns are added
  for them in this phase. The current `4d3c-reviewed-v1` manifest contains 40
  reviewed but unpublished items and retains catalog status `curation`. It is
  neither approved nor import-ready. Aliases and household/default portions
  remain empty; direct gram logging is technically supported by the backend
  contract. No renderer, generated SQL, seed migration, catalog import, remote
  verification, Supabase deployment, or Flutter food implementation is included.
- An isolated Dart package under `tools/food_catalog` performs actual JSON
  Schema Draft 2020-12 validation plus fail-closed semantic validation. It pins
  PostgreSQL 17 unaccent rules, preserves exact numeric lexemes, distinguishes
  structural validity from release readiness, and does not enter the Flutter
  dependency graph.
- Approved/import-ready manifests require complete source/license/review
  evidence, database-compatible text and four-decimal numerics, reproducible
  recipe yield/version/digest graphs, and zero unwaived release-blocking
  findings. Only the explicitly audited macro-plausibility warning is waivable.
- Reviewed nutrient evidence, reviewed manifest items, published manifest
  items, an `import_ready` catalog, imported and remotely verified development
  rows, and production release are separate lifecycle and operational states.
- A complete manifest is reviewed before seed/import. Approximately 100 reviewed
  foods target 40 Vietnamese / 30 Western / 30 fitness-basic records without
  requiring exact category counts when duplicates or ineligible sources are
  removed and without claiming completeness.
- Every published item has provenance, review status, aliases, per-100-g values,
  and at least grams plus one reviewed default portion where appropriate.
- Accent/case/alias search, ranking, private recents, pagination, and source
  labeling pass deterministic data tests.

### 4D - Flutter manual logging and diary

- Add/search/custom/portion/grams/meal/date/edit/move/delete flows work with
  loading, empty, offline, retry, duplicate-submit, and session-restore states.
- Daily totals derive only from persisted snapshots and remain stable after food
  source changes.
- Responsive, keyboard, semantics, focus, unit labeling, estimated-serving copy,
  and over-target behavior meet screen acceptance criteria on web and planned
  Android verification.

## Remaining implementation and catalog review work

- 4B implementation, approved runtime verification, and cleanup are complete.
- Before 4C source acquisition or import, approve the exact catalog items and
  item-level source/review outcome, including the reproducible reference recipe
  for every mixed dish.
- Production barcode/API integration remains outside the MVP and requires its
  own later product, licensing, reliability, and privacy review.
