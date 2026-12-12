# C9 concrete SDK QA invocation preparation

Owner requested local preparation of missing SDK calls and a new APK/SHA before
any new runtime. C8 runtime is historical, immutable and remains installed.
Both gates were rechecked false;29Nov readyv3/exactSHA remains unchanged. No SDK
operation, fixture write, gate activation, new APK install or launch in this preparation.
No backendDDL/R1/D2, Linux/Docker/VM/relay/audit service, tool/dependency upgrade or cost.

## Packaging and authorization

Extend the existing candidate QA panel/leaf probes only. Normal app stays closed;
new `NOURA_PROGRESS_CANDIDATE_EXTENDED_QA` defaultsfalse and additionally requires
debug Android, existing QA flags, exact noura-dev origin, compiled A/B and shared
120admissions/45min,3logins/3logouts. Mount/open performs no I/O. Each operation
has a concrete confirmation and fixed metadata; cancel sends nothing. One attempt
per actor/operation/process; duplicate taps share a busy fence. Unexpected allow
halts further actions, never follows/logs a signed URL or automatically cleans up.
No debugger SDK eval, token export, privileged key or Auth flow added to probes.

SDK lock: supabase_flutter2.17.2/supabase2.16.1/storage_client2.8.0. Verified current
changelog/docs; v3 changes require an upgrade, which is outside scope. Bucket
versioning must remain DISABLED; do not enable the new versioning alpha.
References: https://supabase.com/changelog/supabase-flutter-v3 and
https://supabase.com/changelog/object-versioning-lifecycle-policies and
https://supabase.com/docs/guides/auth/sessions . Inspect installed package source
and test concrete calls; current documentation does not override the pinned SDK.

## Fixed disposable families (A, UTC preference1)

- Negative04Dec:80603184-4690-4782-8c67-a313b93c1e8f. Seed through the existing
  durable photo journal/gateway with an explicitly confirmed packaged synthetic
  JPEG, stable ID, then exact readyv3/hash control. A/B/no-user-JWT each gets
  sign/upsert/copy/move/list once. Copy destination231a65be-8811-4e69-aa9f-0204717413fc;
  move destination5dab73e6-9456-4ca1-86d5-363de8ef0d4f. Never29Nov/07Dec for mutation.
  Signing2xx is drained/discarded before the SDK can decode a capability. Empty
  list stays unresolved, masked not_found needs independent positive control;
  no400/404/list result is absence proof. Stop immediately on unexpected allow.
- Stale session: capture only an existing A lease internally in RAM, lifetime
  <=2min and before JWTexpiry. Normal app local signout performs actual revocation.
  Only while fully signed out, send exactly one old-A SDK GET to the disposable
  negative photo. No login/refresh/token persistence/display in this helper.
  Preserve HTTP/semantic distinction and compare with fresh owner/object control.
- Quota01Dec: seeds e23cf163-5a5d-4dc6-b725-d7a774779d71 and
  5eabf7fd-a648-4ae1-9ac2-cefbd2ade154; concurrent contenders
  4a33d8ea-9f01-4a59-8891-a70a86d5e9ad and9a1dccac-64b8-4ae9-b6f7-dc53bf1e5118.
  Recheck exact fixture rows before new allocation;2seed reserves, then2SDK RPCs
  concurrently on distinct borrowed clients. No begin/upload. Require independent
  postflight exactly3active rows, one successful contender and no fourth slot.
  Explicit cleanup only known reservedv1/never-dispatched rows, same per-ID delete
  command, then privileged inspect proof deletedv3/absence_verified. Never infer
  success from a lost response or force-clear an unknown/dispatched writer.
  Stable IDs/commands live in this reviewed APK manifest across crashes; these
  reservation probes do not claim to exercise the ordinary upload journal.
- Race03Dec:6aeb3cf2-0037-4a11-9cb7-7f2429cfa0b0, delete command
  cc758043-ecc2-4fbb-b167-6f59cdd815ce. Reserve/begin only this exact fixture;
  hold the remainder of a real SDK upload stream after a bounded prefix, then
  explicitly delete expectedv2 while the writer is unresolved, release/abort the
  original stream once, inspect. No fabricated success or upload retry. Require
  actual wire ordering/postflight; otherwise mark ordering unproved. Unsettled
  writer stays delete_pending/holds its one03Dec slot, even with object0. This
  may intentionally remain as a quarantined QA fixture; no ordinary app journal
  is poisoned and no invented writer settlement/admin cleanup is allowed.
- Late callback: drain a real successful GET body for the disposable negative
  photo, hold its failure completion <=90seconds, then normal A->B or same-owner replacement. Release the old operation
  only after current session/new local draft is observed. Actual old SDK lease
  cancellation must not paint/unlock/clear the new form. Record whether this is
  a late cancellation/failure, not an invented successful payload. No image body
  is retained/replayed by this fault; there is no copied image buffer to revive.
  The product's15second SDK timeout is unchanged; record actual timing and do not
  claim a pending product future after it already timed out. No auto reload.

The upload stream is pulled by the actual HTTP client through BaseRequest; there
is no separate sink/pump that can hang if the server rejects before consuming.
Only<=128bytes of the first multipart chunk are offered before its12second hold.
This can consist of multipart headers, so prefix-held alone proves no server
authorization/publication ordering. Start/delete/release need actual wire and
privileged catalog witnesses before any race PASS. Existing15second I/O timeout
is unchanged. Fault arming doesn't make a late cancellation a success-payload test.

All fixture IDs, date families, JPEG SHA/dimensions and cleanup command IDs must
be saved in a machine-readable manifest and pinned into the build. Before runtime
independently verify photo rows AND exact Storage keys empty for all new IDs,
fresh A calendar/session and both gates closed. SDK-null lookup alone does not
prove object absence. On restart inspect known IDs; never blindly re-run a seed
or allocate new identities to hide uncertainty.

## Future runtime sequence after exact C9 SHA approval

Planned4process starts/hard5 with an explicit per-start ledger; no reset to evade
budget. Use04Dec negative fixture through controls, stale and late-callback tests;
delete only disposable targets after all controls. Keep29Nov read-only throughout.
Quota/race use separate dates and never reuse the ordinary app's journal slots.
Retain any unknown outcome unchanged, close both gates and restore network/faults/
debugger on completion, cancellation or blocker. Extended runtime scope already
authorized in principle; exact new APK still needs owner approval after build.

This preparation cannot establish Android/Storage PASS. Earlier core/native/ACK
cases must be distinguished by exact APK. M4 route/projection integration is a
separate unresolved product boundary; do not label full18cases/M3 accepted merely
because these SDK actions become invocable.
