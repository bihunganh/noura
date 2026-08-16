# Supabase schema workflow

The ordered SQL files in `migrations/` are NOURA's canonical database schema
source. The first migration is design-only in this repository state: it has not
been applied to `noura-dev`, linked to a remote project, or runtime-tested.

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
4. Verify every public table has RLS, authenticated policies are owner-scoped,
   anon has no policy or grant, and update policies use both `using` and
   `with check`.
5. Verify all eight policies are present and no client DELETE policy or grant
   exists for either nutrition table.
6. Verify the foreign-key chain runs from `auth.users` through `profiles` and
   `nutrition_profiles` to `nutrition_targets`, with delete cascades at every
   step.
7. Verify write access remains column-scoped: owner and audit timestamps are
   not client-writable, and no table-level INSERT or UPDATE grant overrides the
   column restrictions.
8. Verify all cross-field and numeric constraints against
   `docs/BACKEND_SCHEMA.md` and the Flutter domain contract.
9. Obtain explicit approval before manually applying the migration in the
   Supabase SQL Editor.
10. After apply, execute the two-user manual RLS plan in `docs/SECURITY.md` before
   beginning Flutter integration.

Manual SQL Editor application is a separate future step. Supabase CLI is not
installed or initialized in the current environment, and this repository is not
linked to the remote project.
