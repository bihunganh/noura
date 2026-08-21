# Food Logging Product and Data Specification

## Status and scope

This is the Milestone 4A design contract. It defines the product behavior and
proposed data boundary for manual food logging before any Flutter UI, database
migration, catalog import, or Supabase integration is implemented.

Milestone 4 covers curated food search, portions, user-created foods, logging,
meal grouping, daily totals, and diary history. AI recognition, barcode scans,
recipes, restaurants, activity-calorie adjustment, workouts, micronutrient
recommendations, social features, and production food APIs remain out of scope.

## Diary and meal policy

- `diary_date` is an explicit user-local calendar date and is the authoritative
  grouping key. It is not re-derived later when the user's timezone changes.
- Milestone 4 permits today and the previous 365 local dates. Future dates are
  rejected because entries represent consumed food, not meal plans. The
  lookback limits new entries and date moves, not retention: accepted entries
  stay visible and may be corrected in place after they age beyond 365 days.
- Each entry has a server-controlled `logged_at`. An optional `consumed_at` may
  record a time the user explicitly knows; no meal number implies a time of day.
- Every date projects Meal 1, Meal 2, Meal 3, and Snack even when empty. Empty
  slots are UI state and never database rows.
- Users may add Meal 4 through Meal 8. Custom labels and persistent default meal
  counts are deferred.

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

### Proposed entities

| Entity | Proposed fields and rules |
|---|---|
| `catalog_foods` | System UUID; canonical display name; optional brand; per-100-g calories, carbohydrate, protein, and fat; source type/reference/version/date; review status; estimated mixed-dish flag; active/retired state; server audit fields. Authenticated read-only. |
| `catalog_food_aliases` | Catalog food FK; alias text; language/locale; normalized search text; alias type. Curator-controlled and unique within a food after normalization. |
| `catalog_food_portions` | Catalog food FK; label; gram equivalent; default flag; estimated flag; sort order. At most one active default per food. |
| `user_foods` | UUID; immutable owner; display name; optional brand; canonical per-100-g nutrients; original declaration basis (`per_100g` or `serving`); optional declared serving label/grams; archived state; server audit fields. Never shown as verified catalog data. |
| `user_food_aliases` | Owner-derived through user food; optional private aliases and normalized search text. |
| `user_food_portions` | Owner-derived through user food; private portion labels/gram equivalents/default flag. |
| `food_log_entries` | UUID; immutable owner; diary date; meal kind/number; optional consumed time; exactly one catalog-food or user-food reference at creation; selected portion context; quantity grams; immutable nutrition/name/provenance snapshot; idempotency key; server audit fields. |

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
- source identifier plus source/review version when available;
- selected portion label, portion grams, and whether it was estimated;
- consumed grams;
- per-100-g calories, carbohydrate, protein, and fat used by the calculation;
- calculated calories, carbohydrate, protein, and fat for the entry.

The snapshot is mandatory. Catalog corrections, retirement, alias changes, and
user-food edits must not rewrite diary history. Editing an entry creates a new
validated snapshot from the then-selected food and quantity. Daily totals sum
the stored entry snapshots and never recalculate from the current catalog.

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
- Empty query shows owner-scoped recently logged foods. Non-empty ranking is:
  recent exact match, canonical/localized exact match, alias exact/prefix match,
  other curated matches, then owner-created foods.
- Recently logged foods are derived from `food_log_entries` using the latest
  owner entry per food. No materialized recent-food table is justified for the
  MVP; revisit only with measured performance evidence.
- Results show name, catalog/custom source label, default serving label, and
  calories for that serving or 100 g. Empty results offer `Create custom food`.
- Loading, offline, error, empty, and retry states preserve the query and never
  expose another user's recents or private foods.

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
  Snack applies the meal invariant.
- Delete always asks for confirmation. A failed request restores the item and
  explains retry; a successful hard delete has no MVP undo window.
- Mutations disable duplicate submit and use stable idempotency or optimistic
  version checks. A timeout is not treated as proof that a write failed; retry
  must safely return the existing result.
- Draft input remains local through recoverable network failures. Milestone 4
  does not promise offline mutation queues or multi-device conflict merging.
- Session restore reloads diary state from the backend. Empty, partial-target,
  and over-target states remain neutral and actionable; exceeding a target is
  information, not an application error or punishment.

## Proposed API and write boundary

These names are contracts for 4B review, not implemented functions:

| Operation | Boundary | Contract |
|---|---|---|
| List diary | Direct owner RLS read | Selected date and entries; domain code sums snapshots against the current target, with paginated history outside the selected day. |
| Search foods | Read RPC | Normalized query, cursor, locale; derives owner from `auth.uid()` and combines catalog, private foods, and private recents. |
| Read food/portions | RLS read | Authenticated catalog rows or owner-created rows only. |
| Create/update/archive custom food | Write RPC | No owner parameter; validates basis and nutrients, derives owner, normalizes search values. |
| Create food log | Write RPC | Source ID, grams/portion context, meal/date, optional consumed time, idempotency key; derives owner and computes snapshot. |
| Update food log | Write RPC | Entry ID, expected version, changed selection/context, idempotency key; derives owner and replaces snapshot atomically. |
| Delete food log | `delete_food_log_entry` write RPC | Entry ID plus expected version; derives owner and provides idempotent not-found semantics for retries. |

Catalog writes are migration/admin-controlled and never client-accessible. RPCs
must not accept owner identity or arbitrary catalog nutrition snapshots. RLS is
still required on every exposed table as defense in depth.

## Milestone acceptance split

### 4B - schema and security

- Forward-only migration implements the reviewed entities, meal/XOR/range
  constraints, indexes, cascades/archive behavior, grants, and RLS.
- Trusted write functions derive `auth.uid()`, calculate snapshots, use a
  controlled search path, expose only required execution, and are retry-safe.
- Static checks and separately approved two-user runtime tests cover catalog
  read-only behavior, private foods/logs, cross-user denial, snapshot integrity,
  date/meal bounds, audit immutability, and account deletion ordering.

### 4C - curated catalog and search

- Approximately 100 reviewed foods meet the 40 Vietnamese / 30 Western / 30
  fitness-basic target without claiming completeness.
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

## Decisions requiring approval before 4B/4C

- Confirm the proposed 365-day backfill guardrail; future dates remain rejected.
- Approve the final 100-item catalog and the exact reference used for every
  Vietnamese mixed dish.
- Confirm reuse/licensing permission before copying any Vietnamese food-table
  content; public availability alone is not permission to ingest.
- Decide whether successful deletion needs a timed Undo experience after MVP;
  4D currently specifies confirmation plus failure recovery only.
