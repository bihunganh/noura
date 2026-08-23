# Project Status

- Milestone **4B2a - Food Search and Custom-Food RPCs** is implemented on
  `feat/milestone-4b-food-rpcs` from master
  `f94df8bcafa2b4954cd9db2b05c53faaa6b50ab2`. The 4B1 schema migration and new
  `20260823000100_create_food_search_and_user_food_rpcs.sql` migration are both
  created but unapplied. PostgreSQL/Supabase runtime verification and 4B2b
  food-log mutation RPCs remain pending.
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
  all 148 tests (including 33 migration static tests), Flutter Web build, and the
  Wasm dry run.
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
- 4B1 defines eight empty food tables, 14 explicit query/FK indexes in addition
  to constraint-backed indexes, two internal normalization helpers, six
  normalization triggers, six updated-at triggers, seven SELECT-only policies,
  seven authenticated SELECT grants, and zero client write grants/policies. The
  catalog remains empty and the exact manifest remains pending 4C.
- The 4B1 review patch restricts catalog sources to `usda_fdc`, `noura_recipe`,
  and `manufacturer_label`; makes recipe/USDA provenance consistent; requires
  non-null log source snapshots; pairs portion provenance; adds the missing
  catalog-food FK index; and caps receipt JSON objects at 16 KiB.
- Static migration tests now contain 33 checks and pin all five migration hashes.
  The 4B2a checks now isolate each function and assert its security/ACL boundary,
  branch-local owner filters, ordering, normalized-input guards, version checks,
  and receipt behavior while preserving the 4B1 canonical hash. They remain
  supporting evidence and do not prove SQL parsing, advisory-lock concurrency,
  `unaccent` behavior, RLS isolation, or runtime constraint behavior.
- The 4B2a review patch aligns source-neutral ranking, rejects normalized-empty
  searchable mutation text before locking, documents anon `42501` versus the
  body-only `28000` defense, and expands two-session race, pagination, and query-
  plan coverage. Next step is the separately approved transactional two-user
  runtime plan, then 4B2b food-log mutation/snapshot RPCs in a
  later migration. Do not apply either food migration without explicit approval,
  and do not begin catalog import or Flutter food UI before their gates pass.
