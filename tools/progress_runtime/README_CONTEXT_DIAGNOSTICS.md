# Context diagnostics v1 — offline only

Authorized: offline diagnostics following the stopped SDK reader run. No new
Auth, SDK retry, admin query, SQL fixture, device action, Storage, write gate or
dependency change. The consumed SR source capsule and all four run files remain
unchanged. This is a separate test/runtime support module, not a product change.

## What is implemented

`test/runtime/support/progress_context_diagnostics.dart` contains:

- A pure, RAM-only candidate classifier using the existing protocol/date helpers.
  It distinguishes envelope shape/field/binding checks; configured/unconfigured
  preference; timezone/calendar/date/timestamp shape; positive/max TTL; issue time
  relative to observer clock; expiry; and estimated monotonic budget exhaustion.
- An `OfflineContextProbe` that invokes the unchanged ordinary gateway's context
  path against literal HTTP loopback only. There is no live constructor or retry
  launcher. DEV/HTTPS, localhost aliases, a different backend, repeated use,
  non-context methods/routes and redirects are rejected before forwarding.
- A bounded response-stream observer: copies at most 4,259,840 bytes in RAM,
  forwards the original bytes to SDK unchanged, and discards its own buffer on
  EOF/error/limit/end. It does not write a body, prefix, hash, length, token,
  owner, nonce, timestamp or exception into diagnostic output.
- Independent observations of SDK accepted/null/rejected result, public scope
  before/after, wrapped HttpClient close failure, and SR UTC/version1/expiry policy.
  The report has fixed enum/boolean/HTTP-status fields and fixed evidence kind.

Normal SDK/calendar validation is authoritative and unchanged. The observer
cannot make an ineligible context acceptable, retry a request or clear pending.
A deliberately tiny observer RAM limit still allows the unchanged SDK to accept
a valid response, proving that an observer classification is not a second gate.

## Output contract

The report has exactly: version, evidence_kind, candidate, sdk_outcome,
runner_policy, scope_before, scope_after, dispose_failed, route_blocked,
http_status. Candidate and policy are enums; status is a public HTTP integer or
null. `toString()` serializes only this report. Unknown wire keys/values and raw
parser/transport exceptions are never copied to it. IDs/tokens are transient SDK
inputs only. Evidence kind is always
`SYNTHETIC_LOOPBACK_CONTEXT_DIAGNOSTIC_NOT_LIVE` in this module.

The SDK is tested with a synthetic in-memory session, auto-refresh disabled.
No sign-in/refresh/logout requests are part of these tests. The real HTTP peer is
a literal local server with fabricated responses; the private keys/health/error
sentinels in negative tests are synthetic. No server JWT signature is proved.

## Observational limits

`configuredCandidate` is not PASS or authorization. The observer's receive clock
and stopwatch do not start at exactly the same instructions as the private SDK
checks. Near a deadline, observer and SDK may disagree. Record both observations;
do not relax TTL, change the clock or substitute observer acceptance for SDK.

`scope_before/after` are the public scope hints, not direct visibility into the
request's private captured lease. An unchanged scope does not prove that every
private lease check passed. `dispose_failed` observes wrapped HttpClient.close;
false does not prove that all higher-level Postgrest disposal completed normally.
An accepted candidate followed by SDK rejection may therefore remain unresolved.

The prior SR response body/exception was discarded. New synthetic reproductions
do not diagnose that historical run retroactively. In particular, demonstrating
the future-issued guard is not proof of original clock skew. The original clock
probe interval included zero and remains inconclusive.

## Integration boundary

This module is NOT injected into the consumed SR runner; its source hashes must
remain intact. No RETRY1 identity/capability has been created. A future separate
runner/capsule must integrate the enum-only classifier/stream tap with its exact
18-request guard and source/claim/metadata checks, validate the diagnostic schema
in its parent finalizer, and keep raw child output discarded. Its build/review
does not authorize Auth start. The loopback probe must never proxy DEV or become
a remote mutation/test-hook bypass. A different live evidence kind needs its own
reviewed producer, not relabeling synthetic output.

## Verification scope

31 Dart tests run the actual frozen SDK against a loopback HTTP peer, including
the retained PG17 context fixture, binding/shape/timestamp/TTL failures, stale
scope before and during request, disposal failure, timeout/redirect, RAM cap,
redaction, remote-factory rejection and SR policy versus SDK acceptance.
The existing full suite remains required and live tests default SKIP. Historical
SR01PASS/SR02incompleteFAIL/6NOT_RUN, old25/3 ledger and M3 PARTIAL remain unchanged.
