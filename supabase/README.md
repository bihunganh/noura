# Supabase schema workflow

The ordered SQL files in `migrations/` are NOURA's canonical database schema
source. The first migration was manually applied to `noura-dev`; trigger creation,
21/21 postflight checks, two-user RLS isolation, and cascade cleanup passed. The
repository is not linked to a remote project through Supabase CLI.

`20260821000100_complete_nutrition_onboarding_rpc.sql` was manually applied on
2026-08-21. Its preflight passed 9/9 and postflight passed 12/12. The function is
owned by `postgres`, is `SECURITY DEFINER`, has an empty `search_path`, and grants
EXECUTE only to `authenticated`. RLS remains enabled with exactly three owner
SELECT policies; direct authenticated table/column writes are removed and the
four existing triggers remain.

`20260822000100_harden_onboarding_rpc_idempotency.sql` is a separate forward-only
migration that was manually applied successfully on 2026-08-22 after a 10/10
preflight. Its 10/10 postflight and transaction-based runtime idempotency test
passed; the test transaction rolled back. It retains the function signature and
authenticated-only trust boundary while making identical RPC retries true no-ops
for business rows and timestamps.

`20260822000200_create_food_logging_schema.sql` is the Milestone 4B1
forward-only schema foundation. It creates eight empty food/log/receipt tables,
fixed-decimal constraints, ownership-preserving FKs, targeted indexes, stored
search normalization, updated-at triggers, RLS, and SELECT-only grants. It has
not been applied or runtime-verified. It creates no catalog rows, search/write
RPC, client write policy, or client write grant.

`20260823000100_create_food_search_and_user_food_rpcs.sql` is the Milestone 4B2a
forward-only migration. It adds exactly three authenticated security-definer
RPCs for bounded food search and owner-scoped custom-food save/archive. It adds
no table, seed, direct write grant, or RLS policy. Receipt-backed mutations use
expected versions and return only resource ID/version/replay state. This
migration is also unapplied and runtime-unverified; the catalog remains empty
and food-log mutations remain 4B2b.

Search uses the source-neutral seven-tier contract in `FOOD_LOGGING_SPEC.md` and
the small-MVP prefix/substring strategy pending representative runtime plans.
Mutations reject normalized-empty/out-of-bound searchable text before locking.
Anon/PUBLIC calls are denied by ACL with `42501`; `28000` is the executable but
null-identity defense inside each function body.

Applying 4B1 alone still leaves the application without a mutation path, while
applying neither migration means no new food path is usable. Review both SQL
files and the 4B2a manual transaction test plan before any separately approved
apply/runtime step. The repository remains unlinked to Supabase CLI.

## Rules

- Review every statement, constraint, grant, trigger, and RLS policy before
  applying a migration.
- Apply an ordered migration exactly once. Do not run the same file twice.
- Never edit a migration after it has been applied. Add a later migration for
  every correction or schema change.
- Never paste database passwords, service-role keys, access tokens, or other
  secrets into a migration or the Supabase SQL Editor.
- Never use a service-role key in Flutter or any other user-controlled client.
- Do not treat a successful static review as proof that PostgreSQL accepted the
  SQL or that RLS isolates real users.

## Review before apply

1. Confirm the target project name, reference, and region in the Supabase
   dashboard without copying credentials.
2. Confirm none of the migration's table, function, trigger, or policy names
   already exists; a collision must stop review rather than be overwritten.
3. Review the migration diff and verify that it contains no destructive `drop`,
   remote connection command, seed user, email, credential, or generated config.
4. Verify every public table still has RLS and owner SELECT policies. Confirm the
   applied RPC migrations removed authenticated direct completion/nutrition writes
   and the hardening migration restored none of them.
5. Verify `complete_nutrition_onboarding` has an empty search path, fully
   qualified objects, no user-id parameter, identity from `auth.uid()`, and
   EXECUTE only for `authenticated`.
