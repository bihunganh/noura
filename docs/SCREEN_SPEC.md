# Screen Specification

These are the 15 approved critical-flow screens in fixed order. Mock-display values are Alex Morgan, 1,860 kcal, protein 120 g, carbohydrate 210 g, fat 60 g, current weight 67.4 kg, and target weight 60 kg. They illustrate UI only and must never be hardcoded into business logic.

## 1. Welcome and Email Authentication Foundation

- **Purpose:** Start nutrition onboarding or open the returning-user email form.
- **Main content:** Centered logo/wordmark; left-aligned headline and supporting copy; Get Started and Sign In. Separate Email Sign Up and Email Sign In routes are presentation-only in Milestone 2.
- **Primary action:** Get Started opens Choose Goal. Daily Plan later opens Save Your Plan (Sign Up).
- **Secondary actions:** Welcome Sign In opens Email Sign In; auth forms link to each other and support Back.
- **Navigation destination:** New-user path continues through Goal, Body, Activity, Plan, then Sign Up. Returning-user Today navigation waits for real authentication.
- **Required data:** Auth form email/password; confirm password for Sign Up. Passwords remain in disposed form controllers only.
- **Loading state:** Submit controls disable and show progress; duplicate requests are ignored.
- **Empty state:** Blank, labeled email/password fields.
- **Error state:** Field validation and a development notice on valid submit; never fake success or reveal account existence.
- **Validation rules:** Email required/basic valid shape; password at least eight characters; confirmation matches. Passwords are sent only to Supabase Auth and then cleared from disposed form controllers; they are never routed, logged, or added to Riverpod state.

## Signup OTP

- Shows a privacy-masked destination and accepts exactly six numeric digits with typing, paste, web keyboard, and one-time-code autofill support.
- Verify uses Supabase signup OTP, requires a real session, then saves the existing calculator v2 draft. A persistence failure retains the session and exposes an inline retry without entering Today.
- Resend uses the signup-email resend flow with a local 60-second cooldown. Back clears pending signup state and returns to Sign Up.
- **Accessibility considerations:** Persistent labels, password visibility semantics, keyboard submit/order, announced errors, scroll-safe CTA.

## 2. Choose Goal

- **Purpose:** Select a nutrition-plan focus and exactly one matching outcome.
- **Main content:** Weight Management or Muscle & Body Composition focus, followed by only its three typed subgoals.
- **Primary action:** Continue.
- **Secondary actions:** Back, learn how targets work.
- **Navigation destination:** Body Details.
- **Required data:** One `NutritionFocus` and exactly one corresponding `WeightGoal` or `BodyCompositionGoal`.
- **Loading state:** Restore saved choice with a short progress indicator.
- **Empty state:** No option selected and Continue disabled.
- **Error state:** Inline restore/save failure with retry.
- **Validation rules:** Focus/subgoal pairing must match and cannot contain both families; changing focus clears incompatible subgoal, calculated plan, and completion.
- **Accessibility considerations:** Radio semantics, text selection indicator beyond color, 44 px targets.

## 3. Body Details

- **Purpose:** Gather inputs needed for evidence-based energy equations.
- **Main content:** Age, equation input, height, current weight, conditional/optional target weight, unit and calculation-purpose explanations.
- **Primary action:** Continue.
- **Secondary actions:** Back, explain why data is needed.
- **Navigation destination:** Activity Level.
- **Required data:** Age, equation input, height cm, current weight kg; target weight is required only for Lose Weight and Gain Weight.
- **Loading state:** Restore profile values and disable submission.
- **Empty state:** Blank labeled fields with examples.
- **Error state:** Field-level validation or save error without losing input.
- **Validation rules:** Existing numeric ranges apply. Lose target must be below current; Gain target above current; Maintain/body-composition target is optional. Optional values still validate to 30–350 kg. Target weight is progress context and never changes calculator v2.
- **Accessibility considerations:** Correct input types, units in labels, error association, no identity assumption from equation input.

