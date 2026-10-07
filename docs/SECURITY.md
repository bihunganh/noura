# Backend Security Model

## Status

The 3B core migration and initial 3C RPC migration were manually applied to the
development Supabase database. The 3B trigger creation, 21/21 postflight checks,
two-user RLS isolation, and cascade cleanup passed. The 3C RPC preflight passed
9/9 and postflight passed 12/12. Development Flutter/Mailtrap verification passed
for signup, six-digit signup OTP, transactional persistence, Today navigation,
and session restoration. The 2026-08-22 idempotency-hardening migration passed
10/10 preflight, applied successfully, and passed 10/10 postflight. Its
transaction-based runtime idempotency verification passed and rolled back all
test changes. The repository remains unlinked to Supabase CLI.

The Milestone 4B1 food schema and 4B2a/4B2b trusted RPC migrations were applied
and verified through separately approved postflight, sequential, concurrency,
and cleanup scopes. At the recorded 4B runtime-verification boundary the remote
catalog was empty and client direct writes remained denied. Later local Git
curation does not establish current remote row state; no catalog import or
remote verification has occurred. Committed SQL alone must still never be
treated as apply evidence.

## Threat model and trust boundaries

Protected data includes auth ownership, onboarding completion, body inputs,
nutrition goals, calculated energy values, and macro targets. Primary risks are:

- anonymous or cross-account reads and writes;
- a signed-in client spoofing another user's owner ID;
- an update moving a row to another owner;
- accidental public grants or permissive RLS policies;
- credential or sensitive nutrition data exposure in source, builds, or logs;
- an auth trigger failure blocking signup;
- partial onboarding writes being mistaken for completed onboarding.

The Flutter client is untrusted. PostgreSQL constraints enforce data shape,
while grants and RLS enforce account ownership. The publishable Supabase key is
client-safe configuration only when RLS is correct; it is not a substitute for
authorization. Service-role keys, database passwords, provider tokens, and all
private secrets are forbidden in Flutter, repository files, logs, and builds.

## Ownership and RLS matrix

The matrix below records the current applied 3C state. Only the three owner SELECT
policies remain; all five direct write policies were dropped.

All policy expressions compare the authenticated subject from
`(select auth.uid())` with the table's primary owner key.

| Table | SELECT | INSERT | UPDATE | DELETE | Anon/public |
|---|---|---|---|---|---|
| `profiles` | own row | denied | denied | denied | no policy/grant |
| `nutrition_profiles` | own `user_id` | denied | denied | denied | no policy/grant |
| `nutrition_targets` | own `user_id` | denied | denied | denied | no policy/grant |

RLS remains enabled on all three public tables with exactly three owner SELECT
policies. There is no direct authenticated write policy, DELETE policy,
`using (true)`, public profile read, anon policy, or email-based ownership.
Primary owner columns are already indexed because they are primary keys.

## Grants

The following records the current applied 3C grants. The RPC migration revoked
both table- and column-level authenticated writes, then re-granted SELECT only.

- `authenticated` receives table-level SELECT on all three tables.
- No public table grants authenticated INSERT, UPDATE, or DELETE.
- Neither nutrition table grants DELETE. Account deletion and onboarding reset
  require a future controlled backend flow rather than direct client deletion.
- No client grant includes `created_at` or `updated_at`; defaults create these
  values and the `BEFORE UPDATE` triggers own `updated_at` maintenance.
- `anon`, `PUBLIC`, and unnecessary authenticated privileges are revoked before
  the explicit grants.
- No service-role privilege is granted by the migration.
- Direct execute is revoked from `PUBLIC`, `anon`, and `authenticated` for both
  trigger functions.

## Auth profile trigger

`public.handle_new_user()` is a minimal `security definer` trigger function with
an empty `search_path` and a fully-qualified `public.profiles` insert. It copies
only `new.id`, uses `on conflict (id) do nothing`, and never reads email,
password, token, or user metadata. The migration also backfills only IDs for
existing auth users.

Because an `auth.users` trigger failure can block signup, this function has no
dependency on nutrition rows or client input. Development signup verified the
trigger path successfully.

Passwords, email confirmation, sessions, and provider credentials remain owned
by Supabase Auth. They are not duplicated into public tables.

## Data handling

- Never log email/password form contents, body measurements, nutrition inputs,
  targets, tokens, or database errors containing sensitive row values.
