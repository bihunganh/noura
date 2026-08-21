# Decision Log

| Decision | Rationale / consequence |
|---|---|
| Flutter Web first; Android final | Fast iteration now; Android verification remains mandatory. |
| Pin Flutter 3.44.2 and Dart 3.12.2 until reviewed | Avoid unplanned toolchain drift. |
| Dark blue visual direction | Matches the approved premium, youthful identity. |
| International database with stronger Vietnamese coverage | Vietnamese coverage differentiates but does not restrict scope. |
| Supabase backend | Planned Auth, PostgreSQL, Storage, and Edge Functions. |
| Gemini through authenticated Edge Functions | No direct client call or exposed private key. |
| Hybrid AI plus verified nutrition data | AI recognizes food; verified records and deterministic math provide nutrition. |
| User confirmation is required for AI output | Estimates are editable before diary persistence. |
| Manual logging is always available | AI outages or quota limits cannot block logging. |
| No model training from scratch for MVP | Evaluation and integration are feasible for one developer. |
| Final Android application ID is TBD | Flutter's temporary default is retained; change it before release without inventing domain ownership. |
| Android device strategy is TBD | Choose physical or cloud device before Milestone 10. |
| Paid Gemini billing needs explicit approval | Never enable billing automatically. |
| Riverpod holds Milestone 2 onboarding state in memory | Typed immutable state keeps widgets free of nutrition math and leaves a replaceable boundary for future persistence; refresh intentionally resets the flow. |
| Daily Plan Calculator v2 separates two plan families | Weight management keeps balanced 45/25/30 macros; muscle/body-composition uses goal-specific protein, 25% fat, carbohydrate remainder, and an exposed 30%-of-calories protein cap. |
| Nutrition goal uses focus plus typed subgoal | `NutritionFocus` is paired with exactly one `WeightGoal` or `BodyCompositionGoal`; focus changes clear incompatible state instead of using a six-value mega enum. |
| Resistance-training frequency is context, not expenditure | It is required for body-composition onboarding but never changes the TDEE multiplier or adds calories a second time. |
| Equation input is separate from identity | Milestone 2 offers female and male equation constants only; it does not infer gender identity or invent an unsupported third formula. |
| Email auth UI is an honest account gate | Daily Plan opens Sign Up and Welcome opens Sign In; valid forms show a development notice, never fake success or open Today, and passwords remain only in disposed form controllers. |
| NOURA v1 has no guest mode | Onboarding completion waits for real Supabase authentication and profile/plan persistence. |
| Ordered migration SQL is the canonical schema source | Milestone 3B stores reviewable SQL under `supabase/migrations`; no CLI init, remote link, or SQL execution occurs in the design step. Applied migrations are immutable and later changes require a new migration. |
| Public auth profile is minimal | `profiles.id` references `auth.users(id)` with cascade. A minimal security-definer trigger copies only the UUID; email, password, tokens, and user metadata remain in Supabase Auth. |
| Nutrition persistence uses one current input and dependent target | `nutrition_profiles` and `nutrition_targets` are one-row-per-user MVP tables. A target references its nutrition profile so it cannot outlive or exist without its source inputs. Target history is deferred to a later migration instead of being invented now. |
| Database constraints mirror the typed onboarding contract | Approved snake-case strings, exclusive focus/subgoal pairing, resistance context, numeric ranges, and lose/gain target direction are enforced independently of the future Flutter serializer. |
| Superseded 2026-08-21: initial account ownership used column grants plus RLS | Historical 3B state used eight owner-scoped read/write policies and column grants while the transactional boundary was still under review. The applied 3C RPC migration removed all five direct-write policies and authenticated write grants; clients now retain owner SELECT only. Account deletion/reset still requires a future controlled backend flow. |
| Superseded 2026-08-21: Flutter would write onboarding completion last | Historical 3B planning required ordered retry-safe client calls and explicitly did not call them a transaction. The applied 3C RPC now owns both nutrition upserts and the completion update in one transaction; Flutter cannot write those tables or the completion column directly. |
| Superseded 2026-08-21: transactional onboarding RPC was deferred | This accurately recorded the 3B gate: an RPC could be added only after base-schema application and runtime RLS testing. Those prerequisites passed, and the later 3C migration was applied and runtime-verified. |
| Email/password auth uses in-app signup OTP | Confirm Email stays enabled. Supabase Email OTP Length, Confirm Signup template copy using `{{ .Token }}`, Flutter validation, and tests stay aligned to exactly six digits. Flutter uses signup OTP type and never uses magic links. Mailtrap Sandbox at `sandbox.smtp.mailtrap.io:2525` captures development mail; production delivery remains deferred. |
| Compile-time publishable configuration | `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY` come from ignored Dart defines and are trimmed before use. Current `sb_publishable_...` keys and legacy JWTs whose decoded role is `anon` are accepted; malformed JWTs, `service_role` JWTs, and `sb_secret_...` keys are rejected without exposing key material. Missing/invalid values render a safe setup screen; SMTP and server secrets never enter Flutter. |
| Session state owns route access | Bootstrap, signed-out, incomplete, complete, and recoverable-failure states drive GoRouter. A completed restored session returns only to an exact allow-listed protected internal path; signed-out and incomplete sessions discard that intent. Public/auth/onboarding entry still sends completed users to Today. |
| Transactional onboarding RPC is the only write boundary | The forward-only migration uses a narrowly granted `SECURITY DEFINER` function, `search_path = ''`, and `auth.uid()` only. It revokes direct completion/nutrition writes and preserves owner SELECT. Manual development application passed 9/9 preflight, 12/12 postflight, and real transactional onboarding persistence. |
| Auth errors are classified by response evidence before message text | In the installed GoTrue client, `AuthRetryableFetchException` without a status represents a pre-response fetch failure, while Auth HTTP 5xx carries a status; `unexpected_failure` is also server-side. Only the former receives connection copy. Server failures receive sanitized operation-appropriate copy so SMTP/TLS/provider details are never shown. |
| Identical onboarding RPC retries must be observably idempotent | The applied `20260822000100_harden_onboarding_rpc_idempotency.sql` replaces the function without changing its signature or trust boundary. Conflict updates run only for distinct business values, completion updates only from null, and `calculated_at` advances only when target values change. Its 10/10 preflight, 10/10 postflight, and rollback-based runtime verification passed, confirming identical retries preserve all audit/completion/calculation timestamps. |

Private service keys, including Gemini, USDA private credentials if applicable, and Supabase server secrets, belong in managed backend secrets—not Flutter source, assets, `.env.example`, or builds.