## 4. Activity Level

- **Purpose:** Select the activity multiplier used for TDEE.
- **Main content:** Four TDEE activity levels. Body-composition focus additionally requires resistance-training frequency: none, 1–2, 3–4, or 5+ days/week.
- **Primary action:** Calculate my plan.
- **Secondary actions:** Back, methodology details.
- **Navigation destination:** Daily Calorie Plan.
- **Required data:** One activity-level enum; one resistance-frequency enum only for body-composition focus.
- **Loading state:** Restore selection or calculate target with progress feedback.
- **Empty state:** No level selected.
- **Error state:** Calculation/save failure with retry.
- **Validation rules:** Exactly one activity level; body-composition requires one resistance-frequency selection. Resistance frequency is profile context only and never changes TDEE or adds exercise calories.
- **Accessibility considerations:** Radio-group semantics, readable descriptions, selection not color-only.

## 5. Daily Calorie Plan

- **Purpose:** Explain and confirm calculated daily targets.
- **Main content:** Calories, family-specific macro hierarchy, focus/subgoal, activity, optional resistance/target context, calculation flags, and disclaimers.
- **Primary action:** Create account & save plan.
- **Secondary actions:** Back/edit inputs, view calculation details.
- **Navigation destination:** Email Sign Up. Today remains blocked until real authentication and persistence.
- **Required data:** Profile, goal, activity, formula version, calculated targets.
- **Loading state:** Skeleton for target cards.
- **Empty state:** Prompt to complete missing onboarding inputs.
- **Error state:** Calculation error with return-to-input action.
- **Validation rules:** Calculator v2 produces deterministic finite positive targets; weight management uses balanced macros while body composition uses weight-based protein with visible cap, 25% fat, and carbohydrate remainder. No guest/skip completion.
- **Accessibility considerations:** Logical reading order, text alternatives to charts, values not distinguished by color alone.

## 6. Today Dashboard

- **Purpose:** Show today's status and fastest logging actions.
- **Main content:** Greeting for Alex Morgan, consumed/remaining calories against 1,860 kcal, macro progress against 120/210/60 g, Meal 1-3 and Snack snapshot totals, latest weight.
- **Primary action:** Add food.
- **Secondary actions:** Open diary, scan meal, log weight, change date.
- **Navigation destination:** Add Food Method or selected top-level screen.
- **Required data:** User display name, local date, active targets, daily summary, meal entries, latest weight.
- **Loading state:** Stable skeleton layout.
- **Empty state:** Zero consumption with helpful Add Food action, never fake meals.
- **Error state:** Retryable summary error while navigation/manual logging remains available.
- **Validation rules:** Remaining values derive from immutable food-log snapshots; allow neutral over-target display; date is an explicit user-local diary date and future consumed-food dates are unavailable.
- **Accessibility considerations:** Progress has semantic text, headings structure sections, cards support keyboard focus.

## 7. Add Food Method

- **Purpose:** Choose manual search or private custom food in Milestone 4; show later methods only when their milestone is implemented.
- **Main content:** Manual Food Search and Create Custom Food. Camera/AI, barcode, recipe, and custom-meal methods are outside Milestone 4 and cannot appear as working actions.
- **Primary action:** Select a method.
- **Secondary actions:** Close/back.
- **Navigation destination:** Food Search or Create Custom Food in Milestone 4; Camera Meal Capture remains a later Milestone 5 route.
- **Required data:** Target diary date and Meal 1-8 or Snack context.
- **Loading state:** Not normally data-dependent; quota status may load independently.
- **Empty state:** All locally available methods remain visible.
- **Error state:** Manual methods remain available after retryable catalog/network failure; preserve any safe local draft.
- **Validation rules:** Preserve meal/date context, reject future dates, and never infer a meal time from the meal number.
- **Accessibility considerations:** Descriptive button names, icons paired with text, predictable focus after modal opens.

