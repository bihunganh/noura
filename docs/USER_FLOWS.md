# User Flows

## Primary flows

1. **First launch and onboarding:** Welcome -> sign up -> Choose Goal -> Body Details -> Activity Level -> calculated Daily Calorie Plan -> confirm -> Today Dashboard. Save progress only to the authenticated account; validate each step and permit back navigation without losing entered values.
2. **Returning login:** Welcome -> sign in -> restore session/profile/goals -> Today Dashboard. Expired sessions return safely to sign-in.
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

- The implemented first-launch path is Welcome -> Choose Goal -> Body Details -> Activity Level -> Daily Plan -> Today.
- Sign In displays a development notice because authentication is not connected.
- Back navigation retains the current in-memory onboarding values, and editing a calculated input recalculates the plan.
- A direct onboarding URL redirects to the earliest incomplete step rather than showing an invalid plan.
- Accepting the plan marks onboarding complete only in memory. Browser refresh starts again at Welcome; account persistence remains deferred.
