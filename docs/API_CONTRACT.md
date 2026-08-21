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
| Food search `GET /foods?q=&cursor=&locale=` | Query, filters, cursor | Ranked foods, serving options, provenance, next cursor. |
| Diary CRUD `/me/meal-entries` | Date range or entry/item payload | List/create/update/delete only caller-owned entries. |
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
