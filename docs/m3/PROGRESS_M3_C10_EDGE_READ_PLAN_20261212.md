# C10 — session-checked private photo read · 12/12/2026 · M3 PARTIAL

## Authorization and retained state

Owner approved one Supabase Free Edge Function exception to check live sessions
when reading photos. Flutter + Supabase Free and extra cost0VND remain fixed.
No Linux, Docker, new VM, external relay, tooling/dependency upgrade or D2/R1.
C9 exact-SHA runtime authorization does not cover a replacement APK; prepare C10
locally and present its actual SHA before installation/runtime. No C10 Android
result is claimed by local checks or the closed deployment.

29Nov photo9da4e77a-1835-4447-87a5-349de7b9de23 remains readyv3,
SHA421b1b915e8addee241b9956f703cb7f97093fdaf09d1631826fa8a181e3df8c,
object1.07Dec also retained. Never mutate/sign/copy/move/upsert these objects.
03Dec6aeb3cf2-0037-4a11-9cb7-7f2429cfa0b0 remains delete_pendingv3,
writer_settled=false, object0, commandcc758043-ecc2-4fbb-b167-6f59cdd815ce/base2.
Do not retry upload/delete, re-key, force settlement, release its slot or remove
the intent.04Dec synthetic readyv3/object1 is the existing failure control.
Ordinary journals, photos and intents are not modified by this transition.

## Implemented boundaries

`supabase/functions/noura-progress-photo-read/{index.ts,handler.mjs}` implements
one bounded POST, exact DEV origin, owner/photo UUID only, user JWT witness before
and after the server-only Storage fetch, readyv3/object/settled state and exact
JPEG length/SHA. It never accepts a fetch URL, returns a signed capability, logs
bearer/image/private key or exports server credentials. POST responses are
private/no-store, no redirects/cookies, <=5MiB,12second server timeout, max4active
per isolate. Local owned byte copies are cleared, with no provider secure-erasure
claim. Global provider quotas remain a limit, not an app-wide rate-limit claim.
Gateway JWT verification remains enabled. Platform-injected server environment
is used; credentials were not fetched or printed. No dependencies were added.

The Flutter private SDK transport still invokes locked `storage.download` then
translates its GET into this Edge POST with the same frozen user lease. Response
MIME/no-store/version3 and existing SHA/5MiB/15second/epoch guards remain. RPC,
upload/remove, confirmation and durable command journals retain their authority.
QA negative reads use the same Edge path. A separate explicit canonicalRead
probe exercises the old authenticated Storage byte path, never follows a URL.
Two private RAM stale leases (Edge and canonical) expire within2minutes/before
JWT expiry. Scope/expiry notifications refresh the QA actor label. Offline and
late-read-failure injection recognizes the Edge POST; successful bytes are never
replayed as a synthetic late response.

`supabase/proposals/progress_photo_edge_read.sql` checks exact prior function
MD5f6f8dabbe7cea6f8796dbb2ca36f3453 and both gates closed, denies direct user
byte GET while retaining owner-ready get_authenticated_info and existing writes.
New RPC edge_photo_inspect is authenticated-only SECURITY DEFINER with fixed
search_path and strict live-session/owner/gate/ready witness. Rollback closes both
gates, revokes the new RPC and never reopens the known failing byte GET path.

## Closed deployment and cache retirement

Applied migration progress_photo_edge_read_c10 to noura-dev only. No fixture
mutation. New allow function MD5:13dae089bbba72c24566027483317eba.
Function id87d2f64e-2581-48e8-85a6-2166bb491e28, version1, verify_jwt=true,
bundleSHA244c50b5a2d2c724085f5bc835dcf503125ea35de385e17aa564fc20ef040f30.
Fetched deployed source equals the two submitted file payloads. Submission via
PowerShell Raw adds a trailing CRLF; payload and local-byte hashes are distinct
and must be recorded rather than misrepresented as byte-identical local files.
Unauthenticated no-key/no-JWT POST returns401 at gateway; this is not a successful
authenticated photo-read test. Function ACTIVE does not mean the photo gate open.

