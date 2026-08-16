# Backend Schema

## Status and project

- Supabase project: `noura-dev`
- Project reference: `wuhxwgbhioooibquvbrt`
- Region: Southeast Asia (Singapore)
- Canonical migration: `supabase/migrations/20260816000100_create_core_profiles.sql`
- Status: designed and statically reviewed only; not applied or runtime-tested

No database password, API key, service-role key, or publishable key is recorded
in this document. Flutter is not connected to Supabase in this milestone.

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

No runtime Supabase serializer exists yet. Future integration must use this
explicit mapping and must not persist Dart enum names implicitly.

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

Authenticated clients receive table-level SELECT and column-level INSERT or
UPDATE only where required. `profiles` permits UPDATE solely on
`onboarding_completed_at`. Nutrition inserts and updates are restricted to the
documented domain input/target columns; `user_id` is insert-only and cannot be
changed after row creation. Neither nutrition table grants direct DELETE.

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
2. A future migration may add a transactional onboarding-save RPC only after
   this schema and RLS model have been applied and tested.
3. Every later schema change must use a new ordered migration.