## 8. Food Search

- **Purpose:** Find verified, curated, or user-created foods.
- **Main content:** Search field, owner-only recent items, filters, paginated catalog/private result list with source/type, default serving, and calorie preview.
- **Primary action:** Select a result.
- **Secondary actions:** Clear/filter search, create custom food, back.
- **Navigation destination:** Food Details and Serving.
- **Required data:** Query, canonical/alias normalized text, result provenance/review type, serving preview, bounded limit/offset pagination, owner-scoped recent timestamp.
- **Loading state:** Debounced search indicator/skeleton; retain query.
- **Empty state:** No matches with spelling guidance and custom-food action.
- **Error state:** Network/retry message with recent/local options when available.
- **Validation rules:** Trim/debounce query; search canonical and reviewed alias text case/accent-insensitively; `phở`, `pho`, and `beef pho` resolve together; prevent stale responses replacing newer results and never expose another user's recents/private foods.
- **Accessibility considerations:** Search label, result count announcement, keyboard list navigation, source conveyed in text.

## 9. Food Details and Serving

- **Purpose:** Choose serving/quantity and preview deterministic nutrients before logging.
- **Main content:** Food identity/source, Catalog or Custom trust label, serving selector, quantity or direct grams, calorie/macronutrient preview, estimated-serving copy, Meal 1-8 or Snack, and diary date.
- **Primary action:** Add to diary.
- **Secondary actions:** Change meal/date, edit custom food, cancel.
- **Navigation destination:** Daily Diary or originating dashboard.
- **Required data:** Food, serving options, grams conversion, quantity, target meal/date.
- **Loading state:** Load full food/servings with submit disabled.
- **Empty state:** If no named serving exists, default to grams.
- **Error state:** Unavailable food/save failure preserves choices.
- **Validation rules:** Quantity/grams are finite, > 0, and <= 5,000 g; future diary dates are rejected; preview scales from per-100-g values without intermediate rounding, while the backend recomputes the authoritative immutable snapshot.
- **Accessibility considerations:** Units in labels, stepper buttons named, preview changes announced without excessive interruption.

## 10. Camera Meal Capture

- **Purpose:** Capture or upload one meal image for analysis.
- **Main content:** Camera preview when supported, upload alternative, image guidance, privacy/estimate notice, quota summary.
- **Primary action:** Use photo and analyze.
- **Secondary actions:** Retake/remove, upload file, manual entry, cancel.
- **Navigation destination:** AI Meal Review after accepted processing.
- **Required data:** Authenticated user, image bytes/type/size/hash, quota.
- **Loading state:** Separate upload and analysis progress; prevent duplicate submission.
- **Empty state:** Capture/upload instructions.
- **Error state:** Permission, unsupported camera, upload, 429, or service error with manual fallback.
- **Validation rules:** Allowlisted image MIME/size; one active request; never expose provider key.
- **Accessibility considerations:** File input label, camera instructions in text, progress announcements, full keyboard fallback.

## 11. AI Meal Review

- **Purpose:** Review and correct estimates before saving.
- **Main content:** Image, detected items, matched foods, editable serving/grams, nutrition preview, confidence/uncertainty for hidden oil/sugar/sauces/ingredients.
- **Primary action:** Confirm and add to diary.
- **Secondary actions:** Edit, remove/add item, retry, switch to manual entry, cancel.
- **Navigation destination:** Daily Diary after explicit confirmation.
- **Required data:** Analysis/version/status, items, database matches, estimates, uncertainties, meal/date.
- **Loading state:** Processing with bounded retry/cancel; no invented result.
- **Empty state:** No foods detected; prompt manual entry or retry.
- **Error state:** Invalid response, quota, match, or network failure with request ID and manual fallback.
- **Validation rules:** Every saved item has selected food/recipe and positive grams; deterministic recalculation; unconfirmed analysis never becomes a meal.
- **Accessibility considerations:** Editable rows have unique labels, uncertainty is textual, totals and errors announced.

