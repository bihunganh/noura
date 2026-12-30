# C9 private-photo revocation blocker and concrete next boundary

Date:12Dec2026, noura-dev, Pixel_7. Runtime stopped on unexpected allow. Both
SDK/legacy gates are false; no further QA/fixture cleanup after the stop.

## Reproduced on the exact approved C9

APK SHA256 f10ff6e7015bebe87e83e0fef9ccdc33f51a29f81fa847534bb8872491ef5f60.
At18:49:12UTC a normal A login succeeded. The04Dec synthetic633byte JPEG was
independently confirmed readyv3/hash, then owner GET200 verified its exact bytes.
At18:56:29.288UTC normal local-scope logout returned204. A read-only database
check found0rows for that session's pre-captured MD5 fingerprint. The probe kept
the old bearer only internally in RAM, before expiry and for under2minutes; no
credential export, refresh, debugger eval or SDK invocation through a debugger.
At18:56:46.917UTC one old-A authenticated SDK GET returned200 and the same pinned
JPEG. The edge log says cf-cache-status=HIT. QA reported unexpectedAllowed and
halted all following actions. No B/anon negatives or late-callback test followed.

An earlier restored A JWT naturally expired while recovering the finalize-ACK
fixture. The app retained its durable ID instead of accepting that late result.
After normal fresh login the same ID reconciled applied and journal retired.
The expired signout response was403, not401; the candidate guard stopped that
process. Three starts total are recorded, below the planned4/hard5. It was not
request-count exhaustion or a hidden retry/rekey.

## Diagnosis and limits

Installed owner() verifies auth.users, auth.sessions/not_after, profile and JWT
expiry. sdk_photo_actor() checks the closed-by-default gate and rechecks owner
around its advisory lock; installed Storage select policy calls that helper.
These checks remain necessary when a request reaches Storage/Postgres. They
cannot make an already cached CDN response re-run SQL. The uploaded object's
stored cacheControl is max-age=0, and the candidate sends request no-store; those
settings did not prevent the observed authenticated CDN HIT.

Supabase documents this exact authenticated-endpoint behavior: cached access can
survive session logout until the JWT expires. See
[private-bucket access after logout](https://supabase.com/kb/troubleshooting/storage-private-bucket-files-still-accessible-after-remove-access-or-logout)
and [authenticated URL caching](https://supabase.com/docs/guides/storage/cdn/smart-cdn).
This evidence is a session-revocation failure, not proof that B or anon can read
A's photo. Their remaining C9 tests are unrun. Closing gates is verified DB
containment; it is NOT proof of immediate eviction of an existing CDN entry.

Client cacheNonce/query changes, a preliminary inspect, max-age=0 or shorter JWT
alone are not a server enforcement fix: a caller holding an old valid bearer can
still request the canonical authenticated object route. A SQL-only replacement
cannot remove an edge response. No such workaround was applied or claimed.

## Concrete strict-revocation alternative for owner review only

Retain Flutter, private bucket and existing Supabase Free; add one small photo
read endpoint inside Supabase Edge Functions. This is a read intermediary, hence
an exception to the owner's initial no-relay instruction. It is not deployed or
implemented by this report. No VM, Linux, Docker or external provider is needed.

The endpoint would accept only photo ID/expected metadata, never arbitrary URLs
or object keys. Authenticate the caller, validate the live session/gate/owner and
ready version before reading, bound body to5MiB/JPEG/exact SHA, then validate the
same owner/session/version again before emitting bytes. Return no-store/private
responses with no URL/capability in the body. Never log bearer, image or private
service credentials; server-only Storage capability must never enter Flutter.
Errors, redirect, oversized body or changed scope fail closed. Existing app
RAM/epoch/TTL, confirmation and durable journals remain authority boundaries.

This only becomes enforcement if direct user-JWT reads are also denied at
Storage origin and pre-existing cached access has been dealt with. Do not merely
wrap an endpoint while retaining a usable direct bypass. Prepare the scoped
policy/rollback and a reviewed legacy-cache retirement plan before deployment;
respect immutable29Nov/07Dec. A cache purge, if supported, and JWT-expiry boundary
must be independently verified; neither is assumed available or sufficient.

Current [Edge Functions pricing](https://supabase.com/docs/guides/functions/pricing)
lists500,000Free invocations/month and no Free overage purchase. The proposal
requires staying on Free, using only remaining included quota, small QA limits,
and no billing/plan upgrade. If quota/capability is unavailable, remain closed.
The function, server privileges, policy transition, legacy-cache treatment and
new APK must be reviewed locally before any separate runtime/deployment action.

Acceptance must include cold/warm cache, old A after normal logout with removed
session while JWT is unexpired, fresh A control, B and no-user-JWT attempts,
direct canonical route denial, gate-close behavior, mid-read revocation/delete,
size/redirect/late-scope guards and unchanged29Nov. No acceptance from mock alone.

An alternative owner decision is to keep direct SDK Storage and explicitly
accept access until the old JWT expires. That changes the currently tested
revocation contract; it is not silently selected or called a passing stale case.

## State retained

29Nov and07Dec: readyv3, exact original hash/object1, no mutation. 04Dec: readyv3,
633bytes, hash34a676f8..., object1, retained as failure control. 03Dec:
6aeb3cf2-0037-4a11-9cb7-7f2429cfa0b0, delete_pendingv3, dispatched=true,
writer_settled=false, object0, absence=false, delete command
cc758043-ecc2-4fbb-b167-6f59cdd815ce/base2. Preserve its slot and command, no
force settlement/re-upload. Quota01Dec's three admitted never-dispatched rows
are deletedv3/absence verified/object0. Ordinary journals are all empty after
successful04Dec recovery. Both gates closed, network1/1 unchanged, VM forwards
removed, debugger never paused. No backendDDL/new APK/tool/dependency/cost.
