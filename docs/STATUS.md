# Project Status

- Current milestone: **3C — Supabase authentication and transactional onboarding persistence**.
- Branch: `feat/milestone-3-auth-persistence` from master `dafe378d47408e22a342e478e8efc8a3e356fe41`.
- The 3B core migration was manually applied. Trigger creation, 21/21 postflight checks, two-user RLS isolation, and cascade cleanup passed.
- Flutter now has safe compile-time Supabase configuration, injected auth/persistence gateways, email/password signup/sign-in, signup OTP verification/resend, session restoration, route guards, persistence retry, and sign-out.
- Explicit snake-case serialization uses the existing calculator v2 output and never sends a user ID.
- The forward-only `complete_nutrition_onboarding` RPC migration is **not applied**. It performs idempotent nutrition upserts and completion-last in one transaction and removes direct authenticated write paths.
- `supabase_flutter` was resolved through Flutter tooling. `config/dev.example.json` is empty; the real `config/dev.json` is ignored.
- Development email uses Mailtrap Email Sandbox. SMTP credentials are dashboard-only; Confirm Signup uses `{{ .Token }}`; sandbox mail does not reach real recipient inboxes.
- Real Flutter/Supabase/SMTP end-to-end verification is pending local runtime configuration and manual RPC migration application. Production SMTP/domain configuration is deferred.
- Account deletion/reset, password reset, social/magic-link auth, food/AI features, long-term fitness modules, and Android runtime verification remain out of scope.