- Persist only normalized numeric values and approved enum strings.
- Do not place service-role or database credentials in `.env.example`; backend
  secrets belong in managed server-side secret storage.
- Account deletion is not implemented in Flutter. The schema's auth-user
  cascade is not a complete deletion workflow until product UX, reauthentication,
  storage cleanup, and runtime verification exist.

## Transactional onboarding write boundary

The 3C forward-only migration implements this ordering in one function call:

1. upsert `nutrition_profiles` with retry-safe behavior;
2. upsert `nutrition_targets` with retry-safe behavior;
3. update `profiles.onboarding_completed_at` last, only after both writes succeed.

`complete_nutrition_onboarding` is `SECURITY DEFINER` because authenticated direct
table writes are revoked. Its threat boundary is narrow: `search_path = ''`, fully
qualified objects, identity only from `auth.uid()`, no owner parameter,
unauthenticated rejection, primary-key upserts, completion last, and EXECUTE
revoked from `PUBLIC`/`anon` and granted only to `authenticated`. Any failure rolls
back the function call; database constraints remain the final integrity boundary.

The applied hardening migration preserves the exact function signature and trust
boundary. It adds `IS DISTINCT FROM` conflict guards over persisted
business values, excludes generated `calculated_at` from change detection, and
updates completion only when it is null. It separately checks whether a profile
row exists so an already-completed row is a successful no-op while a missing row
still fails. Identical retries therefore do not fire any `updated_at` trigger.

The client receives only a publishable key. Mailtrap SMTP credentials remain in
the Supabase dashboard and are never requested, logged, or stored in Flutter. The
Confirm Signup template uses `{{ .Token }}`; Mailtrap sandbox mail does not reach
real recipient inboxes.

Mailtrap Sandbox uses `sandbox.smtp.mailtrap.io` on port `2525`; its username and
password must never be documented. Auth logs diagnosed a port-465 TLS mismatch and
invalid SMTP credentials during setup. Raw provider errors remain server-side: Auth
HTTP 5xx or `unexpected_failure` is mapped to safe app copy, while only a
pre-response client fetch failure receives the connection message. Supabase Email
OTP Length, template copy, Flutter validation, and tests must remain aligned to six
digits. Production SMTP/domain configuration and real-inbox delivery are not yet
verified.

## Manual two-user RLS test plan

Perform this only in the separately approved apply/test step:

1. Create and confirm two test auth users, A and B, without placing credentials
   in SQL, source, logs, or documentation.
2. Confirm the auth trigger created exactly one minimal profile for each user.
3. As A, select A's profile; verify B's profile is invisible and all direct
   profile INSERT/UPDATE/DELETE attempts, including completion updates, are denied.
4. As A, invoke the authenticated onboarding RPC and verify its own nutrition
   profile, target, and completion state. Verify every direct nutrition
   INSERT/UPDATE/DELETE attempt is denied, including attempts to write owner or
   audit columns.
5. As A, verify direct deletion of either own nutrition row is denied. Attempt
   reads and writes against B's nutrition rows and attempt to insert/update a
   row with B's `user_id`; every attempt must be denied or return no rows as
   appropriate.
6. Repeat ownership checks as B against A.
7. As anon, verify all reads and writes on all three tables are denied.
8. Attempt invalid focus/subgoal pairs, resistance combinations, numeric ranges,
   non-finite energy values, target directions, blank calculator versions, and
   negative targets/macros; verify named constraints reject them.
9. Verify updating a row changes `updated_at`, while direct calls to trigger
   functions remain unavailable to clients.
10. In an approved disposable-user test using the future controlled backend
    deletion flow, verify auth-user deletion cascades through all three public
    rows without exposing unrelated users.

Record results before claiming RLS or trigger security is runtime-verified.

## Completed idempotency-hardening runtime verification

The approved 2026-08-22 runtime check executed in a transaction and ended with
rollback. The SQL Editor reported success with no rows returned and no assertion
or exception.

- The first call with values matching current persisted business data preserved
  all three row counts, `profiles.updated_at`, `onboarding_completed_at`,
  `nutrition_profiles.updated_at`, `nutrition_targets.updated_at`, and
  `calculated_at`.
- A second identical retry preserved the same timestamps again.
- A changed payload updated only `nutrition_profiles` and `nutrition_targets`:
  their `updated_at` timestamps and the target's `calculated_at` advanced, while
  both profile timestamps remained unchanged.
