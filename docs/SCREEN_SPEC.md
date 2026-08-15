# Screen Specification

These are the 15 approved critical-flow screens in fixed order. Mock-display values are Alex Morgan, 1,860 kcal, protein 120 g, carbohydrate 210 g, fat 60 g, current weight 67.4 kg, and target weight 60 kg. They illustrate UI only and must never be hardcoded into business logic.

## 1. Welcome and Authentication

- **Purpose:** Create or access an account.
- **Main content:** Brand, value statement, sign-up/sign-in modes, email and password fields.
- **Primary action:** Continue with the selected authentication mode.
- **Secondary actions:** Switch mode, forgot password, view terms/privacy.
- **Navigation destination:** New users go to Choose Goal; complete profiles go to Today Dashboard.
- **Required data:** Mode, email, password, consent where required.
- **Loading state:** Disable submit and announce authentication progress.
- **Empty state:** Initial form with no credentials.
- **Error state:** Generic authentication/network message with retry; never reveal account existence.
- **Validation rules:** Trim/lowercase email for comparison, valid email shape, nonempty policy-compliant password, consent required for sign-up.
- **Accessibility considerations:** Persistent labels, password visibility semantics, keyboard submit/order, announced errors.

## 2. Choose Goal

- **Purpose:** Select lose, maintain, or gain weight intent.
- **Main content:** Clearly described, mutually exclusive goal cards.
- **Primary action:** Continue.
- **Secondary actions:** Back, learn how targets work.
- **Navigation destination:** Body Details.
- **Required data:** Selected goal type; target weight when the choice requires it (example 60 kg).
- **Loading state:** Restore saved choice with a short progress indicator.
- **Empty state:** No option selected and Continue disabled.
- **Error state:** Inline restore/save failure with retry.
- **Validation rules:** Exactly one goal; target is numeric, plausible, and expressed in kg.
- **Accessibility considerations:** Radio semantics, text selection indicator beyond color, 44 px targets.

## 3. Body Details

- **Purpose:** Gather inputs needed for evidence-based energy equations.
- **Main content:** Birth date/age input, equation sex input, height, current weight (example 67.4 kg), unit explanation.
- **Primary action:** Continue.
- **Secondary actions:** Back, explain why data is needed.
- **Navigation destination:** Activity Level.
- **Required data:** Birth date, equation input, height cm, weight kg.
- **Loading state:** Restore profile values and disable submission.
- **Empty state:** Blank labeled fields with examples.
- **Error state:** Field-level validation or save error without losing input.
- **Validation rules:** Numeric finite positive values within documented plausible ranges; valid past birth date; no formatted unit strings in domain values.
- **Accessibility considerations:** Correct input types, units in labels, error association, no identity assumption from equation input.

## 4. Activity Level

- **Purpose:** Select the activity multiplier used for TDEE.
- **Main content:** Ordered levels with concrete lifestyle descriptions and multiplier disclosure/help.
- **Primary action:** Calculate my plan.
- **Secondary actions:** Back, methodology details.
- **Navigation destination:** Daily Calorie Plan.
- **Required data:** One activity-level enum.
- **Loading state:** Restore selection or calculate target with progress feedback.
- **Empty state:** No level selected.
- **Error state:** Calculation/save failure with retry.
- **Validation rules:** Exactly one supported enum; do not infer exercise records.
- **Accessibility considerations:** Radio-group semantics, readable descriptions, selection not color-only.

## 5. Daily Calorie Plan

- **Purpose:** Explain and confirm calculated daily targets.
- **Main content:** Example 1,860 kcal, protein 120 g, carbohydrate 210 g, fat 60 g; goal summary and calculation disclaimer.
- **Primary action:** Accept plan.
- **Secondary actions:** Back/edit inputs, view calculation details.
- **Navigation destination:** Today Dashboard.
- **Required data:** Profile, goal, activity, formula version, calculated targets.
- **Loading state:** Skeleton for target cards.
- **Empty state:** Prompt to complete missing onboarding inputs.
- **Error state:** Calculation error with return-to-input action.
- **Validation rules:** Deterministic finite positive targets; macros and displayed units use consistent rounding.
- **Accessibility considerations:** Logical reading order, text alternatives to charts, values not distinguished by color alone.

