# Backend Schema

## Status and project

- Supabase project: `noura-dev`
- Project reference: `wuhxwgbhioooibquvbrt`
- Region: Southeast Asia (Singapore)
- Canonical migration: `supabase/migrations/20260816000100_create_core_profiles.sql`
- Status: all three Milestone 3 migrations manually applied and runtime verified
  in the development project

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

Planned food logging, weight history, activity, strength, achievements,
progress-media, AI analysis, and operational tables remain documentation-only;
none is created by this migration.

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
4. Every later schema change must use a new ordered migration.
