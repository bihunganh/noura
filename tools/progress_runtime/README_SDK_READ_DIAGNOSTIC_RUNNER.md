# Separate SDK context diagnostic runner — offline preparation

Owner authorized integration and offline review on 2026-12-07. This is a new
runner, scope identity and source capsule. The consumed SR run, its wrapper,
246 source pins and all old evidence stay byte-identical. New live/start flags
are false. No Auth start, fixture, Storage or native operation is authorized.

## Integration

The new Dart runner reuses the frozen `SrScope` and independent `SrGuard` for
exact order, A/B M2 ownership, route, bearer, body, nonce, timebox and stop fence.
The copied SDK flow keeps six Auth plus twelve context/read/lookup requests,
ordinary gateway configuration, captured lease, zero preview/execute dispatch,
zero pending writes and verified-current-own-session-only local cleanup.
It adds a bounded stream observer to the existing two context responses; there
is no additional diagnostic request, gateway hook or DEV proxy.

Only the pure classifier/enums are reused from the old offline module. Its
loopback-only probe and synthetic report are never turned into live output.
The new producer explicitly emits `LIVE_SDK_READ_CONTEXT_OBSERVATION_V1` only
from its real SDK constructor; the literal-loopback constructor emits a distinct
synthetic kind. A report contains eleven fixed fields: version, evidence_kind,
request_id, actor, candidate, sdk_outcome, runner_policy, scope_before,
scope_after, dispose_failed, http_status. No raw body, prefix/hash/length, owner,
nonce, timestamp, credentials or exception is copied into it.

The observer holds at most 4,259,840 response bytes in RAM and discards them on
completion, failure, overflow or operation end. It forwards bytes unchanged.
SDK acceptance remains authoritative; observer overflow/unavailability is not
an extra gate. Runner UTC/version1/current-expiry checks remain strict. No clock,
JWT, TTL, backend or private-lease policy is relaxed.

## Parent and start boundary

`sdk_read_diagnostic_runner.py --check` verifies this package offline. `--live`
fails at `DIAG_AUTH_START_NOT_APPROVED` before hidden prompts, live-root/claim
allocation or child process while the prepared wrapper is locked. There is no
unlock, approval synthesis or automatic retry command. A future owner-approved
start needs a separately pinned diagnostic start record, M2 idle, fresh exact34
metadata and hidden local inputs. Old SR start approval is not reusable here.

The child checks permission, source pins, metadata and claim before creating its
exclusive PID marker or reading credentials; it then checks the marker again.
The launcher discards raw child stdout/stderr and writes one-shot status. A
stopped run still requires admin postflight. No rerun, automatic reconciliation,
old-key retirement or rewrite of prior result/assessment is performed.

The parent inspector rejects unknown fields, unrecognized codes, wrong evidence
kind, actor/context/HTTP binding, order/count drift and malformed result shapes
before printing a fixed sanitized subset. The success finalizer additionally
requires the unchanged original exact18/all cases/cleanup checks, both complete
SDK-accepted context records, claim/source/preflight bindings, child exit0 and
fresh unchanged exact34 postflight. Synthetic output is rejected as live.

## Offline verification

New loopback integration tests exercise genuine pinned SDK calls with fabricated
responses and synthetic sessions against a local HTTP peer. They do not sign in
to DEV or validate server JWT signatures. Existing offline suites retain a
literal-loopback socket fence. Cross-language exports remain synthetic and are
checked with an explicit offline-only validator mode; the live finalizer refuses
them. Finalizer models write only into mocked temporary directories.

## Limits

Observer stopwatch/clock boundaries differ from private SDK checks. Public scope
hints do not expose the captured lease; `dispose_failed` sees wrapped client close
only. Observations are candidates, not historical root-cause proof. The previous
SR body/exception was discarded and cannot be reconstructed. No native/Android,
writer, Storage or M3 acceptance follows from this offline review.
