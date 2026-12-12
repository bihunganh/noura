# C5 QA preparation — local only until exact APK approval

Reuses C4 source and the approved hosted read-info compatibility patch. No
new backend DDL, infrastructure, dependencies, account or R1/D2 replay.
Normal application gates and the new QA_LAUNCHER define default to false.
Candidate-only QA wrapper is mounted explicitly after reviewed startup. No
probe, journal access or fixture mutation happens merely by opening its UI.

## Bound scope for the next APK

- Pixel_7/emulator-5554, noura-dev only. Preserve the existing app data.
- A/B are the existing pinned actors from the C1 manifest. User signs in B.
- Retained target: A photo 9da4e77a-1835-4447-87a5-349de7b9de23,
  2026-11-29, ready v3, SHA-256
  421b1b915e8addee241b9956f703cb7f97093fdaf09d1631826fa8a181e3df8c.
- A positive control downloads and hashes this exact JPEG, wipes it, and never
  exposes an image, URL or bearer in QA output. B and true signed-out anon
  issue the same authenticated-endpoint GET. At most one of each per process.
- maskedNotFound is separate from denial, invalid authentication and failure.
  A successful exact-hash owner control, fresh valid B scope and independent
  exact ready catalog presence are required to interpret masked rejection.
  Anonymous gateway rejection is not relabeled as PostgreSQL RLS evidence.
- One new synthetic photo on 2026-12-05, UUID generated once by the existing
  durable submission flow after explicit native JPEG preview/confirmation.
  Existing phase/metrics and retained 29/11 photo are read-only in this slice.
  Do not reuse the C4 deleted photo ID or modify preexisting pending rows.
- Faults are chosen explicitly under current A scope. They do not dispatch.
  A transport ACK is discarded only after an actual 2xx response is drained.
  Exactly the following matching inspect is blocked BEFORE network to leave
  pending durable for restart. Next normal reconciliation uses the same ID.
  No fake success, alternate host, exported bearer or journal editing.
- ACK faults refuse the retained 29/11 object. Only the newly created photo
  is selected for deletion. App confirmation and exact catalog absence remain
  necessary; success must not imply physical provider/backup byte erasure.
- Shared candidate budget remains 120 requests/45 minutes per process, with
  three local logout slots and at most three logins. Plan three process starts,
  hard maximum five; no silent restarts to extend a budget. Fault-blocked
  attempts consume admission budget but are not counted as wire dispatches.

## Execution order after exact-SHA approval

1. Recheck deployed read-info helper, closed SDK/legacy gates, target photo
   state/hash/object presence, clean photo journals and actor bindings.
   Activate SDK gate only for this window; legacy stays false.
2. A owner-control GET. Select native synthetic end image for 05/12. Arm upload
   ACK fault, return to app, explicitly confirm and tap again while busy.
   Verify exactly one upload/ID/object; app pending must remain after fault.
3. Restart same APK without clearing data. Verify same pending tuple, manually
   reconcile to ready v3 and retire pending without a second upload.
4. Load two-photo comparison. Arm offlineReads and reload. Old images must be
   removed, error displayed, no network read sent. Disarm and explicitly reload.
   This is simulated offline evidence only.
5. Separately interrupt Pixel_7 network for read-only image load, restore the
   original network state and explicitly reload. Record Android actual offline
   separately. Do not interrupt fixture writes or Auth with this step.
6. A positive control again if needed in this process. A logout, user B login,
   own Progress snapshot and one direct GET of retained A photo. No B writes.
   B logout; anon GET without a user JWT, then A login. No new account/anon login.
7. Select only the new 05/12 photo. Arm remove ACK fault. Return to app, explicit
   delete confirmation plus repeated tap while busy. Verify local quarantine,
   server delete_pending and object absence; exactly one remove request.
8. Restart same APK, inspect/reconcile durable deletion. Require deleted v5,
   exact absence and empty delete journal without a second remove. Verify the
   retained 29/11 photo/phase/metrics unchanged, and A/B snapshot separation.
9. Disarm RAM faults, close SDK gate, verify BOTH gates false. Restore network,
   disable debugger pause, retain exact fixture/evidence and report limitations.

Unexpected allowed foreign bytes, new signed capability, request-budget limit,
scope mismatch or unknown writer outcome stops that lane. Preserve journals
and exact IDs; do not auto-resend, rekey, retire or clean unknown outcomes.

This plan covers requested B/anon, offline reads, repeat-confirm and lost ACK.
It does not confer full 18-case acceptance, quota/race/sign/upsert/copy/move
runtime permission or transfer C4 Android PASS to C5. New runtime approval must
bind the built C5 SHA and this plan. APK preparation is already authorized.
