# Backend Schema

## Status and project

- Supabase project: `noura-dev`
- Project reference: `wuhxwgbhioooibquvbrt`
- Region: Southeast Asia (Singapore)
- Canonical migration: `supabase/migrations/20260816000100_create_core_profiles.sql`
- Status: all three Milestone 3 migrations manually applied and runtime verified
  in the development project
- Food schema migration:
  `supabase/migrations/20260822000200_create_food_logging_schema.sql`
- Food schema status: Milestone 4B1 applied and verified
- Food RPC migration:
  `supabase/migrations/20260823000100_create_food_search_and_user_food_rpcs.sql`
- Food RPC status: Milestone 4B2a and 4B2b migrations applied and verified;
  their approved runtime and cleanup scopes passed

No database password, API key, service-role key, SMTP credential, or publishable
key is recorded here. The core migration passed trigger creation, 21/21 postflight
checks, two-user RLS isolation, and cascade cleanup. The initial RPC migration
passed 9/9 preflight and 12/12 postflight checks. The separate
`20260822000100_harden_onboarding_rpc_idempotency.sql` migration applied
successfully after a 10/10 preflight, passed its 10/10 postflight, and passed a
transaction-based runtime idempotency test whose changes were rolled back.

## Relationships

```text
auth.users
    1
    |
    | id, on delete cascade
    1
public.profiles
    1
    |
    | user_id, on delete cascade
    1
public.nutrition_profiles
    1
    |
    | user_id, on delete cascade
    1
public.nutrition_targets
```

`profiles.id`, `nutrition_profiles.user_id`, and
`nutrition_targets.user_id` are primary keys. Therefore the MVP stores one
public profile, one current nutrition input profile, and one current calculated
target per auth user.

## Data dictionary

### `public.profiles`

| Column | PostgreSQL type | Null/default | Meaning |
|---|---|---|---|
| `id` | `uuid` | primary key | Owner ID; references `auth.users(id)` |
| `onboarding_completed_at` | `timestamptz` | nullable | Set last, only after profile and target persistence succeed |
| `created_at` | `timestamptz` | `not null default now()` | Row creation time |
| `updated_at` | `timestamptz` | `not null default now()` | Maintained by shared trigger |

Email and authentication credentials remain exclusively managed by Supabase
Auth and are not duplicated into the public schema.

### `public.nutrition_profiles`

| Column | PostgreSQL type | Null/default | Meaning |
|---|---|---|---|
| `user_id` | `uuid` | primary key | Owner; references `profiles(id)` |
| `nutrition_focus` | `text` | not null | One approved nutrition focus |
| `weight_goal` | `text` | nullable | Weight-management subgoal only |
| `body_composition_goal` | `text` | nullable | Body-composition subgoal only |
| `energy_equation` | `text` | not null | Female/male Mifflin–St Jeor equation selection |
| `age` | `smallint` | not null | Whole years, 18–100 |
| `height_cm` | `numeric(5,2)` | not null | Height in centimetres, 100–250 |
| `current_weight_kg` | `numeric(6,2)` | not null | Current kilograms, 30–350 |
| `target_weight_kg` | `numeric(6,2)` | nullable | Optional/conditional progress target, 30–350 |
| `activity_level` | `text` | not null | Approved TDEE activity selection |
| `resistance_frequency` | `text` | nullable | Required body-composition context only |
| `created_at` | `timestamptz` | `not null default now()` | Row creation time |
| `updated_at` | `timestamptz` | `not null default now()` | Maintained by shared trigger |

### `public.nutrition_targets`

| Column | PostgreSQL type | Null/default | Meaning |
|---|---|---|---|
| `user_id` | `uuid` | primary key | Owner; references `nutrition_profiles(user_id)` |
| `calculator_version` | `text` | not null | Trimmed, 1–64 characters |
| `resting_energy_kcal` | `numeric(10,2)` | not null | Positive, finite calculated REE |
| `tdee_kcal` | `numeric(10,2)` | not null | Positive, finite calculated TDEE |
| `daily_calories` | `integer` | not null | Current target, 1,000–10,000 kcal |
| `carbohydrate_grams` | `integer` | not null | Rounded, nonnegative grams |
| `protein_grams` | `integer` | not null | Rounded, nonnegative grams |
| `fat_grams` | `integer` | not null | Rounded, nonnegative grams |
| `lower_boundary_applied` | `boolean` | `not null default false` | Calculator explanation flag |
| `protein_cap_applied` | `boolean` | `not null default false` | Calculator explanation flag |
| `calculated_at` | `timestamptz` | `not null default now()` | When the target was calculated |
| `created_at` | `timestamptz` | `not null default now()` | Row creation time |
| `updated_at` | `timestamptz` | `not null default now()` | Maintained by shared trigger |

The database intentionally does not enforce an exact macro-calorie sum because
the persisted gram values are final rounded outputs. Reconciliation remains in
the deterministic Dart calculator tests.

## Flutter enum serialization contract

