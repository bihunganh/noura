# M3 issued-time B1 offline build

This is the owner-approved **offline** build. It grants no Auth/DEV permission.
The approved proposal, fixtures, consumed runners and raw claims remain immutable.
New live entry points reject before package, input, root or child creation.
No environment switch enables a real endpoint. No credentials are prompted or
discovered. `run_id=null`; the new capsule cannot activate previous start files.

## Files and use

`progress_issued_time_observation.dart` records RAM-only endpoints and returns
the exact native UTC value read by its SDK clock hook. It performs no offset,
rounding, wait, retry, tolerance or calendar adjustment. Only integer differences
and fixed enums/flags can enter the report. Clearing references is not a secure
RAM-zeroization claim. Observation is instrumented and adds overhead.

`progress_issued_time_runner.dart` uses the frozen `SupabaseProgressGateway`
through its loopback testing constructor **without mutation enablement**. The
same unchanged `_rpc`/`_context` validation runs, including dispose and lease
checks. This build exposes only literal-loopback/synthetic configuration. A
future separately approved production entry must use the ordinary production
constructor; the offline endpoint exception is never a live factory.

Four ordered attempt slots: A password login, A getUser/exact UID verification,
one genuine context, own verified A local logout. Only a synthetic password
prefix and the approved A alias are accepted locally. JWT ownership uses the
frozen R0 verifier; the inherited conservative720s token-life precondition is
retained as a runner check, not an Auth/JWT TTL setting change. No B, refresh,
read snapshot, lookup, write, Storage, proxy, redirect or certificate bypass.
Body bytes are buffered and checked before send; slots reserve before sockets.
The guardian blocks implicit retry routes, including Auth retry of a reserved
slot. Headers and complete response streams are tracked separately. A transport
failure after dispatch is unknown and prevents all further requests/cleanup.
Known SDK rejection after a complete response permits only reserved own logout.
A204 local logout establishes request acceptance, not access-token revocation.
New/changed unverified session tokens cannot be logged out by this runner.

`progress_issued_time_offline_test.dart` is an actual FlutterVM/SDK producer
against a literal127.0.0.1 server with synthetic tokens only. It covers all14
approved fixtures and transport/session/output regressions. With no environment
input it only runs tests. The Python launcher can request one exclusively created
`result.json` beneath its own `noura-issued-offline-*` TEMP root; no other output
file path, credentials, URL or key is an input. Source-pinned Dart fixture cases
never load the existing real configuration. The output kind is always SYNTHETIC. The launcher passes that actual Dart receipt
through the real synthetic controller and all four fake admin/oracle actions,
so its five-step postflight model is also exercised end to end.

`issued_time_runner.py` independently validates every result field, integer range,
binding, trace, cleanup proof, delta identity and the obvious impossible accepted
future-time combination. JSON duplicates, arbitrary text/error/stack/body/raw UTC
time/JWT/secret/unknown fields are rejected. It never finalizes a live PASS.

`SyntheticController` models five ordered actions with durable reserve/dispatch
ACK/reply journals: project-pre, exact34-pre, offline App result, exact34-post,
project-post. There is no connector inside it. Synthetic claims exist only in
explicit TEMP test roots, are exclusive and labeled SYNTHETIC/run_id=null.
It reuses the frozen exact34/freshness/ACL/flags/Storage0 metadata oracle, not
relaxed or freshly fetched metadata. Unknown dispatched outcome blocks further
calls; known valid App rejection can reach the reserved postflight. Wrong or
stale metadata stops the model. Nothing here reads DEV.

## Sealed timing/output limits

Signed differences: integer microseconds in [-86400000000,+86400000000].
Monotonic durations: integers in [0,120000000]. SDK callback count0..16;
larger counts become null/unavailable. Missing, multiple, wrong-order or lost
frame binding produces null timing fields, not invented zero. Over-range or
accepted-future inconsistency clears numerical fields and flags the reason.
Otherwise retain I-O,I-G,G-O,U-I,U-G and wall/monotonic dispatch durations plus
clock-read bracket durations. No absolute times/counters/body hashes are saved.
One valid hook with I-G>0 makes the frozen future-time predicate true on that
returned value. This does not prove it is the sole or historical failure cause,
clock accuracy, or a calibrated server/client offset. A rejected nonfuture frame
still has other guards/lifecycle possibilities. The old100ms engineering pad is
not an SDK tolerance and is never subtracted from the retained deltas.

Watchdogs: native connection/request15s, lease readiness2s, core90s/all requests
120s; synthetic controller reserve15s/reply15s (App150s), whole model180s. Parent
offline child150s, with stdin/stdout/stderr discarded and a sanitized environment.
Unknown outcomes are retained as unknown, never retried. A budget failure cannot
grant extra postflight calls. `--offline` invokes the pinned existing Flutter
bootstrap without pub/version updates; no runtime/tool/dependency upgrade.

```powershell
python tools/progress_runtime/issued_time_runner.py --check
python tools/progress_runtime/issued_time_runner.py --offline
python tools/progress_runtime/issued_time_offline_checks.py
flutter --suppress-analytics --no-version-check test --no-pub --reporter expanded test/runtime/progress_issued_time_offline_test.dart
```

The full Python suite uses a locked TEMP model of consumed adapter295 (and
inherited locked TEMP models of older capsules). Actual activation flags/claims
are never edited. Every real source/evidence pin is verified before/after.
On Windows, the new suite adapter supplies the exact Python environment to Git
checks, preserving injected empty config values through inherited unittest
environment mocks. It never removes Git config or weakens branch/index checks.
Local reviewed code is not independent review, live SR completion, or M3 acceptance.
Before any B2 discussion, prepare a separate sealed production entry/start/run
packet, fresh metadata strategy and own-secret-input launcher for explicit owner
approval with M2 idle/session impact acknowledged. None is activated by B1.
