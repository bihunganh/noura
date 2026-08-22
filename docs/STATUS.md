# Project Status

- Milestone **4A - Food Logging Product and Data Design** is complete on
  `feat/milestone-4-food-logging` from master
  `e8ad6386a99c5070d3ee7befd08681a98376d149`. Milestone 4B runtime/schema work
  has not started. The product review patch finalizes the remaining MVP policy
  decisions before 4B contract implementation.
- The 3B core migration was manually applied. Trigger creation, 21/21 postflight checks, two-user RLS isolation, and cascade cleanup passed.
- Flutter now rejects server-side Supabase keys, safely handles auth-stream errors with retry, discards stale session-resolution results by generation and expected user, preserves allow-listed protected deep links through bootstrap, and stops OTP cooldown timers when verification is abandoned or completed.
- Explicit snake-case serialization uses the existing calculator v2 output and never sends a user ID.
- The forward-only `complete_nutrition_onboarding` RPC migration was manually applied on 2026-08-21. RPC preflight passed 9/9 and postflight passed 12/12; function ownership, `SECURITY DEFINER`, empty `search_path`, authenticated-only execute, RLS, three owner SELECT policies, revoked direct writes, and the four existing triggers were verified.
- `20260822000100_harden_onboarding_rpc_idempotency.sql` was manually applied successfully to the development project. Its preflight passed 10/10, its postflight passed 10/10, and its transaction-based runtime idempotency verification passed before rolling back all test changes. Identical retries preserved row counts plus completion, calculation, and audit timestamps; a changed payload updated only the affected nutrition rows and timestamps.
- `supabase_flutter` was resolved through Flutter tooling. `config/dev.example.json` is empty; the real `config/dev.json` is ignored.
- Development email uses Mailtrap Email Sandbox at `sandbox.smtp.mailtrap.io:2525`. SMTP username/password are dashboard-only; Confirm Signup uses `{{ .Token }}`; Supabase Email OTP Length, template copy, Flutter validation, and tests remain aligned to six digits. Sandbox mail does not reach real recipient inboxes.
- Real development signup, Mailtrap OTP capture, `OtpType.signup` verification, transactional persistence with matching Daily Plan values, Today navigation, and refresh-time session restoration passed without a Welcome flash or Flutter exception.
- Auth logs diagnosed a port-465 TLS mismatch and invalid SMTP credentials during setup. Auth HTTP 5xx/`unexpected_failure` now receives sanitized server-error copy instead of the connection message; real pre-response fetch failures retain the connection copy.
- Current repository validation passes formatting, analysis with zero issues,
  all 120 tests, and the existing Milestone 3C Flutter Web build evidence.
- Production SMTP/domain configuration and real-inbox delivery remain deferred; this development verification is not a production-readiness claim.
- Account deletion/reset, password reset, social/magic-link auth, food/AI runtime features, long-term fitness modules, and Android runtime verification remain out of scope.
- Milestone 4A selects separate curated and private-food domains, Meal 1-8 plus
  Snack without empty meal rows, immutable per-entry snapshots, recent foods
  derived from owner logs, and trusted snapshot-calculation RPCs. It defines only
  documentation: no Flutter source/test/dependency, SQL migration, Supabase
  connection, or catalog record is added.
- Food-data strategy targets approximately 40 Vietnamese, 30 Western, and 30
  fitness/basic records with source/version/review metadata. Exact counts may
  vary after duplicate/source review and do not block 4B; a complete manifest and
  item-level source review are required before 4C import. USDA FDC is a future
  server-side CC0 source; Open Food Facts/barcode use and its ODbL review are
  deferred. NIN/FAO are candidate/cross-check references only until explicit
  reuse permission exists; mixed dishes use reproducible versioned NOURA recipes
  derived from eligible ingredient records.
- The approved diary contract permits local today and the previous 365 dates for
  creation/moves, retains and allows in-place content edits to older entries,
  rejects future dates, and has no bulk historical import. Without a verified
  IANA timezone, RPCs use a UTC one-day safety envelope rather than claiming
  exact local-date enforcement. Optional `consumed_time` is local wall-clock
  input independent of server `logged_at`.
- MVP delete requires confirmation, duplicate-submit protection, failure
  restoration/retry, timeout reconciliation, and idempotent not-found RPC
  semantics. Timed Undo/restore RPC remains a future enhancement.
- Next step: begin 4B schema/security design as a separate forward-only migration
  task. Genuine remaining reviews are exact schema/RPC implementation details,
  the complete pre-4C manifest and per-item source outcome, and production
  barcode/API integration outside the MVP. Do not begin catalog import or
  Flutter food UI before the corresponding acceptance gates pass.
