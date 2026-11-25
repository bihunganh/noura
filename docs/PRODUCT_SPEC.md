# Product Specification

## Current authority: approved graduation scope (2026-11-22)

The owner confirmed that the university-approved proposal is the delivery scope,
with submission approximately February 2027. [THESIS_SCOPE_V2.md](THESIS_SCOPE_V2.md)
is the current scope and acceptance map. It supersedes the English-only,
nutrition-only MVP priority and November 2026 deadline below. Those sections
remain historical context; they must not exclude the approved workout, body
progress, goal-phase, Progress Review or cross-module AI work from planning.
The graduation UI targets Vietnamese and kg/g/kcal. International foods remain
valid catalog coverage. Android is the primary delivery platform, using an
emulator for development acceptance; Web supports iteration.

This changes planning, not implementation claims or authorization for database,
security, catalog publication or release operations. Existing food/calculation
contracts remain in force until separately reviewed amendments.

## Vision and users

NOURA is an English-language health and fitness companion for international users who want practical nutrition awareness and understandable progress feedback without clinical or extreme bodybuilding language. Vietnamese food coverage is a product differentiator, not the complete scope of the food database.

The long-term product may include Nutrition, Body Progress, Activity, Strength, Achievements, Progress Media, and AI Insights. These remain separate bounded modules rather than one combined goal model.

## Problems

Food logging is slow; serving sizes are confusing; regional foods are underrepresented; image estimations hide uncertainty; and disconnected weight records make progress difficult to understand.

## MVP features

The current Nutrition MVP begins with nutrition onboarding, a deterministic daily calorie and macro plan, and an email-authentication foundation. Planned MVP increments add account persistence, food logging/search, weight progress, and AI food-image recognition with explicit review and correction.

Nutrition onboarding distinguishes weight-management goals from muscle/body-composition nutrition goals. It may collect resistance-training frequency as context, but it does not prescribe or record workouts.

## Current Nutrition MVP non-goals

Activity/workout tracking, walking/running/cycling records, strength logs, personal records, achievements, progress photos/video, social networking, smartwatch support, GPS tracking, AI fitness coaching, diagnosis or clinical nutrition claims, and a separate admin dashboard are not implemented in the current patch. Some are long-term planned modules, not current runtime scope.

## Milestone 4 food-logging scope

Food logging remains nutrition-first and includes a small international curated
catalog with stronger Vietnamese coverage, accent/alias-aware search, reviewed
portions, private user-created foods, Meal 1-8 plus Snack grouping, immutable
nutrition snapshots, owner-scoped diary history, and deterministic daily totals.

The initial target is approximately 100 foods: about 40 Vietnamese, 30 common
Western, and 30 fitness-oriented staples/basic ingredients. This is a practical
MVP set, not a comprehensive food database. Catalog values require provenance
and review; mixed-dish nutrition and household portions are visibly estimated.

Milestone 4 does not add AI recognition, barcode scanning, recipes, restaurants,
activity-calorie adjustment, workouts, micronutrient recommendations, social
features, or a production food API. The detailed contract is in
`FOOD_LOGGING_SPEC.md` and `FOOD_DATA_STRATEGY.md`.

## Success criteria

- The critical flows are usable end to end with account-isolated online data.
- Manual food logging remains usable whenever AI fails.
- Nutrition calculations have deterministic automated tests.
- AI evaluation reports detection, matching, and correction outcomes on the defined benchmark.
- Web works throughout development and Android is verified before submission.

## AI limitations and privacy

Meal images cannot reliably reveal weight, hidden oil, sugar, sauces, or ingredients. AI output is an editable estimate, not medical advice or verified nutrition. Collect only data required for the feature, explain image processing, enforce per-user authorization, minimize retention, allow deletion, and never expose private service keys to clients.

## Delivery constraints

One developer must deliver by November 2026. Development is web-first for fast iteration; Android is the final primary platform and is deferred until its planned milestone.
