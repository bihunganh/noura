# Project Status

- Current milestone: **3B — Supabase schema and RLS design**
- Branch: `feat/milestone-3-supabase-schema` from the merged Milestone 2 master.
- Supabase project: `noura-dev` exists in Southeast Asia (Singapore); Email and Confirm Email are enabled. No key or credential is stored by this patch.
- Schema: one canonical migration designs the dependency chain `auth.users` -> `profiles` -> `nutrition_profiles` -> `nutrition_targets`, with constraints/cascades, timestamp/auth triggers, existing-user ID backfill, RLS, and grants.
- Security: eight owner-scoped policies and column-level least-privilege grants restrict authenticated writes; anon/public access and direct client DELETE are absent; profile creation and system audit timestamps remain server-owned; trigger functions are not client-callable.
- Migration state: **not applied** to the remote project, not parser/runtime-validated, and not linked through Supabase CLI.
- Runtime state: Flutter has no Supabase package/configuration, auth request, session, repository, network persistence, or completion write. The existing presentation-only auth notice remains unchanged.
- Serialization: snake-case database values are documented, but no Flutter serializer has been implemented yet.
- Atomicity: future integration must upsert nutrition profile and target before updating `onboarding_completed_at`; partial rows are not completed onboarding. No transactional RPC exists yet.
- Validation scope: static SQL/security review plus unchanged Flutter format/analyze/test gates. Runtime PostgreSQL/RLS verification requires the separately approved two-user plan after migration application.
- Local validation: deterministic static SQL/security assertions, Dart format,
  Flutter analyze, all 66 tests, and `git diff --check` pass. PostgreSQL
  parser/runtime and Supabase validation remain unavailable.
- Dependencies: no package, CLI, generated Supabase config, `.env`, seed, or credential is added.
- Deferred: migration review/apply, two-user RLS tests, Flutter auth/persistence, controlled account deletion/onboarding reset, food logging/database, AI recognition, later health/fitness modules, and Android verification.
- Next step: review the migration, then approve a separate manual apply and runtime RLS test step. Do not begin Flutter integration before that evidence exists.
