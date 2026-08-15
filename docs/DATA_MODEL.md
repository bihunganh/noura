# Initial Data Model

Canonical food/serving weight is stored in grams (`g`); body weight is stored as numeric kilograms (`kg`). Never store display strings such as `"67.4 kg"` as domain numbers. IDs are UUIDs, timestamps are UTC ISO/database timestamps, calorie energy is `kcal`, and macros are grams unless noted.

Common account-owned entities include `id` (UUID, required), `userId` (UUID, required owner), `createdAt`, and `updatedAt`. Enforce ownership with row-level security. Catalog records have curator/system ownership and provenance.

| Entity | Important fields (type; requirement/unit) | Validation and relationships |
|---|---|---|
| `UserProfile` | `userId` UUID required; `displayName` text required; `birthDate` date required; `sexForEquation` enum required; `heightCm` decimal required/cm; `currentWeightKg` decimal required/kg; `locale` text optional | Account-owned 1:1 with auth user; sensible age, height, and positive weight ranges; equation input is explicit, not identity inference. |
| `NutritionGoal` | `nutritionFocus` enum required; exactly one matching `weightGoal` or `bodyCompositionGoal`; `targetWeightKg` decimal optional/kg; `activityLevel` enum required; `resistanceTrainingFrequency` enum optional; `dailyKcal`, `proteinG`, `carbohydrateG`, `fatG` decimal required; `formulaVersion` text required; `effectiveFrom` date required | Account-owned; one current plus history; focus/subgoal pairing is exclusive; target required and directional only for lose/gain weight; resistance frequency applies only to body-composition nutrition context and does not alter TDEE. |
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

Relationships: auth user 1:1 profile and 1:N goals, entries, weights, images, analyses, usage, corrections, custom foods, and recipes. `MealImage` 1:N `MealAnalysis`; analysis 1:N items/corrections. Foods 1:N aliases/servings and appear in recipe/meal items. Deletion policy must define cascading versus retained anonymized operational metadata before schema implementation.

## Future goal architecture (documentation only)

```text
UserGoals
├── nutrition goal
├── body-composition goal
├── activity goals
└── training goal
```

Planned training focus may include general fitness, strength, hypertrophy, and muscular endurance. Training focus is distinct from nutrition focus, body-composition subgoal, TDEE activity level, and resistance-training frequency. No runtime model or database table for Activity, Strength, Achievements, Progress Media, or AI Insights is created by Milestone 2.