Dashboard read-only Auth page shows access-token expiry3600seconds. No Auth Save,
billing or plan change. Transition sets edge_read_not_before to deployment-time
+3660seconds: **12/12/2026 03:18:12.469 Asia/Saigon**
(2026-12-11T20:18:12.469327Z). edge_read_attested_at stays NULL. Both photo gates
remain FALSE. Floor alone does not establish CDN eviction or authorization.
The historical C9 old-A canonical CDN200 remains FAIL, never rewritten as PASS.

After exact C10 runtime approval, wait until that floor has passed. With the SDK
gate still closed, inspect retained metadata and run exact canonical denial probes
using a fresh A session, B and no user JWT. The known object must still exist;
masked absence without this control is not independent denial proof. Record HTTP,
semantic code, cache headers and times without credentials. Any returned bytes,
redirect, signed capability or unclear result stops the cutover, leaves both
gates closed and preserves pending. No protected-photo mutation or forced purge.
Only after adequate canonical retirement witnesses may attested_at be written
>=floor and the SDK gate be opened for the approved bounded QA window. Legacy
gate stays false. Test direct path denial again under the open SDK gate; an
origin policy check alone cannot rule out a previously cached reply.

## Planned C10 runtime, not performed yet

1. Bind exact APK SHA/signature/source; install -r on existing Pixel_7 only,
   no data-clear/journal rewrite. No debugger pause/SDK evaluation or extra login.
2. Closed-gate canonical retirement witnesses above, then conditional attestation
   and SDK enable. If unavailable, remain closed; no paid feature or workaround.
3. A Edge reads cold/warm04Dec with exactSHA and no-store/version headers, ordinary
   open/reopen/compare on retained photos.29Nov read-only,03Dec pending untouched.
4. A/B/anon actual SDK negative operations under existing fixed-target manifest;
   no automatic follow of a signed URL, no repeat mutable negatives. List200empty
   stays unresolved unless an appropriate control establishes filtering.
5. Warm Edge, capture private stale leases, normal logout204, prove captured
   session removed via fingerprint only. Before expiry call both old-A Edge and
   canonical once; require denial while fresh A control works. B/anon isolation
   uses the same existing object and scope. Auth401 alone is separately labeled.
6. Existing approved late read failure after A→B, offline/busy duplicate checks
   on the ordinary app. Never replay successful image bytes; do not manufacture a
   second03Dec writer or force its pending result. Additional safety boundaries
   such as mid-read revocation/delete may remain unverified and must be reported.
7. Planned <=4process starts, hard5; shared120forwarded app requests per45minute
   process,3login/3local logout. Each Edge read invokes up to3internal requests;
   those are separately bounded and not counted as app counter entries. No new
   infra or paid overage. Exhaustion/unexpected allow/unknown mutation stops QA.
8. Close both gates even on failure/blocker; final read-only retained state and
   receipt. Preserve pending whenever response is unclear. No whole-M3 acceptance
   until remaining runtime requirements have real evidence.

## Local evidence

Preparation evidence: %LOCALAPPDATA%/NouraAI/validation/20261212-m3-c10-edge-read-preparation.
Node native24tests (fake Fetch, not hosted Deno runtime); Windows cached native
PostgreSQL37checks (no Storage API), focused Flutter71checks passed. Full required
format/analyze/test/web and QA-enabled UI are recorded in the preparation/build
receipts after completion. Root format has an existing generated Windows build
path failure; source lib/test format is separately checked. Security advisor's
new SECURITY DEFINER warning is intentional authenticated RPC scope, locally
reviewed; existing unrelated advisories are preserved, no whole-project clearance.
No get_project call or API-key export. Build once from existing offline cache.
