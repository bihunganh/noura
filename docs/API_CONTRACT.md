# API Contracts

These contracts are proposals and must be finalized before backend implementation. JSON uses ISO 8601 timestamps, UUID strings, grams for canonical food weight, kilograms for body weight, and numeric values without formatted units.

## Envelope and errors

Successful responses return `{ "data": ..., "requestId": "uuid" }`. Errors return:

```json
{
  "error": {
    "code": "STABLE_MACHINE_CODE",
    "message": "Safe user-facing message",
    "details": {},
    "retryable": false
  },
  "requestId": "uuid"
}
```

The server creates or propagates `X-Request-ID`; logs must not contain secrets or raw passwords.

## Endpoints

| Operation | Proposed request | Proposed response / notes |
|---|---|---|
| Sign up `POST /auth/signup` | `{email,password}` | Session/user or email-confirmation state; rate limited. |
| Sign in `POST /auth/signin` | `{email,password}` | Session/user; generic invalid-credential error. |
| Sign out `POST /auth/signout` | Auth token | Revokes current session; `204` semantics in envelope optional. |
| User profile `GET/PUT /me/profile` | PUT `UserProfile` fields | Account-owned profile; validate dates and positive measures. |
| Nutrition goal `GET/PUT /me/nutrition-goal` | Goal inputs/targets | Server returns formula version and numeric targets. |
| Food search `GET /foods?q=&limit=&offset=` | Query plus bounded limit/offset | Source-neutral ranked catalog/private foods, owner-only recent boost, serving preview, and deterministic offset pages. |
| Diary CRUD `/me/food-log-entries` | Date range or trusted mutation payload | Caller-owned immutable snapshots grouped by Meal 1-8/Snack; create/update recalculates server-side. |
| Weight CRUD `/me/weight-entries` | Range or `{measuredAt,weightKg,note?}` | Sorted account-owned entries; one stable ID per entry. |
| Image upload `POST /me/meal-images/upload-intent` | MIME type, byte size, hash | Short-lived signed upload target and image ID; validate size/type. |
| Analysis request `POST /me/meal-analyses` | `{mealImageId}` | `202` analysis ID/status or cached result; quota enforced. |
| Analysis result `GET /me/meal-analyses/{id}` | None | Status, editable detected items, uncertainty, provenance; never raw provider secrets. |
| AI correction `POST /me/meal-analyses/{id}/corrections` | Original and corrected items/reason | Stored evaluation record; confirmation does not silently retrain. |
| AI quota `GET /me/ai-quota` | None | `{limit,used,remaining,resetsAt}`. |

Use `401` for absent/invalid authentication, `403` for disallowed action, `404` without leaking other users' records, `409` for version conflict, `422` for field validation, `429` for quota/rate limits, and `5xx` for retryable service failures. Mutations should accept idempotency keys where duplicate creation is harmful.

## Milestone 3C Supabase contract

- `signUp(email,password)` requires Confirm Email and transitions to an in-app
  six-digit `OtpType.signup` challenge when no session is returned.
- `verifyOTP(email,token,type: signup)` must return a real session before save.
- `resend(type: signup,email)` is subject to a local 60-second cooldown and
  authoritative Supabase rate limits.
- `profiles.select(onboarding_completed_at)` determines returning-user routing.
- `rpc('complete_nutrition_onboarding', params)` accepts the documented snake-case
  nutrition/calculator fields and never accepts a user ID. One call performs both
  upserts and sets completion last.

## Milestone 4B2 Supabase contracts

The unapplied 4B2a migration now implements `search_foods`, `save_user_food`,
and `archive_user_food`. It does not implement food-log mutations. Every RPC
requires an authenticated session, derives owner identity only from
`auth.uid()`, uses an empty search path, and repeats visibility/ownership checks
inside its security-definer body. The 4B1 and 4B2a migrations remain unapplied,
so no client food mutation path is currently usable.