- Each public table retained exactly one row for the authenticated test account.
- Rollback ensured that none of the changed-payload test values persisted.

No account identifier, email, OTP, IP, request ID, key, or credential is recorded
in this evidence.

## Milestone 4A proposed food-data security boundary

This proposal is not an applied schema or runtime security claim.

New risks include publishing unreviewed/private foods, exposing another user's
search history, accepting spoofed owner IDs, trusting client-provided catalog
nutrition, changing historical totals after a source edit, duplicate log writes,
and allowing clients to modify audit/ownership fields.

- Catalog foods, aliases, and portions are authenticated read-only. Client roles
  receive no catalog INSERT, UPDATE, or DELETE; publishing is migration or
  controlled curator/admin work.
- User foods and their child rows are owner-only under RLS. They remain visibly
  custom and cannot acquire catalog verification through client input.
- Food logs and snapshots are owner-only. Owner/audit fields are immutable and
  absent from client write contracts.
- The client enforces the exact local-today through local-today-minus-365
  creation/move window. Until a verified IANA timezone is persisted, trusted
  functions apply only the inclusive UTC safety envelope
  `current_date - 366` through `current_date + 1`; this is defense against
  clearly invalid dates, not a claim of exact server-side local-date knowledge.
  An entry older than the product window may retain its date during an in-place
  content edit but may not be moved outside the current window.
- Optional `consumed_time` is a user-entered local `time without time zone` for
  `diary_date`. It is not inferred from server `logged_at`, does not authorize or
  infer a meal group, and is not converted after a later timezone change.
- Search and recent-food queries derive identity from `auth.uid()` and cannot
  accept an owner filter. Recently logged foods are derived from the caller's
  entries, not shared analytics.
- Custom-food and log writes use narrow RPCs where normalization or nutrition
  calculation is required. Functions derive `auth.uid()`, use controlled search
  paths and fully qualified objects, validate authorization before lookup, expose
  only required EXECUTE, and retain RLS as defense in depth.
- The client may preview nutrients but cannot submit authoritative catalog
  calories/macros. The backend reloads catalog or validated private-food values,
  rejects non-finite/out-of-range data, and computes the stored snapshot.
- Idempotency keys plus version checks prevent duplicate creation and lost edits.
  Raw conflicts, SQL details, source records, and another user's existence are not
  exposed in errors.
- Delete requires client confirmation and duplicate-submit protection. The
  owner-derived RPC gives an already-absent owner row idempotent success so an
  ambiguous timeout can be reconciled safely; the client must not treat timeout
  alone as proof of failure. MVP adds neither timed Undo nor soft delete.
- Food source records are retired/archived while referenced. Diary snapshots stay
  immutable. A controlled account-deletion flow must delete owner logs and private
  foods in dependency order while preserving shared catalog rows.

Direct RLS reads are appropriate for catalog details, private-food details, and
diary rows. Trusted RPCs are recommended for ranked search, custom-food
normalization, and log create/update because those operations combine private
data or calculate authoritative snapshots. Log deletion also uses a minimal
owner-derived RPC for consistent version/idempotency handling; no authenticated
direct DELETE grant is proposed. No reset/account-delete RPC is added by 4A.

## Milestone 4B1 least-privilege matrix (applied and verified)

The migration enables RLS on all eight new tables, first revokes all table
privileges from `PUBLIC`, `anon`, and `authenticated`, then grants only the reads
below. Static assertions and the approved runtime scope verify this boundary.

| Table | Authenticated SELECT policy | Client writes | Anon/PUBLIC |
|---|---|---|---|
| `catalog_foods` | Published and non-retired only | None | None |
| `catalog_food_aliases` | Visible published parent only | None | None |
| `catalog_food_portions` | Active portion with visible published parent only | None | None |
| `user_foods` | `(select auth.uid()) = user_id`, including archived owner rows | None | None |
| `user_food_aliases` | Owner `user_id`; composite FK proves parent ownership | None | None |
| `user_food_portions` | Owner `user_id`; composite FK proves parent ownership | None | None |
| `food_log_entries` | `(select auth.uid()) = user_id` | None | None |
| `food_mutation_receipts` | No policy or grant; default deny | None | None |