Milestone 3C implements this mapping explicitly in `OnboardingRpcPayload` and
does not persist Dart enum names implicitly.

| Flutter type | Flutter value | PostgreSQL value |
|---|---|---|
| `NutritionFocus` | `weightManagement` | `weight_management` |
| `NutritionFocus` | `muscleAndBodyComposition` | `muscle_body_composition` |
| `WeightGoal` | `loseWeight` | `lose_weight` |
| `WeightGoal` | `maintainWeight` | `maintain_weight` |
| `WeightGoal` | `gainWeight` | `gain_weight` |
| `BodyCompositionGoal` | `loseFat` | `lose_fat` |
| `BodyCompositionGoal` | `buildMuscle` | `build_muscle` |
| `BodyCompositionGoal` | `recomposition` | `recomposition` |
| `EquationSex` | `female` | `female` |
| `EquationSex` | `male` | `male` |
| `ActivityLevel` | `sedentary` | `sedentary` |
| `ActivityLevel` | `light` | `lightly_active` |
| `ActivityLevel` | `moderate` | `moderately_active` |
| `ActivityLevel` | `veryActive` | `very_active` |
| `ResistanceTrainingFrequency` | `notCurrently` | `none` |
| `ResistanceTrainingFrequency` | `oneToTwo` | `one_to_two` |
| `ResistanceTrainingFrequency` | `threeToFour` | `three_to_four` |
| `ResistanceTrainingFrequency` | `fivePlus` | `five_plus` |

`DailyPlanCalculator.formulaVersion` maps directly to
`nutrition_targets.calculator_version`; the current value is
`noura-daily-plan-v2`.

## Cross-field constraints

- Weight management requires one `weight_goal`, forbids a
  `body_composition_goal`, and requires `resistance_frequency` to be null.
- Muscle/body composition requires one `body_composition_goal`, forbids a
  `weight_goal`, and requires a resistance frequency.
- Lose Weight requires a non-null target below current weight.
- Gain Weight requires a non-null target above current weight.
- Maintain Weight and all body-composition subgoals allow a null target; no
  scale-direction rule is applied to body-composition goals.
- A target cannot exist without its matching nutrition profile. Deleting a
  nutrition profile cascades to its current target.
- Deleting an auth user through a future controlled backend account-deletion
  flow cascades through `profiles`, `nutrition_profiles`, and then
  `nutrition_targets`.

## Client write boundary

After the applied 3C migration, authenticated clients retain owner SELECT only.
Direct completion and nutrition INSERT/UPDATE/DELETE privileges and write policies
are removed; writes cross only the controlled transactional RPC boundary.

The applied hardening migration keeps that boundary unchanged. It prevents an
identical RPC retry from updating any of the three rows: nutrition conflicts are
updated only for distinct business values, completion is set only while null,
and `calculated_at` changes only with target/calculator values. A changed payload
updates only the affected nutrition rows and their trigger-managed timestamps.

`created_at` and `updated_at` are never client-writable. PostgreSQL defaults
populate both timestamps on insert, and the `BEFORE UPDATE` triggers exclusively
maintain `updated_at`.

## Current target and future history

`nutrition_targets` is deliberately a current-target table keyed by user. It
does not duplicate the focus or subgoal because `nutrition_profiles` is the
current source input. If product requirements later need plan history, effective
dates, or audit snapshots, they require a new reviewed migration after this
initial migration has been applied.

Weight history, activity, strength, achievements, progress-media, and AI analysis
remain outside the applied schema. The applied 4B1 migration defines the food
tables described below.

## Milestone 4B1 food schema (applied and verified)

The forward-only 4B1 migration defines exactly eight empty tables:

| Table | Purpose and ownership |
|---|---|
| `catalog_foods` | Curator-controlled names, per-100-g nutrition, provenance, review, and lifecycle. Authenticated clients may eventually read only published, non-retired rows. |
| `catalog_food_aliases` | Reviewed catalog aliases with trigger-maintained normalized text. Visible only through a visible parent. |
| `catalog_food_portions` | Reviewed portions, gram weights, source metadata, active state, and one-active-default enforcement. |
| `user_foods` | Owner-only private foods with declaration basis, original values, normalized per-100-g nutrition, archive state, and optimistic version. |
| `user_food_aliases` | Owner-preserving private aliases. |
| `user_food_portions` | Owner-preserving private portions with active/default lifecycle. |
| `food_log_entries` | Owner diary context plus immutable food, portion, provenance, per-100-g, and calculated nutrition snapshots. |
| `food_mutation_receipts` | Server-only 4B2 idempotency ledger; no client grants or policies. |

Catalog `source_type` is restricted to the MVP allowlist `usda_fdc`,
`noura_recipe`, and `manufacturer_label`. A NOURA recipe must have a
`recipe_version`, and no other source type may set one. USDA rows also require
non-null attribution and retrieval timestamp; publication date remains optional.
Catalog portion-level `source_reference` and `source_version` form an optional
pair: both are null when provenance is inherited from the parent food/recipe, or
both are present.

