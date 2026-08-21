# Project-wide Acceptance Criteria

- The app compiles for Flutter Web with no critical analyzer issues and all tests passing.
- Main flows are usable, not merely visually similar to references.
- Nutritional calculations are deterministic and covered by unit tests.
- AI failure, invalid output, quota exhaustion, or camera unavailability never prevents manual logging.
- Authentication and database policies isolate every user's private data.
- No secret is present in Flutter code, assets, logs, repository history, or web/Android builds.
- Empty, loading, validation, and recoverable error states exist for data-driven screens.
- UI follows approved tokens and implements keyboard access, semantics, focus visibility, touch targets, and contrast basics.
- Android build and device verification are required before final submission.
- A screen is not complete based only on visual similarity; behavior, data, validation, accessibility, responsiveness, tests, and failure handling must also pass.

## Milestone 2 acceptance evidence

- Welcome, two-level Goal, Body, Activity, Daily Plan, Email Sign Up, and Email Sign In are connected with typed local state and guarded onboarding routes.
- Body fields enforce conditional/optional target-weight rules and reject blank-required, non-finite, negative, out-of-range, and wrong-direction values without losing valid input.
- The pure calculator and state controller are covered independently from widgets; UI code performs no calorie or macro arithmetic.
- Calculator v2 covers six subgoals, distinct plan-family adjustments/macros, lower boundaries, protein cap visibility, and final-only rounding.
- Widget tests cover focus/subgoal disclosure, resistance context, account gate, honest auth forms, validation, back/data retention, direct-route recovery, keyboard inset, responsive viewports, and existing shell behavior.
- Daily Plan cannot complete onboarding or enter Today until real authentication and persistence exist; guest/skip actions are absent.
- Authentication, persistence, Supabase, Gemini, food data, and production Today content remain explicitly outside this milestone.

## Milestone 3C acceptance evidence

- Real Supabase email/password gateway calls replace presentation-only notices.
- Confirm Email remains enabled; six-digit signup OTP verify/resend uses a local 60-second cooldown and requires a real session before persistence.
- Typed bootstrap/session state guards protected, public, onboarding, and OTP routes.
- The existing calculator v2 result maps explicitly to one transactional RPC payload with no client user ID; Today is reached only after persistence succeeds.
- Missing configuration renders a safe deterministic setup screen; tests use fakes and make no network calls.
- The RPC migration was manually applied to the development project; its 9/9 preflight and 12/12 postflight checks passed.
- The idempotency-hardening migration was manually applied successfully; its 10/10 preflight and 10/10 postflight checks passed. A transaction-based runtime test proved identical calls preserve row counts and all completion/calculation/audit timestamps, while changed payloads update only affected nutrition rows; the test transaction ended with rollback.
- Real development signup, six-digit `OtpType.signup` verification through Mailtrap Sandbox, transactional persistence, Today navigation, and refresh-time session restoration passed without a Welcome flash or Flutter exception.
- Auth HTTP 5xx/`unexpected_failure` renders sanitized server-error copy and cannot expose SMTP/TLS details; only a pre-response client fetch failure renders the connection message.
- Supabase Email OTP Length, confirmation template copy, Flutter validation, and tests remain aligned to six digits.
- Production SMTP/domain configuration and real-inbox delivery remain deferred and are not covered by this development acceptance evidence.