There are exactly seven SELECT policies, zero write policies, and seven SELECT
grants. No table or column INSERT/UPDATE/DELETE privilege is granted. The two new
normalization functions and reused timestamp trigger function have EXECUTE
revoked from `PUBLIC`, `anon`, and `authenticated`; neither new helper is
`SECURITY DEFINER`.

The receipt payload is reserved for canonical mutation parameters required for
replay comparison, must be a JSON object no larger than 16 KiB, and must never
contain credentials, tokens, passwords, OTPs, or identity artifacts. The database
size constraint is defense-in-depth. The applied 4B2a mutation RPCs construct
only normalized mutation parameters, enforce the bound before insert, replay a
same-operation/same-payload receipt, and reject different reuse. Retention
cleanup remains a future operational policy.

Profile deletion cascades to private foods, logs, and receipts. Child aliases and
portions cascade from their private food. The deferred log-to-private-food
`NO ACTION` references permit the simultaneous profile cascade to complete while
blocking an isolated hard delete that would orphan history. Catalog references
are `RESTRICT`, so retirement rather than hard deletion preserves log history.
The catalog-food FK has a dedicated partial index beginning with
`catalog_food_id`; the owner-first recent-food index remains for its separate
query purpose.

## Milestone 4B2a function boundary (applied and verified)

`search_foods`, `save_user_food`, and `archive_user_food` are the only public
functions in the migration. Each derives identity exclusively from `auth.uid()`,
rejects a null identity, uses `SECURITY DEFINER` plus `SET search_path = ''`, and
fully qualifies critical objects. Search explicitly requires published,
non-retired catalog foods and caller-owned, non-archived private foods; alias,
portion, and recent-log reads repeat corresponding parent/owner filters.

Both mutations use a transaction-scoped advisory lock derived from caller UUID
and idempotency UUID only for serialization. Authorization is independently
checked on every owner row. The receipt and mutation share the outer transaction,
so failure rolls both back. All exact signatures revoke EXECUTE from `PUBLIC`,
`anon`, and `authenticated` before granting only to `authenticated`; direct
table grants and all 4B1 RLS policies remain unchanged.

Anon and `PUBLIC` have no EXECUTE privilege, so PostgreSQL rejects their calls at
the function ACL with `42501` before a body runs. `28000` remains a
defense-in-depth body branch for an otherwise executable context whose
`auth.uid()` is null; it is not the expected anon client result. Other sanitized
categories are `22023` validation, `P0002` unavailable resource, `40001` stale
version, `23505` idempotency-key conflict, and `55000` archived resource.
Cross-user and missing resources use the same unavailable response. Flutter
mapping is intentionally deferred.

Search match strength is source-neutral. The seven tiers and tie-breakers are
defined in `FOOD_LOGGING_SPEC.md`; catalog/private source kind is only a late
same-tier tie-breaker and cannot globally override a stronger textual match.
Current prefix/substring expressions target the bounded MVP dataset and cannot
fully exploit B-tree indexes. Runtime evidence must include representative
`EXPLAIN (ANALYZE, BUFFERS)` plans before scale claims are made.

Do not apply 4B1 or 4B2a to the development database without a separately
approved apply plan. Runtime verification must cover
the `extensions` schema, `unaccent` availability/installability and placement,
existing-extension schema conflicts, exact Vietnamese normalization, all
constraints and indexes, seven-policy visibility, cross-user denial,
default-deny receipts, function privileges, and the complete account cascade.
It must also execute the documented 4B2a two-user, search-ranking, pagination,
version/no-op, archive, advisory-lock/replay, and rollback transaction plan.

## Primary references

- [Supabase User Management](https://supabase.com/docs/guides/auth/managing-user-data)
- [Supabase Row Level Security](https://supabase.com/docs/guides/database/postgres/row-level-security)
- [Supabase Column Level Security](https://supabase.com/docs/guides/database/postgres/column-level-security)
- [PostgreSQL `GRANT`](https://www.postgresql.org/docs/current/sql-grant.html)
- [PostgreSQL `CREATE FUNCTION`](https://www.postgresql.org/docs/current/sql-createfunction.html)
- [PostgreSQL advisory locks](https://www.postgresql.org/docs/current/explicit-locking.html#ADVISORY-LOCKS)
- [PostgreSQL numeric types](https://www.postgresql.org/docs/current/datatype-numeric.html)
