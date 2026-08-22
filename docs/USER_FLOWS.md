# User Flows

## Primary flows

1. **First launch and onboarding:** Welcome -> Choose Nutrition Focus and Subgoal -> Body Details -> Activity Level and optional resistance-frequency context -> Daily Plan -> Email Sign Up -> six-digit signup OTP -> transactional persistence -> Today Dashboard. Persistence failure keeps the authenticated session and offers retry.
2. **Returning login:** restore session -> query onboarding completion -> Today when complete or onboarding start when incomplete. Signed-out users may use Welcome -> Email Sign In. Unconfirmed users can reopen OTP and resend.
3. **Manual food logging:** Dashboard/Diary -> Add Food Method -> owner-recents or accent/alias-aware Food Search -> Food Details and Serving -> choose grams/portion, Meal 1-8 or Snack, and allowed diary date -> trusted snapshot save -> refreshed Diary totals.
4. **AI image confirmation:** Add Food Method -> Camera Meal Capture/upload -> processing -> AI Meal Review -> edit/remove/add items and servings -> confirm -> Diary. Never save unconfirmed analysis.
5. **Diary editing:** Daily Diary -> choose entry -> edit food/portion/grams/optional local consumed time, move between Meal 1-8 or Snack, or change to an allowed date -> trusted snapshot replacement -> refresh totals. Delete requires confirmation, blocks duplicate submit, preserves/restores the entry on confirmed failure, and reconciles with the server after an ambiguous timeout.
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

## Milestone 3C runtime behavior

- Session bootstrap renders loading before routing and prevents a Welcome flash.
- Signed-out users cannot enter shell routes; completed users skip auth/onboarding; incomplete users return to onboarding. OTP requires a pending email.
- Signup retains only pending email in memory. Passwords are cleared after submit; OTP values are cleared after verification or invalid/expired failure.
- Sign Out clears auth and onboarding state and returns to Welcome.

## Milestone 4A designed behavior

- Every date displays virtual Meal 1, Meal 2, Meal 3, and Snack slots. Users may
  add Meal 4-8; empty slots never create rows and meal numbers do not imply time.
- The approved creation/move window is local today through the previous 365
  local dates; future dates and bulk historical import are excluded. Older
  entries remain visible and may be edited at their existing `diary_date`, but
  cannot move outside the current window. The client owns the exact local check;
  until a verified IANA timezone exists, the RPC's UTC one-day safety envelope
  is not treated as exact local-date enforcement.
- Each row keeps server-generated `logged_at`. Optional `consumed_time` is the
  user-entered local wall-clock time for `diary_date`; it never changes grouping,
  implies a meal number, derives from `logged_at`, or converts after a timezone
  change.
- Catalog search is case/accent/alias-aware. Empty search shows owner-only recent
  foods derived from logs; ranking never combines another user's history or
  private foods.
- Catalog logging reloads curated nutrition at the trusted boundary. Private
  foods are visibly Custom and are normalized/validated before use. Both paths
  create immutable snapshots and use duplicate-safe mutations.
- Empty diary displays zero snapshot totals and the four default slots. Partial
  and over-target progress remains neutral; Milestone 4 never subtracts activity
  calories.
- Network failure preserves the local draft and offers retry. Refresh reloads
  persisted entries; no offline mutation queue is promised in the MVP.
- Delete requires confirmation and has no timed Undo in the MVP. Duplicate
  submits are blocked; confirmed failure keeps/restores the item with retry, and
  timeout triggers server reconciliation through idempotent not-found semantics.
