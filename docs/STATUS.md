# Project Status

- Current milestone: **2 — Nutrition onboarding, Daily Plan Calculator v2, and email auth UI foundation**
- State: Milestone 2 Product Model Review Patch is implemented on `feat/milestone-2-onboarding`; final validation and review are recorded before commit.
- Environment: Flutter Web development ready; Android tooling intentionally deferred.
- Backend: no Supabase project, network auth, credential transmission, account, session, or persistence is implemented.
- Account gate: Daily Plan opens `/auth/sign-up`; Welcome Sign In opens `/auth/sign-in`. Valid forms show a development notice and never enter Today.
- Guest mode: absent. Onboarding completion remains false until a future authenticated persistence milestone.
- Data: typed immutable Riverpod state is in memory only and resets on refresh. Passwords remain in disposed form controllers and never enter app state/logs.
- Goals: `NutritionFocus` is paired with exactly one `WeightGoal` or `BodyCompositionGoal`; incompatible subgoals cannot coexist.
- Body: target weight is directional/required for Lose or Gain Weight and optional for Maintain/body-composition goals; it never changes the calorie or protein formula.
- Activity: four TDEE factors remain. Resistance-training frequency is required body-composition context but never changes TDEE or adds calories.
- Nutrition: `noura-daily-plan-v2` implements two calorie/macro plan families, six subgoals, lower-boundary and protein-cap flags, and final-only rounding.
- References: all three approved UI boards remain present. Board 01–05 informs screens 1–5 while product-model decisions override illustrative values/options.
- Responsive behavior: shared scroll/safe-area layout, long CTA wrapping, keyboard inset, mobile widths, and 480 px desktop frame are covered by widget tests.
- Validation: `dart format`, `flutter analyze`, all 66 automated tests, `flutter build web`, Wasm dry run, and `git diff --check` pass for this patch.
- Dependencies: no dependency was added by this review patch.
- Deferred: real authentication/persistence, food logging/database, AI recognition, body progress, activity tracking, strength tracking, achievements, progress media, Android verification, and every later milestone.
- Next step: review and merge this feature branch only after validation; do not begin Supabase work in this patch.