| Operation | Proposed input | Proposed result and guarantees |
|---|---|---|
| `search_foods` read RPC | `p_query` (default empty), `p_limit` (default 20), `p_offset` (default 0) | Published catalog and caller-owned private results, one row per source/food, owner-only recents, source-neutral match tiers, deterministic tie-breakers, and bounded offset pagination. Limit is 1-50, offset 0-500, and query length at most 120. The authoritative seven tiers and exact tie-break order are in `FOOD_LOGGING_SPEC.md`. |
| Diary read | `diary_date` | Owner entries with immutable snapshots plus derived calorie/macro totals and current target context. |
| `save_user_food` write RPC | Optional existing ID/version, name/brand, declaration basis and declared nutrients, serving/default portion fields, aliases, idempotency UUID | Creates or semantically updates only the caller's private food, derives per-100-g values, reconciles aliases/default portion, and never rewrites log snapshots. |
| `archive_user_food` write RPC | Food ID, expected version, idempotency UUID | Owner-only soft archive; an already-archived current version is a no-op and logged snapshots remain intact. |
| `log_food_entry` write RPC | Catalog or user-food ID, grams/portion context, `diary_date`, meal kind/number, optional `consumed_time`, idempotency key | Reloads an authorized source, validates 0 < grams <= 5,000, enforces the date safety envelope, calculates one immutable snapshot, and returns the created/existing entry. No owner or arbitrary nutrient snapshot input. |
| `update_food_log_entry` write RPC | Entry ID/version, selected source/grams/context, optional `consumed_time`, optional changed `diary_date`, idempotency key | Owner-only optimistic update that atomically replaces the snapshot from trusted source values. An older entry may retain its existing date, while a move must pass the current creation/move window. |
| `delete_food_log_entry` write RPC | Entry ID/version | Owner-derived deletion after UI confirmation; an already-absent owner entry is idempotent success for retry/reconciliation, and no direct client DELETE grant exists. |

Diary dates use ISO `YYYY-MM-DD`, Meal uses `meal_number` 1-8, and Snack requires
null. The approved UI creation/move window is local today through the previous
365 local dates; future dates are rejected. Existing older entries remain
readable and content-editable at their current date but cannot move outside the
window. Because NOURA does not yet persist a verified IANA timezone, RPCs use the
inclusive UTC safety envelope `current_date - 366` through `current_date + 1`
without claiming exact knowledge of local today. `consumed_time` is optional
PostgreSQL `time without time zone`, represents user-entered local wall time for
`diary_date`, and is never inferred from `logged_at` or meal number.

Mutation errors use stable safe codes such as `invalid_quantity`,
`invalid_meal_context`, `date_out_of_range`, `food_unavailable`,
`version_conflict`, and `duplicate_request`. Raw database details are never sent
to Flutter. A client timeout is an unknown outcome and triggers server
reconciliation rather than an immediate failure claim.

The two 4B2a mutations return only `resource_id`, `result_version`, and
`replayed`. They serialize each `(auth.uid(), idempotency key)` with a
transaction advisory lock. Same-operation/same-canonical-payload retries return
the stored result; key reuse with another operation or payload is rejected.
Serving-basis foods derive their declared serving as the default portion and
therefore require the optional default fields to be null. Aliases are trimmed,
normalized, deduplicated, sorted for receipt comparison, and capped at 20.
Display name, any supplied brand, aliases, and portion labels must also normalize
to non-empty values within the corresponding 4B1 normalized-column bounds;
invalid normalized text fails with `22023` before locking, mutation, or receipt
creation. A null brand remains valid, but a supplied blank/whitespace-only brand
is invalid rather than silently converted to null.

Database SQLSTATE mapping proposed for the later Flutter adapter is: `42501` for
anon/PUBLIC function-ACL denial, `28000` for the function-body null-identity
defense in an otherwise executable context, `22023` invalid input, `P0002`
resource unavailable, `40001` stale version, `23505` idempotency-key conflict,
and `55000` archived food unavailable. An anon call cannot reach the body because
EXECUTE remains revoked. Messages are sanitized; adapters must map categories
rather than expose raw database details.
