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
- A tie-heavy mixed ranking fixture: private exact-name `Apple`, catalog
  contains-name `Pineapple`, catalog and private exact-name peers, canonical
  prefix and alias exact/prefix peers, recent and non-recent peers, and accented,
  unaccented, `Đ`/`đ` variants. Give deterministic generated UUIDs where the
  setup permits so the final stable-ID tie-break can be asserted.
- Performance fixtures totaling approximately 100 catalog foods with
  representative aliases/default portions and 100 private foods for user A.
  Record these counts with the plan evidence; they are representative inputs,
  not a production volume promise.

Create catalog fixtures through the privileged test setup role before switching
to authenticated contexts. Create private resources through `save_user_food`
where the group permits. Do not weaken grants or RLS to make a test pass.

## Test groups

1. **Authentication and function ACL boundary.** As anon, call all three exact
   signatures and expect PostgreSQL function-ACL denial `42501`; the body must
   not execute and no row, receipt, or mutation may result. As each authenticated
   user, confirm normal execution reaches input/owner behavior. `28000` is the
   body defense for an otherwise executable context with null `auth.uid()`. Test
   that branch only if the approved database harness can safely set such a
   context without weakening grants; it is not a required Supabase client E2E
   case and anon must never receive EXECUTE merely to make it reachable.
2. **Cross-user isolation.** As user A, search for private food B and attempt to
   save/archive its ID. Search returns nothing and mutations return the same
   `P0002` unavailable category as a synthetic nonexistent ID.
3. **Published catalog visibility.** Confirm the published food and its active
   default portion are returned with correct nutrients and computed display
   calories; no owner identifier is present.
4. **Draft/retired exclusion.** Search exact names and aliases and confirm both
   hidden catalog fixtures remain absent, including from empty-query recents.
5. **Source-neutral accent/alias ranking.** Verify `phở`, `pho`, `beef pho`,
   `Ức gà`, `uc ga`, `chicken breast`, mixed case, repeated whitespace, and
   `Đ`/`đ` variants. Assert all seven tiers from `FOOD_LOGGING_SPEC.md`: private
   exact `Apple` precedes catalog contains `Pineapple`; catalog/private exact
   names share a tier; alias exact precedes name prefix; same-tier ties follow
   recent status, latest owner log, normalized name, `catalog` before `user`, and
   stable UUID. Confirm one row per food despite multiple aliases and prove a
   weaker prefix/substring is never promoted above an exact tier by recency.
6. **Empty-query private recents.** For each user, verify latest `logged_at` per
   `(source_kind, food_id)`, descending ordering, no other owner's private food,
   and exclusion after archive/retirement.
7. **Deterministic pagination and representative plans.** Repeat equal
   query/limit/offset calls, compare ordered IDs/ranks, test limit 1 and 50 plus
   offset 0 and 500, and verify null/invalid limit/offset plus 120/121-character
   query boundaries return the documented result or `22023`. Traverse the stable
   tie-heavy fixture over multiple pages: assert no duplicates, no missing rows,
   and that concatenated pages exactly equal one equivalent ordered result set.
   This guarantee assumes unchanged data during traversal; the MVP does not
   promise snapshot-stable offset pages if inserts/updates occur between calls.
   Against the approximately 100 catalog/100 private fixture, capture warm and,
   where practical, cold-ish `EXPLAIN (ANALYZE, BUFFERS)` plans for exact, prefix,
   substring, alias, empty-recent, and high-offset searches. Record plans and
   fixture counts without deriving a universal latency threshold from one
   development environment. B-tree limitations are expected; `pg_trgm` and
   full-text redesign remain deferred pending measured need.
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
12. **Searchable-text normalization and alias dedup.** Submit null aliases,
    reordered aliases, duplicate case/accent/whitespace forms, and an alias equal
    to display name. Independently exercise `E'\t'`, `E'\n'`, `E'\r\n'`, ordinary
    repeated spaces, mixed tabs/spaces/newlines, and PostgreSQL-regex-supported
    Unicode whitespace as display name, supplied brand, alias, and default or
    serving portion label. Test raw and normalized length boundaries for display
    (160/320), brand (120/240), alias (160/320), and portion label (80/160).
    Required or supplied searchable values that normalize empty/out of bounds
    must return `22023`. For every invalid request assert no food/alias/portion
    create or change, no version/timestamp/log change, and no receipt. Retry a
    corrected payload with the same idempotency UUID and confirm success, proving
    the invalid attempt did not consume the key. Confirm null aliases become
    empty, normalized duplicates/display aliases are omitted, order does not
    change canonical receipt semantics, and the 20/raw-length bounds also fail
    before partial mutation.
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

## Required two-session concurrency schedules

Use two independent database sessions (or an equivalent harness with explicit
barriers) inside coordinated transactions. Sequential calls do not satisfy these
cases. Give each schedule a bounded observation window and record that no
deadlock occurred.

1. Run concurrent identical creates with one owner/key/payload. Expect one food,
   canonical alias/portion set, one receipt, the same ID/version from both calls,
   and exactly one `replayed = false` plus one `replayed = true` result.
2. Reuse one owner/key concurrently with different save payloads. Exactly one
   payload may win; the loser must return sanitized `23505`. Verify the final food,
   version, aliases, portion, single receipt, stored operation/payload/result, and
   absence of loser side effects.
3. Reuse one owner/key concurrently for save and archive. Exactly one operation
   may claim the receipt; the loser must return `23505`. Verify operation-specific
   final food/archive state, version, aliases/portions, one receipt, and no partial
   loser mutation.
4. Update one food concurrently using two different keys and the same expected
   version. One update wins and increments once; after the row lock releases, the
   loser returns `40001`, creates no receipt, and leaves no scalar/alias/portion
   fragment. Verify the winner receipt matches committed state.
5. Run save versus archive concurrently on the same current food with different
   keys. Record both legal lock orders: save-first makes archive stale (`40001`),
   while archive-first makes save see the archived resource (`55000`). In each
   order verify final archived state, exact version increments, alias/portion/log
   preservation, winner-only receipt state, no deadlock, and no partial write.

## Evidence checklist

Record PostgreSQL version, migration filenames and canonical hashes, function
owner/security/search-path metadata, exact EXECUTE grants, sanitized pass/fail
counts for all 18 groups, and proof of final rollback. Static repository tests
are supporting evidence only and must not be reported as PostgreSQL execution.
