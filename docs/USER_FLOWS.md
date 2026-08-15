# User Flows

## Primary flows

1. **First launch and onboarding:** Welcome -> Choose Nutrition Focus and Subgoal -> Body Details -> Activity Level and optional resistance-frequency context -> Daily Plan -> Email Sign Up -> authenticated persistence -> Today Dashboard. Validate each step and permit back navigation without losing entered values.
2. **Returning login:** Welcome -> Email Sign In -> restore persisted session/profile/goals -> Today Dashboard. Expired sessions return safely to sign-in.
3. **Manual food logging:** Dashboard/Diary -> Add Food Method -> Food Search -> select Food Details and Serving -> choose meal/date/quantity -> save -> refreshed Diary and totals.
4. **AI image confirmation:** Add Food Method -> Camera Meal Capture/upload -> processing -> AI Meal Review -> edit/remove/add items and servings -> confirm -> Diary. Never save unconfirmed analysis.
5. **Diary editing:** Daily Diary -> choose entry -> edit meal/date/item/serving or delete with confirmation -> recalculate summary.
6. **Weight logging:** Dashboard/Profile -> Log Weight -> enter kilograms/date/note -> validate and save -> update latest weight and chart.
7. **Progress review:** Progress Analytics -> choose range -> inspect weight/calorie trends and goal context; explain insufficient data.
8. **Profile/goal changes:** Profile and Settings -> edit body/goal/activity -> preview recalculated targets -> explicitly confirm -> future targets update; preserve historical meaning.

## Failure and alternate flows

- **Authentication failure:** Keep non-password fields where safe, show a generic actionable error, allow retry/password recovery, and do not reveal whether an account exists.
- **Empty diary:** Show selected date, zero totals, and a prominent Add Food action; do not render fake entries.
- **Network failure:** Preserve unsaved input, identify offline/retry state, avoid duplicate writes with idempotency, and offer retry.
- **AI quota exhausted:** Explain reset timing, stop retries, and route directly to manual food search/custom entry.
- **Invalid AI response:** Reject malformed/untrusted fields server-side, record a safe diagnostic/request ID, and offer retry once or manual entry.
- **Camera unavailable on web:** Offer file upload; if unavailable or denied, offer manual food search without blocking.
- **AI unavailable:** Manual search, custom food, and custom meal flows remain fully functional.

## Milestone 2 local-flow behavior

- The implemented path is Welcome -> Goal -> Body -> Activity -> Daily Plan -> presentation-only Email Sign Up.
- Welcome Sign In opens the presentation-only Email Sign In route.
- Valid auth forms display a development notice because Supabase is not connected; no credential is sent, saved, logged, or placed in onboarding state.
- Back navigation retains the current in-memory onboarding values, and editing a calculated input recalculates the plan.
- A direct onboarding URL redirects to the earliest incomplete step rather than showing an invalid plan.
- There is no guest mode. Daily Plan never marks onboarding complete or opens Today; completion waits for real authentication and persistence.
- Browser refresh starts again at Welcome because account persistence remains deferred.
