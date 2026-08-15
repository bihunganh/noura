# Backend Security Model

## Status

This is a design and manual test plan. The migration has not been applied to a
Supabase database, the repository is not linked to the project, and no policy or
trigger has been runtime-verified. Flutter still performs no Supabase request.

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

All policy expressions compare the authenticated subject from
`(select auth.uid())` with the table's primary owner key.

| Table | SELECT | INSERT | UPDATE | DELETE | Anon/public |
|---|---|---|---|---|---|
| `profiles` | own row | denied to client | own row, `using` + `with check` | denied to client | no policy/grant |
| `nutrition_profiles` | own row | own `user_id` | own row, `using` + `with check` | own row | no policy/grant |
| `nutrition_targets` | own row | own `user_id` | own row, `using` + `with check` | own row | no policy/grant |

RLS is enabled on all three public tables. There is no `using (true)`, public
profile read, anon policy, or email-based ownership. Primary owner columns are
already indexed because they are primary keys.

## Grants

- `authenticated` receives SELECT/UPDATE on `profiles`.
- `authenticated` receives SELECT/INSERT/UPDATE/DELETE on both nutrition tables.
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
dependency on nutrition rows or client input. It still requires runtime testing
in the target project before authentication integration begins.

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

## Onboarding write ordering

The initial design intentionally has no untested RPC. Future integration must:

1. upsert `nutrition_profiles` with retry-safe behavior;
2. upsert `nutrition_targets` with retry-safe behavior;
3. update `profiles.onboarding_completed_at` last, only after both writes succeed.

Partial nutrition rows are not completed onboarding. Three client requests are
not a transaction. A transactional RPC may be added in a later migration after
the schema and policies are applied and tested.

## Manual two-user RLS test plan

Perform this only in the separately approved apply/test step:

1. Create and confirm two test auth users, A and B, without placing credentials
   in SQL, source, logs, or documentation.
2. Confirm the auth trigger created exactly one minimal profile for each user.
3. As A, select/update A's profile; verify B's profile is invisible and cannot
   be updated, changing A's `id` to B's ID is rejected, and direct profile
   insert/delete is denied.
4. As A, insert/select/update/delete A's nutrition profile and target.
5. As A, attempt every CRUD operation against B's nutrition rows and attempt to
   insert/update a row with B's `user_id`; every attempt must be denied or return
   no rows as appropriate.
6. Repeat ownership checks as B against A.
7. As anon, verify all reads and writes on all three tables are denied.
8. Attempt invalid focus/subgoal pairs, resistance combinations, numeric ranges,
   non-finite energy values, target directions, blank calculator versions, and
   negative targets/macros; verify named constraints reject them.
9. Verify updating a row changes `updated_at`, while direct calls to trigger
   functions remain unavailable to clients.
10. In an approved disposable-user test, verify auth-user deletion cascades to
    all three public rows without exposing unrelated users.

Record results before claiming RLS or trigger security is runtime-verified.

## Primary references

- [Supabase User Management](https://supabase.com/docs/guides/auth/managing-user-data)
- [Supabase Row Level Security](https://supabase.com/docs/guides/database/postgres/row-level-security)
- [PostgreSQL `CREATE FUNCTION`](https://www.postgresql.org/docs/current/sql-createfunction.html)
- [PostgreSQL numeric types](https://www.postgresql.org/docs/current/datatype-numeric.html)
