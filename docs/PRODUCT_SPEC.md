# Product Specification

## Vision and users

NOURA is a realistic, English-language calorie and meal tracker for international users who want practical daily nutrition awareness. Vietnamese food coverage is a product differentiator, not the complete scope of the food database. It serves people who need easier meal capture, transparent targets, and progress feedback without clinical or bodybuilding language.

## Problems

Food logging is slow; serving sizes are confusing; regional foods are underrepresented; image estimations hide uncertainty; and disconnected weight records make progress difficult to understand.

## MVP features

Accounts; body profile and weight goals; deterministic BMR, TDEE, calorie, and macronutrient targets; diary; food search and serving selection; custom foods and meals; weight tracking and analytics; AI meal-image analysis with review/correction; and real online backend data.

## Non-goals

Workout or exercise tracking, social networking, smartwatch support, GPS running, AI fitness coaching, iOS-specific work, diagnosis or clinical nutrition claims, and a separate admin dashboard.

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