6. Verify the foreign-key chain runs from `auth.users` through `profiles` and
   `nutrition_profiles` to `nutrition_targets`, with delete cascades at every
   step.
7. Verify all direct client writes remain denied: owner, audit, nutrition, and
   completion columns are not client-writable and no table-level write grant or
   write policy reopens the boundary.
8. Verify all cross-field and numeric constraints against
   `docs/BACKEND_SCHEMA.md` and the Flutter domain contract.
9. Confirm both upserts occur before the completion update. For the hardening
   migration, verify conflict updates compare only business values,
   `calculated_at` advances only when target values change, completion updates
   only while null, and a missing profile remains distinguishable from an
   already-completed row.
10. Obtain explicit approval before manually applying any future migration in the
    Supabase SQL Editor.
11. After every future apply, statically re-run the checks below and execute the
    migration-specific approved runtime verification without recording sensitive
    identifiers or credentials.
12. For 4B1, verify exactly eight new tables, seven SELECT-only policies/grants,
    no client writes or receipt access, deferred private-source log FKs,
    restrictive catalog log FKs, 14 explicit indexes, and 12 new triggers.
13. Confirm `unaccent` can be installed in `extensions` and execute the required
    Vietnamese precomposed/combining, `đ`/`Đ`, case, and whitespace fixtures.
    Also verify the `extensions` schema exists and an already-installed extension
    in another schema does not invalidate the qualified helper call. Static
    review does not prove this behavior.
14. Verify the exact catalog source allowlist, recipe/USDA provenance rules,
    non-null log provenance snapshots, complete optional portion source pair,
    catalog-food FK index, and 16-KiB receipt payload limit.
15. For 4B2a, verify exactly three public functions, empty search paths,
    auth-derived owners, repeated catalog/private visibility filters, exact
    authenticated-only EXECUTE signatures, bounded deterministic search, and no
    direct table privilege/policy change.
16. Execute the separate 18-group two-user transaction plan only after approval;
    verify normalized-empty rejection, source-neutral ranking, stable pagination,
    explicit two-session replay/save/archive races, representative query plans,
    semantic no-ops, version conflicts, portion history, direct-write denial, and
    full rollback.

## Static validation

Use read-only repository searches to confirm `auth.uid()`, `security definer`,
`set search_path = ''`, revokes/grant, operation order, and absence of a user-id
parameter or destructive statements. `git diff --check` validates patch whitespace.
The automated test pins all five migration Git blobs using line-ending-safe
canonical hashing. It also validates the onboarding RPC plus 4B1 table, policy,
grant, FK, constraint, index, normalization, trigger, transaction, no-seed, and
no-credential contracts. This does not prove PostgreSQL parsing or execution.

## Runtime verification

The development apply and runtime review completed real signup, six-digit
`OtpType.signup` verification through Mailtrap Email Sandbox, transactional RPC
persistence, Today navigation, and refresh-time session restoration. Persisted
goal, body, activity, calorie, and macro values matched the Flutter Daily Plan,
with one matching row in each of `profiles`, `nutrition_profiles`, and
`nutrition_targets`.

The hardening migration separately passed 10/10 preflight and 10/10 postflight.
Its transaction-based runtime test proved that two identical calls preserved row
counts plus all completion, calculation, and audit timestamps. A changed call
advanced only the affected nutrition timestamps, left the profile timestamps
unchanged, and was rolled back with the rest of the test transaction.

Mailtrap Sandbox uses `sandbox.smtp.mailtrap.io` on port `2525`; username/password
remain dashboard-only and must never be documented. Supabase Email OTP Length,
template copy, Flutter validation, and tests must remain aligned to six digits.
Auth logs diagnosed a port-465 TLS mismatch and invalid SMTP credentials during
setup; no raw provider error is shown by the app. Production SMTP/domain
configuration and real-inbox delivery remain deferred.
