# Supabase schema workflow

The ordered SQL files in `migrations/` are NOURA's canonical database schema
source. The first migration was manually applied to `noura-dev`; trigger creation,
21/21 postflight checks, two-user RLS isolation, and cascade cleanup passed. The
repository is not linked to a remote project through Supabase CLI.

`20260821000100_complete_nutrition_onboarding_rpc.sql` is new and unapplied. It
must be reviewed and applied manually in the Supabase SQL Editor before Flutter
onboarding persistence can work.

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
4. Verify every public table still has RLS and owner SELECT policies, while the
   new migration removes all authenticated direct completion/nutrition writes.
5. Verify `complete_nutrition_onboarding` has an empty search path, fully
   qualified objects, no user-id parameter, identity from `auth.uid()`, and
   EXECUTE only for `authenticated`.
6. Verify the foreign-key chain runs from `auth.users` through `profiles` and
   `nutrition_profiles` to `nutrition_targets`, with delete cascades at every
   step.
7. Verify write access remains column-scoped: owner and audit timestamps are
   not client-writable, and no table-level INSERT or UPDATE grant overrides the
   column restrictions.
8. Verify all cross-field and numeric constraints against
   `docs/BACKEND_SCHEMA.md` and the Flutter domain contract.
9. Confirm both upserts occur before the completion update and that
   `coalesce(onboarding_completed_at, now())` preserves the first completion.
10. Obtain explicit approval before manually applying the migration in the
   Supabase SQL Editor.
11. After apply, statically re-run the checks below and manually verify one
   authenticated RPC call, retry idempotency, and direct-write denial.

## Static validation

Use read-only repository searches to confirm `auth.uid()`, `security definer`,
`set search_path = ''`, revokes/grant, operation order, and absence of a user-id
parameter or destructive statements. `git diff --check` validates patch whitespace.
This does not prove PostgreSQL execution.

## Manual application

In the Supabase SQL Editor, select the development project, review the entire new
migration, and run it once. Do not paste credentials into SQL or connect the CLI.
The migration has not been applied by this implementation.