Entity `id` columns use database-generated UUID defaults. The receipt ledger
instead keys on owner plus the caller's 4B2 idempotency UUID. Food nutrition uses
fixed `numeric` scales, not floating point. Per-100-g calories are bounded at
2,000 kcal, each macro at 100 g, and quantities/portions at 5,000 g. Snapshot
totals must equal the database-rounded four-decimal result of per-100-g value
multiplied by grams and divided by 100.

`food_log_entries` enforces Meal 1-8 versus Snack, exact catalog/user source XOR,
composite portion-to-food ownership, and non-null trimmed source reference and
version snapshots. Catalog snapshots copy the reviewed source contract; private
food snapshots use the stable user-food ID and version. The applied trusted 4B2b
RPCs derive these values and never accept arbitrary client snapshots. The table
intentionally has no dynamic date `CHECK`; the approved UTC envelope belongs in
4B2 write RPCs. `logged_at` is the creation timestamp, `updated_at` is
trigger-maintained, and optional `consumed_time` is `time without time zone`.

Profile deletion cascades independently to logs, private foods, and mutation
receipts. Log references to user foods/portions use deferred `NO ACTION`, allowing
the complete profile cascade to finish before integrity is checked while still
blocking an isolated hard delete of referenced private food. Catalog log
references use `RESTRICT`; archive/retire remains the normal lifecycle.
The explicit partial `food_log_entries_catalog_food_fkey_idx` starts with
`catalog_food_id`, so catalog retirement/delete maintenance does not depend on
the owner-first recents index. The migration now has 14 explicit indexes.

The migration creates seven authenticated SELECT-only policies and grants SELECT
on the three catalog, three private-food, and diary tables. It grants no client
write privilege and no privilege on mutation receipts. Therefore applying 4B1
alone would intentionally provide no food mutation path. The two 4B1 helper
functions are internal, have client EXECUTE revoked, and maintain stored search
normalization through triggers; the approved runtime scope verified extension
availability and Vietnamese behavior.
The 4B2a migration adds exactly three client RPCs: `search_foods(text, integer,
integer)`, `save_user_food(uuid, integer, text, text, text, numeric, numeric,
numeric, numeric, text, numeric, text, numeric, text[], uuid)`, and
`archive_user_food(uuid, integer, uuid)`. All derive identity from `auth.uid()`,
use `SECURITY DEFINER` with an empty search path, manually repeat catalog/owner
filters, revoke execution from all client roles, and grant only their exact
signatures to `authenticated`. No table grant or RLS policy changes.

Search uses deterministic bounded offset pagination for the approximately
100-record MVP catalog. Its seven source-neutral match tiers include the explicit
recent-exact tier; remaining ties use recent status/time, normalized name,
source kind, and stable ID as detailed in `FOOD_LOGGING_SPEC.md`.
Prefix/substring expressions do not fully use the B-tree
indexes, so the approved runtime plan captures representative query plans rather
than claiming indefinite scale. Custom-food mutations validate normalized
searchable text before locking, serialize by owner/idempotency key, store a
minimal canonical receipt JSON object no larger than 16 KiB, and return only
resource ID, version, and replay state. Receipt payloads exclude tokens,
passwords, OTPs, email, arbitrary snapshots, and other sensitive identity data.
Anon/PUBLIC invocation is denied by function ACL with `42501`; `28000` remains
the executable-context null-identity defense inside each body.

## Migration order

1. `20260816000100_create_core_profiles.sql` creates the three tables,
   constraints, shared timestamp function/triggers, auth-user function/trigger,
   existing-user backfill, RLS policies, and least-privilege grants.
2. `20260821000100_complete_nutrition_onboarding_rpc.sql` adds the transactional,
   authenticated onboarding-save RPC and removes bypass writes. It was manually
   applied and runtime-verified on 2026-08-21.
3. `20260822000100_harden_onboarding_rpc_idempotency.sql` conditionally updates
   business values so identical retries preserve `onboarding_completed_at`,
   `calculated_at`, and all three `updated_at` timestamps. It was manually applied
   and runtime-verified in the development project on 2026-08-22.
4. `20260822000200_create_food_logging_schema.sql` defines the applied and
   verified eight-table 4B1 food schema, constraints, indexes, normalization
   triggers, SELECT grants, and RLS. No catalog row or RPC is included.
5. `20260823000100_create_food_search_and_user_food_rpcs.sql` adds the three
   authenticated 4B2a search/custom-food lifecycle RPCs. It is applied and
   verified and has no catalog seed or table/RLS change.
6. `20260830000100_use_nonretryable_food_stale_conflicts.sql` applies the
   verified PT409 stale-conflict correction for save/archive.
7. `20260901000100_create_food_log_mutation_rpcs.sql` adds the applied and
   verified 4B2b food-log mutations. Every later schema or data change must use a
   new ordered migration.
