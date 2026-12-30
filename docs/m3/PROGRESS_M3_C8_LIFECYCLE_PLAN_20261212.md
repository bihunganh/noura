# C8 private viewer lifecycle correction

C7 exact APK runtime proved the original pending-command recovery, two new
native photo saves, reopened pair, numeric delta, selected delete/remove-ACK
recovery and A/B/anon read non-disclosure. Timed expiry observed52.386s from
ready. Real Home3s/resume before expiry FAILED: controller remained ready with
two frames. See immutable C7_RUNTIME_20261211 receipt and local screenshots.

## Local change

- Observe Flutter OS lifecycle in the private-media provider's owned lifetime.
  Only resumed is foreground; unknown/inactive/hidden/paused/detached are closed.
- On each foreground transition invalidate the media epoch and binding, revoke
  held encoded buffers and notify the panel to evict its own decoded providers.
- A background read cannot start. A reply begun before suspension stays stale
  even after resume; it cannot paint, unlock, or replace a newer pair.
- Resume never reads automatically. Bind current owner/snapshot choices again;
  user explicitly selects and loads. Scope/provenance/TTL checks remain intact.
- Do not clear Progress drafts, Auth, database journals, native picker preview,
  global image cache, or any server rows. No secure RAM-erasure claim.
- Add controller and real Flutter lifecycle/provider regression tests, then
  repository-required format/analyze/full test/web checks and one offline APK
  build with cached toolchain/public frontend config privately validated.

## Runtime boundary after exact new SHA approval

Pixel_7/noura-dev, same package/certificate/version5002/debug x86_64 and existing
candidate opt-ins. Preserve29Nov and07Dec ready photos;11Dec remains deletedv5.
Use a current-owner read-only pair29Nov/07Dec in the all-date range. Explicitly
load -> inactive/Home -> prove frames revoked and owned providers removed ->
resume without automatic GET -> select/load afresh -> timed expiry <=60s.
Retain metric71/79v3 and the recovered original receipt, all journals empty.
No fixture write is needed to reproduce the lifecycle correction. Expanded QA
is already authorized, but advanced race/quota/negative invocations still need
concrete reviewed bindings before dispatch; do not infer all18cases or M4 PASS.
Planned3process starts/hard5,120admissions/45min and3logins/3logouts per process;
no silent reset to evade limits. Both gates closed outside an explicit image
window and on completion/blocker; legacy staysfalse throughout. No get_project,
backendDDL, D2/R1 replay, dependency/tool upgrade, infrastructure or added cost.

Preparation is already authorized. Exact new APK runtime approval remains the
owner's final step after build/SHA/certificate/source verification, per their
explicit artifact-bound instruction; do not reuse exact-C7 approval for C8.