## 12. Daily Diary

- **Purpose:** Review and manage all entries for a selected day.
- **Main content:** Date picker, daily target/total, Meal 1-3 and Snack sections by default, user-added Meal 4-8 sections, item snapshot nutrients, and daily macros. Empty slots have no database rows.
- **Primary action:** Add food.
- **Secondary actions:** Edit/delete entry, change date, copy supported meal later only if specified.
- **Navigation destination:** Add Food Method, Food Details, or Today Dashboard.
- **Required data:** Local date, goal snapshot, entries/items, derived summary.
- **Loading state:** Per-date skeleton preserving date controls.
- **Empty state:** Zero totals and clear Add Food action.
- **Error state:** Retry load; mutation error restores/retains prior state and avoids duplicates.
- **Validation rules:** Group by explicit user-local date and ordinal meal/Snack invariant; sum immutable snapshots after mutations; confirm deletes and restore UI state on failed deletion; do not treat over-target totals as errors.
- **Accessibility considerations:** Semantic section headings, edit/delete labels include item name, totals available as text.

## 13. Log Weight

- **Purpose:** Add or edit a body-weight measurement.
- **Main content:** Weight in kg, measurement date/time, optional note, example 67.4 kg.
- **Primary action:** Save weight.
- **Secondary actions:** Cancel, delete existing entry with confirmation.
- **Navigation destination:** Progress Analytics or origin.
- **Required data:** Numeric weight kg and measured timestamp; optional note.
- **Loading state:** Restore existing entry when editing.
- **Empty state:** Current date/time and blank weight.
- **Error state:** Inline validation or retryable save error preserving input.
- **Validation rules:** Finite positive plausible kg value; valid timestamp not unreasonably future; store number, not unit string.
- **Accessibility considerations:** Decimal keyboard hint, explicit kg label, error focus, adequate stepper targets if used.

## 14. Progress Analytics

- **Purpose:** Explain progress toward the weight goal and nutrition adherence.
- **Main content:** Current 67.4 kg versus target 60 kg, range selector, accessible weight trend and calorie/macro summaries.
- **Primary action:** Log weight.
- **Secondary actions:** Change range, inspect point, open goal settings.
- **Navigation destination:** Log Weight or Profile and Settings.
- **Required data:** Weight entries, active/historical goals, daily summaries, timezone.
- **Loading state:** Chart skeleton with range controls stable.
- **Empty state:** Explain that at least one/two measurements are needed and offer Log Weight.
- **Error state:** Retry; do not imply a trend from unavailable data.
- **Validation rules:** Sort timestamps, label units/ranges, avoid misleading interpolation or medical conclusions.
- **Accessibility considerations:** Text/table alternative for charts, distinguish series beyond color, keyboard-accessible data points.

## 15. Profile and Settings

- **Purpose:** Manage identity, body inputs, goals, preferences, privacy, and session.
- **Main content:** Alex Morgan example profile, current/target weights, activity, plan summary, units, account/privacy links.
- **Primary action:** Save changed settings.
- **Secondary actions:** Recalculate goal, sign out, request account/data deletion.
- **Navigation destination:** Return to prior top-level screen; sign-out goes to Welcome.
- **Required data:** Profile, active goal, preferences, auth state.
- **Loading state:** Section skeleton; do not show stale values as saved.
- **Empty state:** Prompt completion of missing profile fields.
- **Error state:** Section-specific save failure preserves edits; auth-sensitive actions require reauthentication if needed.
- **Validation rules:** Same body/goal rules as onboarding; preview recalculation before applying; sign-out clears local private state.
- **Accessibility considerations:** Grouped headings, switch semantics and state labels, confirmation dialogs, clear focus after save/error.
