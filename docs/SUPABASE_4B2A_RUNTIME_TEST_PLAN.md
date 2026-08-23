# Milestone 4B2a Manual Database Transaction Test Plan

## Status and safety boundary

This is a future, read-only test plan document. It has not been run. Execute it
only after explicit approval to apply the 4B1 and 4B2a migrations to an isolated
development database. Never paste a password, token, OTP, email, production row,
or real user identifier into this repository or a test transcript.

Use one outer transaction and synthetic fixture variables generated inside the
session. Roll back unconditionally at the end. The operator must first confirm
the target project without recording credentials and capture only sanitized
counts, booleans, SQLSTATE categories, and generated fixture labels.

## Required fixtures

- Two authenticated test identities, referred to only as user A and user B.
  Exercise RPCs under genuine per-user JWT database contexts; never simulate an
  owner by passing a UUID to a function.
- Two published/non-retired catalog foods with canonical Vietnamese text: one
  with `beef pho`/unaccented aliases and one with `chicken breast`/unaccented
  aliases. Each has one active default portion.
- One draft catalog food and one retired catalog food.
- Private food A owned by user A and private food B owned by user B, each with an
  alias and active default portion.
- Owner-scoped log fixtures sufficient to make one catalog food and each owner's
  own private food recent. Use only transaction-local generated identifiers.

Create catalog fixtures through the privileged test setup role before switching
to authenticated contexts. Create private resources through `save_user_food`
where the group permits. Do not weaken grants or RLS to make a test pass.

## Test groups

1. **Unauthenticated RPC denial.** Call all three exact signatures with no auth
   context. Expect SQLSTATE `28000`, no rows, receipts, or mutations.
2. **Cross-user isolation.** As user A, search for private food B and attempt to
   save/archive its ID. Search returns nothing and mutations return the same
   `P0002` unavailable category as a synthetic nonexistent ID.
3. **Published catalog visibility.** Confirm the published food and its active
   default portion are returned with correct nutrients and computed display
   calories; no owner identifier is present.
4. **Draft/retired exclusion.** Search exact names and aliases and confirm both
   hidden catalog fixtures remain absent, including from empty-query recents.
5. **Accent/alias search.** Verify `phở`, `pho`, `beef pho`, `Ức gà`, `uc ga`,
   `chicken breast`, mixed case, and repeated whitespace against transaction
   fixtures. Confirm rank ordering and one row per food despite multiple aliases.
6. **Empty-query private recents.** For each user, verify latest `logged_at` per
   `(source_kind, food_id)`, descending ordering, no other owner's private food,
   and exclusion after archive/retirement.
7. **Deterministic pagination.** Repeat equal query/limit/offset calls, compare
   ordered IDs/ranks, test limit 1 and 50 plus offset 0 and 500, and verify
   out-of-range/query-length inputs return `22023`.
8. **Create user food.** Create a per-100-g food with a new idempotency UUID.
   Confirm server owner, generated ID, version 1, normalized fields, aliases,
   optional default portion, one receipt, and the minimal return shape.
9. **Identical retry.** Repeat the exact create request/key. Confirm the same
   ID/version with `replayed = true`, one food/alias/portion/receipt set, and no
   timestamp change. Also run concurrent identical calls and confirm one result.
10. **Changed save/version increment.** With a new key and current expected
    version, change scalar, alias, then portion content. Confirm each semantic
    save increments exactly once and changes only the affected current state;
    existing log snapshot fixtures remain byte-for-byte unchanged.
11. **Stale expected version.** Submit a lower version and expect SQLSTATE
    `40001`; verify no receipt, resource, alias, portion, timestamp, or log change.
12. **Alias normalization/dedup.** Submit null aliases, reordered aliases,
    duplicate case/accent/whitespace forms, and an alias equal to display name.
    Confirm null becomes empty, normalized duplicates/display alias are omitted,
    order does not change canonical receipt semantics, and the 20/length bounds
    return `22023` before partial mutation.
13. **Serving-basis calculation.** Save a serving declaration with null optional
    default fields. Confirm `round(declared * 100 / serving grams, 4)` for all
    nutrients and an active default equal to the declared serving. Conflicting
    default fields, nonfinite values, zero grams, and final range violations fail.
14. **Default portion lifecycle.** On a per-100-g food, add/change/remove a
    default. Confirm old rows are deactivated, matching normalized rows may be
    reused, at most one active default exists, and referenced history is neither
    deleted nor rewritten. An identical new-key save changes no domain timestamp.
15. **Archive and repeated archive.** Archive current owner/version and confirm
    one version increment, server timestamp, search exclusion, preserved food,
    aliases, portions, and logs. Same-key replay returns stored output; a new key
    with current archived version is a no-op; stale version remains `40001`.
16. **Direct table-write denial.** As both authenticated users and anon, attempt
    INSERT/UPDATE/DELETE on every 4B1 table and SELECT on receipts. Expect denial;
    verify existing SELECT policies still expose only reviewed catalog and owner
    rows while exact RPC EXECUTE exists only for authenticated.
17. **Receipt isolation and payload mismatch.** Reuse one UUID key for both users
    and confirm independent success. For one user, reuse a key with a changed
    payload or other operation and expect sanitized `23505`, no payload echo, and
    no mutation. Confirm receipt JSON is an object no larger than 16 KiB and
    contains no secret, email, owner field, or arbitrary nutrition snapshot.
18. **Rollback restores all fixtures.** Before rollback, compare expected fixture
    deltas and constraint health. Execute `rollback;`, then verify every synthetic
    catalog/private/log/receipt fixture and all mutation side effects are absent.

## Evidence checklist

Record PostgreSQL version, migration filenames and canonical hashes, function
owner/security/search-path metadata, exact EXECUTE grants, sanitized pass/fail
counts for all 18 groups, and proof of final rollback. Static repository tests
are supporting evidence only and must not be reported as PostgreSQL execution.
