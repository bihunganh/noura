# Initial Data Model

Canonical food/serving weight is stored in grams (`g`); body weight is stored as numeric kilograms (`kg`). Never store display strings such as `"67.4 kg"` as domain numbers. IDs are UUIDs, timestamps are UTC ISO/database timestamps, calorie energy is `kcal`, and macros are grams unless noted.

Common account-owned entities include `id` (UUID, required), `userId` (UUID, required owner), `createdAt`, and `updatedAt`. Enforce ownership with row-level security. Catalog records have curator/system ownership and provenance.

## Milestone 3B/3C persisted model

The applied first migration splits current account and nutrition
state across three one-row-per-user tables:

| Table | Ownership and purpose |
|---|---|
| `profiles` | `id` references `auth.users(id)` with delete cascade; stores only onboarding completion and timestamps, never email or credentials. |
| `nutrition_profiles` | `user_id` references `profiles(id)` with delete cascade; stores the current typed focus/subgoal, equation/body inputs, activity, and resistance context. |
| `nutrition_targets` | `user_id` references `nutrition_profiles(user_id)` with delete cascade; stores one current versioned calorie/macro calculation and explanation flags and cannot exist without its input profile. |

The migration enforces exclusive focus/subgoal pairing, conditional resistance
frequency, body-input ranges, lose/gain target direction, positive energy,
bounded calories, and nonnegative macros. Exact enum strings and the full data
dictionary are defined in `BACKEND_SCHEMA.md`.

The applied 3C migration replaces direct authenticated writes with one
`SECURITY DEFINER` RPC. It derives the owner from `auth.uid()` and preserves the
first completion timestamp. The applied 2026-08-22 hardening migration makes an
identical retry observably idempotent by skipping unchanged row updates and all
associated timestamp changes. Runtime verification passed in a transaction and
rolled back its test changes. Owner reads remain protected by RLS; account
deletion/reset remains a future controlled backend workflow.

This is a current-state model, not history. Goal/plan history requires a later
migration if product requirements justify it.

## Milestone 4B1 food and diary model (migration created, unapplied)

The catalog and private-food domains are deliberately separate so catalog rows
remain curator-controlled while owner rows use simple RLS. The 4B1 migration now
defines this model, but has not been applied or runtime-verified. It creates no
catalog data and no search/write RPC.

```text
catalog_foods 1--N catalog_food_aliases
              1--N catalog_food_portions

user_foods    1--N user_food_aliases
              1--N user_food_portions

profiles 1--N user_foods
profiles 1--N food_log_entries
profiles 1--N food_mutation_receipts

food_log_entries N--1 exactly one of:
  catalog_foods OR user_foods
```

At creation, a log entry references exactly one catalog or user food. It also
stores an immutable food-name, provenance, portion, per-100-g, quantity, and
calculated nutrition snapshot. Source reference and version are always present:
catalog entries copy the reviewed catalog provenance contract, while private
entries use the stable user-food ID and user-food version as text. Source records
are retired/archived instead of rewriting history. Daily totals sum entry
snapshots.

`food_log_entries` stores an explicit user-local `diary_date`, server-generated
`logged_at` (`timestamptz`), optional user-entered `consumed_time` (proposed as
`time without time zone`), `meal_kind`, and conditional `meal_number`.
`created_at` and `updated_at` remain server-controlled. `consumed_time` is a
local wall-clock value for `diary_date`: it is not inferred from `logged_at`,
does not infer a meal number, and is not converted after a timezone change.
`meal_kind = meal` requires 1-8; `meal_kind = snack` requires null. Empty meal
slots are projections and have no rows.

The approved creation/move window is local today through the previous 365 local
dates; future consumed-food entries are rejected. Existing older entries remain
visible and may be edited at their existing date but cannot move outside the
current window. Until NOURA persists a verified IANA timezone, the client owns
the exact local check and the database/RPC uses only the inclusive UTC safety
envelope `current_date - 366` through `current_date + 1`. The envelope prevents
false rejection near timezone boundaries and is not exact local-date enforcement.

## Planned entities

