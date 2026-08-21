# Project Status

- Current milestone: **3C — Supabase authentication and transactional onboarding persistence**.
- Branch: `feat/milestone-3-auth-persistence` from master `dafe378d47408e22a342e478e8efc8a3e356fe41`.
- The 3B core migration was manually applied. Trigger creation, 21/21 postflight checks, two-user RLS isolation, and cascade cleanup passed.
- Flutter now rejects server-side Supabase keys, safely handles auth-stream errors with retry, discards stale session-resolution results by generation and expected user, preserves allow-listed protected deep links through bootstrap, and stops OTP cooldown timers when verification is abandoned or completed.
- Explicit snake-case serialization uses the existing calculator v2 output and never sends a user ID.
- The forward-only `complete_nutrition_onboarding` RPC migration was manually applied on 2026-08-21. RPC preflight passed 9/9 and postflight passed 12/12; function ownership, `SECURITY DEFINER`, empty `search_path`, authenticated-only execute, RLS, three owner SELECT policies, revoked direct writes, and the four existing triggers were verified.
- `20260822000100_harden_onboarding_rpc_idempotency.sql` is a new, unapplied forward-only migration. It preserves all three rows' audit timestamps, completion time, and calculation time on identical retries while updating affected nutrition rows for genuinely changed values. Static contract tests cover its signature, trust boundary, grants, conditional conflicts, and completion guard.
- `supabase_flutter` was resolved through Flutter tooling. `config/dev.example.json` is empty; the real `config/dev.json` is ignored.
- Development email uses Mailtrap Email Sandbox at `sandbox.smtp.mailtrap.io:2525`. SMTP username/password are dashboard-only; Confirm Signup uses `{{ .Token }}`; Supabase Email OTP Length, template copy, Flutter validation, and tests remain aligned to six digits. Sandbox mail does not reach real recipient inboxes.
- Real development signup, Mailtrap OTP capture, `OtpType.signup` verification, transactional persistence with matching Daily Plan values, Today navigation, and refresh-time session restoration passed without a Welcome flash or Flutter exception.
- Auth logs diagnosed a port-465 TLS mismatch and invalid SMTP credentials during setup. Auth HTTP 5xx/`unexpected_failure` now receives sanitized server-error copy instead of the connection message; real pre-response fetch failures retain the connection copy.
- Production SMTP/domain configuration and real-inbox delivery remain deferred; this development verification is not a production-readiness claim.
- Account deletion/reset, password reset, social/magic-link auth, food/AI features, long-term fitness modules, and Android runtime verification remain out of scope.
