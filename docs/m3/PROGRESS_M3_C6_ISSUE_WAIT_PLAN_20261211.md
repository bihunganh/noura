# C6 bounded natural issue-time wait — local preparation

C5 was installed and exercised under exact-SHA approval. Storage owner GET200
matched the retained JPEG hash; B and signed-out anon received400/NoSuchKey
with server actor evidence. This establishes bounded non-disclosure with an
owner positive control, not an explicit403 or full RLS/18-case acceptance.
C5 issued no new photo: calendar validation failed before native selection.
At that actual invocation remaining minus TTL was184662microseconds, proving
local now preceded issued_at. No stable clock-offset/root-cause claim is made.
Both gates are closed, A restored, faults/debugger disarmed, journals empty.
See PROGRESS_M3_C5_RUNTIME_20261211.receipt.json; preserve historical C5 source.

## Local C6 change

- WAIT_FOR_ISSUE is an additional compile opt-in, defaultfalse, requiring debug
  Android, reads and pinned candidate actor policy. Ordinary app stays closed.
- Context/snapshot and confirmation preview may await their positive issue gap
  once, at most2seconds. They read the real clock again and retain strict
  now>=issued_at, original absolute expiry and shrinking monotonic budget.
- Recheck the original session lease after wait. Oversleep, stopped/backwards
  clock, expired TTL, session replacement or gap above2seconds still fail.
- No clock adjustment, JWT change, acceptance tolerance, TTL extension, retry,
  new HTTP request, infrastructure, dependency or backend change.
- Injected wait is allowed only by literal HTTP loopback testing constructor;
  default diagnostic gateways retain historical strict behavior.
- Existing candidate QA transport, budgets and exact photo protection retained.

## Proposed runtime after exact C6 SHA approval

Replace C5 in-place on Pixel_7/emulator-5554; preserve app data. Only noura-dev,
existing pinned A/B. Gate SDK open for the bounded window; legacy alwaysfalse.
Carry forward C5 QA plan order and limits (120admissions/45min/process,
3logins/3logouts, planned3starts/hardmax5), using a new C6 evidence record.
Recheck fresh snapshot and native preview, then one new synthetic end photo
05/12 on phase6d22a622-6f18-4e4a-916c-42de52b33c3e. Keep phase/metrics and retained
29/11 photo9da4e77a-1835-4447-87a5-349de7b9de23 read-only. No journal editing.
Upload lost-ACK plus repeat confirmation -> restart/same-ID reconcile -> two
photo comparison -> simulated and actual Android offline READS separately ->
restore network -> B own snapshot/direct foreign GET and signed-out anon GET ->
A return -> explicit selected new-photo delete with lost-ACK/repeat -> restart
same-ID reconcile. Close SDK gate and verify BOTH gatesfalse even on blocker.
Do not repeat successful probes unnecessarily or infer C5 runtime PASS for C6.
No quota/race/sign/upsert/copy/move probes, new actors, backend changes or R1/D2.
A new APK is prepared under existing authority, but not installed or run until
owner approves its exact SHA and this scope. Incremental infrastructure cost0.
