# C7 pending-command recovery — preparation and next runtime

User authorized remaining QA and necessary runtime scope expansion. C6 core
extension created phase9b933a57-e7a8-489b-9b4a-b8db23fe6734 (07..11Dec), metrics
67e584a1-fdff-4f21-ac76-239ee8ee6e85 and988ae22f-a6b4-4a02-83df-b2d7b2356e8e.
First row70/80v1; end row71/79v1 ->71.5/79v2. Confirmation back to71 left one
original durable command0cf1b74e-39a3-4f7c-b2cb-96f798358dbd. Lookupnot_found;
no verified applied receipt. No manual purge/rekey/resend and no photo writes.
SDK/legacy gatesfalse; original29Nov photo, phase and metrics untouched.
See C6_EXTENDED_RUNTIME receipt. Historical C6 ledger/receipts stay immutable.

## C7 behavior

- Mount performs no journal/network read. Ordinary main write gates stayfalse.
- User chooses review: load original durable command, look up exact receipt.
  Applied retires only matching target. Unknown/rejected retains without retry.
- Only not_found may obtain a fresh server preview of the SAME key/envelope.
  This is not proof no prior write. Preview owner, command, immutable expected
  target, current scope and gateway proof must all match before offering confirm.
- Show original human-readable phase/metric data and fresh warning choices.
  Closing preview changes RAM only; never removes a durable unresolved row.
- Separate explicit confirmation: single-use issuer/scope-bound ticket, same
  durable row checked again, exact warning acknowledgement and fresh gateway
  validation, ONE execute of original key/envelope. No stage/overwrite/new key.
- Existing backend owner/session, original CAS and idempotency checks remain.
  A racing older receipt can make the execute unknown; explicit lookup remains
  authoritative. Only exact applied receipt retires; failures keep original row.
- Snapshot/form/session replacement invalidates UI and prevents an old callback
  clearing new form or painting a different session. No SDK/secret access in UI.
- No DDL, R1/D2 replay, frontend private key, dependency or infrastructure change.

## Exact next runtime binding

Build offline from C6 with the same debug package/certificate/x86_64/version5002
and existing candidate opt-ins. Bind actual new C7 SHA after build. C6 approval
is not silently treated as exact-C7 approval; do not install/run unbound APK.
Use Pixel_7/noura-dev and existing A/B, preserve all app data and29Nov photo.
Start with SDK/legacy closed: fresh A snapshot -> review existing pending key,
verify original11Dec71/79 target -> close review once (pending must remain) ->
review again -> explicit confirm -> require exact old ID v3, one receipt and
empty command journal. If outcome unknown, preserve same row and reconcile;
never operator-edit storage. Reopen same APK and verify phase/range/metrics.

Then continue new phase07..11Dec fixtures: compare +1kg/-1cm, native preview
cancel0writes, two new dated synthetic private saves with explicit confirmations,
restart/compare and timed/lifecycle RAM checks, A/B/anon and remaining reviewed
lanes. Open SDK only for image window; legacy staysfalse. Retain29Nov throughout.
Existing per-process120admissions/45min,3logins/3logouts. C7 planned3starts/hard5;
all starts recorded, no silent resets to extend budget. Close BOTH gates and
restore network/debugger/fault state on completion, cancellation or blocker.

Advanced negative/race/quota lanes are authorized in principle by latest user,
but require a concrete reviewed invocation before dispatch. C7 recovery work
alone does not establish all18cases or M4 integration. Do not infer full Android
acceptance from local tests or from a previous APK. Infrastructure cost0VND.