## 6. Today Dashboard

- **Purpose:** Show today's status and fastest logging actions.
- **Main content:** Greeting for Alex Morgan, consumed/remaining calories against 1,860 kcal, macro progress against 120/210/60 g, meals, latest weight.
- **Primary action:** Add food.
- **Secondary actions:** Open diary, scan meal, log weight, change date.
- **Navigation destination:** Add Food Method or selected top-level screen.
- **Required data:** User display name, local date, active targets, daily summary, meal entries, latest weight.
- **Loading state:** Stable skeleton layout.
- **Empty state:** Zero consumption with helpful Add Food action, never fake meals.
- **Error state:** Retryable summary error while navigation/manual logging remains available.
- **Validation rules:** Remaining values derive from totals; allow over-target display; date respects user timezone.
- **Accessibility considerations:** Progress has semantic text, headings structure sections, cards support keyboard focus.

## 7. Add Food Method

- **Purpose:** Choose manual search, image analysis, custom food, or custom meal.
- **Main content:** Method cards with cost/AI estimate context where relevant.
- **Primary action:** Select a method.
- **Secondary actions:** Close/back.
- **Navigation destination:** Food Search, Camera Meal Capture, or future custom editor in approved scope.
- **Required data:** Target date and meal type context.
- **Loading state:** Not normally data-dependent; quota status may load independently.
- **Empty state:** All locally available methods remain visible.
- **Error state:** AI unavailable/quota message leaves manual methods enabled.
- **Validation rules:** Preserve meal/date context and prevent unsupported camera selection.
- **Accessibility considerations:** Descriptive button names, icons paired with text, predictable focus after modal opens.

## 8. Food Search

- **Purpose:** Find verified, curated, or user-created foods.
- **Main content:** Search field, recent items, filters, paginated result list with source/brand and per-serving preview.
- **Primary action:** Select a result.
- **Secondary actions:** Clear/filter search, create custom food, back.
- **Navigation destination:** Food Details and Serving.
- **Required data:** Query, locale, result provenance, serving preview, pagination cursor.
- **Loading state:** Debounced search indicator/skeleton; retain query.
- **Empty state:** No matches with spelling guidance and custom-food action.
- **Error state:** Network/retry message with recent/local options when available.
- **Validation rules:** Trim query, minimum useful query before remote search, prevent stale responses replacing newer results.
- **Accessibility considerations:** Search label, result count announcement, keyboard list navigation, source conveyed in text.

## 9. Food Details and Serving

- **Purpose:** Choose serving/quantity and preview deterministic nutrients before logging.
- **Main content:** Food identity/source, serving selector, quantity or grams, calorie/macronutrient preview, meal/date.
- **Primary action:** Add to diary.
- **Secondary actions:** Change meal/date, edit custom food, cancel.
- **Navigation destination:** Daily Diary or originating dashboard.
- **Required data:** Food, serving options, grams conversion, quantity, target meal/date.
- **Loading state:** Load full food/servings with submit disabled.
- **Empty state:** If no named serving exists, default to grams.
- **Error state:** Unavailable food/save failure preserves choices.
- **Validation rules:** Quantity and grams finite and > 0; nutrients scale from verified per-100-g values with consistent rounding.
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
- **Main content:** Date picker, daily target/total, sections by meal, item nutrients, daily macros.
- **Primary action:** Add food.
- **Secondary actions:** Edit/delete entry, change date, copy supported meal later only if specified.
- **Navigation destination:** Add Food Method, Food Details, or Today Dashboard.
- **Required data:** Local date, goal snapshot, entries/items, derived summary.
- **Loading state:** Per-date skeleton preserving date controls.
- **Empty state:** Zero totals and clear Add Food action.
- **Error state:** Retry load; mutation error restores/retains prior state and avoids duplicates.
- **Validation rules:** Group by user-local date/meal; recalculate after mutations; confirm destructive deletes.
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