| Entity | Important fields (type; requirement/unit) | Validation and relationships |
|---|---|---|
| `UserProfile` | `userId` UUID required; `displayName` text required; `birthDate` date required; `sexForEquation` enum required; `heightCm` decimal required/cm; `currentWeightKg` decimal required/kg; `locale` text optional | Account-owned 1:1 with auth user; sensible age, height, and positive weight ranges; equation input is explicit, not identity inference. |
| `NutritionGoal` | `nutritionFocus` enum required; exactly one matching `weightGoal` or `bodyCompositionGoal`; `targetWeightKg` decimal optional/kg; `activityLevel` enum required; `resistanceTrainingFrequency` enum optional; `dailyKcal`, `proteinG`, `carbohydrateG`, `fatG` decimal required; `formulaVersion` text required; `effectiveFrom` date required | Planned aggregate/history model. The current schema instead separates one current `nutrition_profiles` input row from one current `nutrition_targets` output row; focus/subgoal pairing and target direction remain exclusive. |
| `CatalogFood` | `id`, stable catalog key, canonical/normalized name, optional brand, preparation state, per-100-g kcal/macros, source type/reference/version/date/license, review/estimated/lifecycle fields, audit timestamps | Shared authenticated read-only record; source type is exactly `usda_fdc`, `noura_recipe`, or `manufacturer_label`; recipe version is exclusive to NOURA recipes; USDA requires attribution and retrieval time. |
| `CatalogFoodAlias` | Catalog food ID, language/locale, alias kind/text, normalized search text | Curator-controlled; accent/case normalization is separate from display text. |
| `CatalogFoodPortion` | Catalog food ID, label, gram equivalent, default/estimated flags, sort order, optional source reference/version pair | Positive finite grams; at most one active default per food; portion provenance is either inherited (both source fields null) or complete (both present). |
| `UserFood` | `id`, immutable owner, name/brand, canonical per-100-g kcal/macros, original `per_100g`/`serving` declaration, optional declared serving, archived state, audit timestamps | Owner-only private food; never labeled verified; trusted write boundary normalizes serving declarations and rejects normalized-empty/out-of-bound searchable text before locking or writing. |
| `UserFoodAlias` | User food ID, private alias text/language/normalized text | Owner inherited from parent; never visible in another user's search. |
| `UserFoodPortion` | User food ID, private portion label/grams/default flag | Owner inherited from parent; same finite gram rules. |
| `Recipe` | `userId` UUID required; `name` text required; `yieldServings` decimal required | Account-owned; yield greater than zero; aggregates ingredients deterministically. |
| `RecipeIngredient` | `recipeId`, `foodId` UUID required; `grams` decimal required/g; `position` integer required | Account-owned through recipe; many ingredients to recipe; grams > 0; unique position. |
| `FoodLogEntry` | `id`, immutable owner, `diary_date`, `meal_kind`, conditional `meal_number`, optional `consumed_time`, exactly one catalog/user food reference, portion context, grams, immutable per-100-g and calculated snapshot, version and server audit timestamps | Owner-only; meal 1-8 or Snack invariant; 0 < grams <= 5,000; trusted boundary computes finite nonnegative snapshots; source edits never rewrite history. Idempotency is recorded separately. |
| `FoodMutationReceipt` | `user_id`, UUID `idempotency_key`, operation, canonical request JSON, optional result ID/version, server `created_at` | Server-only/default-deny ledger used by 4B2a custom-food mutations; request JSON is an object capped at 16 KiB and excludes credentials/identity data. Same owner/key/operation/payload replays the stored ID/version; mismatched reuse is rejected. No client policy/grant or scheduled cleanup. |
| `DailyNutritionSummary` | Selected user/date target plus summed snapshot kcal/protein/carbohydrate/fat | Derived for MVP, not a materialized source of truth. A cache/table requires measured need and must remain recomputable from entries. |
| `WeightEntry` | `userId` UUID required; `measuredAt` timestamp required; `weightKg` decimal required/kg; `note` optional | Account-owned; positive plausible weight; deterministic ordering. |
| `MealImage` | `userId` UUID required; `storagePath` text required; `mimeType`, `byteSize`, `imageHash` required; `retentionUntil` optional | Account-owned private storage; allowlisted MIME/size; path cannot grant public access. |
| `MealAnalysis` | `userId`, `mealImageId` UUID required; `provider`, `modelVersion`, `promptVersion` text required; `status` enum required; `uncertaintyNotes` optional | Account-owned; many analyses per image/version; valid status transitions; raw response protected/minimized. |
| `MealAnalysisItem` | `analysisId` UUID required; `rawName`, `normalizedName` text required; `matchedFoodId` optional; `estimatedGrams` decimal optional/g; `confidence` decimal optional | Owned through analysis; confidence 0..1; uncertainty when match/portion is absent or weak. |
| `AiUsageRecord` | `userId` UUID required; `analysisId` optional; `provider` text required; `requestCount`, token/charge metadata numeric optional; `occurredAt` required | Account-owned/operational; nonnegative values; supports daily quota without storing secrets. |
| `UserCorrection` | `userId`, `analysisId`, `analysisItemId` UUID required; original/corrected food and grams fields; `reason` optional | Account-owned; immutable evaluation event; corrected grams positive; never silently changes verified catalog data. |

Planned relationships: auth user 1:N entries, weights, images, analyses, usage,
corrections, custom foods, mutation receipts, and recipes. `MealImage` 1:N `MealAnalysis`;
analysis 1:N items/corrections. Foods 1:N aliases/servings and appear in
recipe/meal items. These future tables are not created by Milestone 3B, and
their deletion/retention policy must be decided before implementation. The eight
4B1 food tables above are the exception: their SQL exists but remains unapplied.
The 4B2a search/custom-food functions also exist only as an unapplied migration;
they add no entity or direct table privilege. Search applies the same seven
source-neutral match tiers to catalog and private candidates before deterministic
recency/name/source/UUID tie-breakers.

## Future goal architecture (documentation only)

```text
UserGoals
├── nutrition goal
├── body-composition goal
├── activity goals
└── training goal
```

Planned training focus may include general fitness, strength, hypertrophy, and muscular endurance. Training focus is distinct from nutrition focus, body-composition subgoal, TDEE activity level, and resistance-training frequency. No runtime model or database table for Activity, Strength, Achievements, Progress Media, or AI Insights is created by Milestone 3B.
