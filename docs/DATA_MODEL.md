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

## Planned entities

| Entity | Important fields (type; requirement/unit) | Validation and relationships |
|---|---|---|
| `UserProfile` | `userId` UUID required; `displayName` text required; `birthDate` date required; `sexForEquation` enum required; `heightCm` decimal required/cm; `currentWeightKg` decimal required/kg; `locale` text optional | Account-owned 1:1 with auth user; sensible age, height, and positive weight ranges; equation input is explicit, not identity inference. |
| `NutritionGoal` | `nutritionFocus` enum required; exactly one matching `weightGoal` or `bodyCompositionGoal`; `targetWeightKg` decimal optional/kg; `activityLevel` enum required; `resistanceTrainingFrequency` enum optional; `dailyKcal`, `proteinG`, `carbohydrateG`, `fatG` decimal required; `formulaVersion` text required; `effectiveFrom` date required | Planned aggregate/history model. The current schema instead separates one current `nutrition_profiles` input row from one current `nutrition_targets` output row; focus/subgoal pairing and target direction remain exclusive. |
| `Food` | `name` text required; `brand` optional; `source` enum required; `sourceRef` optional; nutrients per `100g` decimals required (`kcal`, protein/carbohydrate/fat g); `verified` bool required | Curated/system or account-owned custom record; nonnegative nutrients; uniqueness scoped by source/reference. |
| `FoodAlias` | `foodId` UUID required; `alias` text required; `locale` text optional; `normalizedAlias` text required | Catalog/owner follows food; many aliases to one food; normalized alias indexed and nonblank. |
| `ServingOption` | `foodId` UUID required; `label` text required; `grams` decimal required/g; `isDefault` bool required | Follows food ownership; many to one food; grams greater than zero. |
| `Recipe` | `userId` UUID required; `name` text required; `yieldServings` decimal required | Account-owned; yield greater than zero; aggregates ingredients deterministically. |
| `RecipeIngredient` | `recipeId`, `foodId` UUID required; `grams` decimal required/g; `position` integer required | Account-owned through recipe; many ingredients to recipe; grams > 0; unique position. |
| `MealEntry` | `userId` UUID required; `mealType` enum required; `eatenAt` timestamp required; `note` optional | Account-owned; has many items; date derived in user's timezone. |
| `MealEntryItem` | `mealEntryId` UUID required; `foodId` or `recipeId` one required; `grams` decimal required/g; nutrient snapshot decimals required | Account-owned through entry; exactly one source; positive grams; snapshot preserves historical totals. |
| `DailyNutritionSummary` | `userId`, `localDate` required; consumed/target `kcal`, protein/carbohydrate/fat decimals | Account-owned derived/cache record; unique user/date; recomputable from entries and effective goal. |
| `WeightEntry` | `userId` UUID required; `measuredAt` timestamp required; `weightKg` decimal required/kg; `note` optional | Account-owned; positive plausible weight; deterministic ordering. |
| `MealImage` | `userId` UUID required; `storagePath` text required; `mimeType`, `byteSize`, `imageHash` required; `retentionUntil` optional | Account-owned private storage; allowlisted MIME/size; path cannot grant public access. |
| `MealAnalysis` | `userId`, `mealImageId` UUID required; `provider`, `modelVersion`, `promptVersion` text required; `status` enum required; `uncertaintyNotes` optional | Account-owned; many analyses per image/version; valid status transitions; raw response protected/minimized. |
| `MealAnalysisItem` | `analysisId` UUID required; `rawName`, `normalizedName` text required; `matchedFoodId` optional; `estimatedGrams` decimal optional/g; `confidence` decimal optional | Owned through analysis; confidence 0..1; uncertainty when match/portion is absent or weak. |
| `AiUsageRecord` | `userId` UUID required; `analysisId` optional; `provider` text required; `requestCount`, token/charge metadata numeric optional; `occurredAt` required | Account-owned/operational; nonnegative values; supports daily quota without storing secrets. |
| `UserCorrection` | `userId`, `analysisId`, `analysisItemId` UUID required; original/corrected food and grams fields; `reason` optional | Account-owned; immutable evaluation event; corrected grams positive; never silently changes verified catalog data. |

Planned relationships: auth user 1:N entries, weights, images, analyses, usage,
corrections, custom foods, and recipes. `MealImage` 1:N `MealAnalysis`;
analysis 1:N items/corrections. Foods 1:N aliases/servings and appear in
recipe/meal items. These future tables are not created by Milestone 3B, and
their deletion/retention policy must be decided before implementation.

## Future goal architecture (documentation only)

```text
UserGoals
├── nutrition goal
├── body-composition goal
├── activity goals
└── training goal
```

Planned training focus may include general fitness, strength, hypertrophy, and muscular endurance. Training focus is distinct from nutrition focus, body-composition subgoal, TDEE activity level, and resistance-training frequency. No runtime model or database table for Activity, Strength, Achievements, Progress Media, or AI Insights is created by Milestone 3B.
