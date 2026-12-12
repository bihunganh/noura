# B2 RETRY1 A-only — fresh proposal, no live approval

This derivative preserves the consumed original B2 packet and locked root.
Original B2 consumed one project read, zero SQL/Auth/context calls. This attempt
proposes eight NEW calls: aggregate ceiling NINE including the previous read.
It does not repair/reopen the old root or reuse its start authorization.
New run, packet, manifest, start-record path, environment names and root namespace
are distinct. All old B2 source/evidence hashes are inherited and checked too.

Before any admin reservation, initialize the Node writer and complete a synthetic
roundtrip outside the live root. A kernel reset is an error: do not reserve or
accept on it. For each actual connector reply use `b2_retry1_reply_writer.mjs`
to write a NEW exclusive local spool file, fsync, close, read back and hash it.
Check the tool `isError` and VERIFIED_LOCAL_REPLY receipt, then independently
read/hash/parse the actual file before calling accept-admin. Missing/failing
write stops for review; never refetch a reply or issue another connector request.
The writer does not create the live root, change claims or call the network.
The Python accept guard still validates the exact healthy project/metadata frame;
an I/O receipt alone is not a valid admin reply and not runtime evidence.

The current owner instruction permits preparing/building/reviewing this packet
offline. It does **not** approve Auth, DEV metadata/clock measurement or a live
terminal. All previous sources, claims, receipts and raw evidence remain frozen.
The manifest and packet have separate roles: the manifest states the proposed
scope; the packet pins the exact files and keeps live/start flags false. A future
explicit owner-start record must bind this manifest and new prepared ID. There
is no start record, live root, admin/Auth claim or activation in this preparation.

Proposed maximum:8calls =3A Auth +1SDK context +2admin metadata SELECT +2project
reads. A is the existing M2 hunganh@example.com/618d36e7-fbef-4ae2-91f4-48f05e3e9a1e.
B is preservation metadata only: no B credentials, Auth or RPC. M2 must be idle
for an approved live start; M2 A may require login again. No new fixtures/Storage,
clock/JWT/TTL/freshness/SDK-guard changes or Flutter-gate opening.

## Production and offline paths

`progress_issued_time_b2_retry1_runner.dart` is a separate, source-pinned derivative of
the frozen B1 producer, not an edit to B1 or the product gateway. Production uses
the ordinary `SupabaseProgressGateway`, fixed exact DEV endpoint, native UTC
pass-through clock and no injected test lifecycle/clock/dispose hooks. A private
permit can only be acquired by authoritative Python preauth/source/preflight/
claim checks, an exclusive own-PID marker, and a second child check. Credentials
and SDK clients are not read/created before those checks. The production permit
is process-bound and monotonic-lifetime bounded. Loopback constructor cannot
return LIVE kinds. Both paths retain the four-slot A-only transport/body/token
guard, frozen lease checks, numeric-only context observations and cleanup rules.

`progress_issued_time_b2_retry1_live_test.dart` skips unless the new explicit opt-in is
approved. It does not reuse old R0/SR opt-ins. Its envelope contains exact run ID,
packet SHA, own PID and the strictly validated payload. Child stdout/stderr are
discarded by the launcher. A generic exception is never inspected for secrets.

`issued_time_b2_retry1_runner.py` pins B1 plus the new producer, manifest, launcher and
tests. Live/admin/child/finalizer modes deny before root/input/claim allocation
when current flags are false. Source/tool/evidence drift, wrong/old start record,
UID/token mismatch, foreign origin, B alias and stale metadata all stop.

`run_issued_time_b2_retry1.ps1` is dormant. It performs a preclaim launch-check, requires
a current M2-idle switch and exact approved preflight control path, and lets
Python read only DEV client key/A email/A password through hidden TTY prompts.
Echo fallback becomes an error. No key/password/email enters arguments, history,
files or logs. A email must match before the password prompt/Auth claim. Password
bytes are not stripped. Input delay triggers a fresh preflight recheck. There is
no automatic retry; after any stop return to Codex. Claims are never deleted.

## Future admin sequence — not executed during preparation

After a separate owner start approval, each of these four slots is reserved,
dispatch-ACKed **before** its MCP call, then accepted from the returned frame:

1. PROJECT_PRE — list projects, retain only the exact healthy DEV project.
2. EXACT34_PRE — execute the exact metadata query returned by Python. The query
   comes from pinned `issued_time_b2_metadata.READONLY.sql` using Python universal-newline read;
   never reconstruct it through Node/PowerShell raw SQL byte reads. Frozen exact34
   schema/ACL/history/account/preferences/Storage0 and freshness oracles apply.
   This SELECT wraps the unchanged original query and adds only a boolean
   comparing A email with A UID; false/missing blocks Auth. No actual email or
   password value is returned; B email is not read. The same boolean is checked
   in postflight, within the same two SELECT budget.
3. Only after the own-A one-shot and valid known result/launcher status:
   EXACT34_POST — same SQL, no extra clock/sample query.
4. PROJECT_POST — healthy project; fresh unchanged exact34 postflight required.

The root has a separate exclusive admin marker before slot1; the Auth claim is
created only after good hidden input and rechecks. Persistent reserve/dispatch/
reply files enforce order and one-use counts. No pending/unknown slot can advance.
Malformed or rejected admin reply locks the root for review, not another SELECT.
Host must bound each connector wait to15s; timeout is an unknown remote outcome,
not cancellation proof. The stateless ledger does not enforce that host timeout.
Unknown App dispatch blocks remaining cleanup and admin postflight until separate
review. Known SDK rejection can use reserved verified own-A local logout, then
the two reserved admin reads.204 logout is not JWT revocation proof.

Preflight is checked before bootstrap/input, after input and in the Dart child.
After a known local stop before Auth claim (for example B email), there is no
automatic prompt retry; any reopening is for owner/Codex review under the same
unused Auth budget and fresh preflight, without discarding admin evidence.

## Evidence and interpretation

B1 exact schema/math/ranges remain the context payload contract. Absolute SDK
times/counters, body/hash, nonce/JWT/session, errors/stacks and credentials stay
RAM-only. Persist signed delta/duration integers and fixed flags/enums/trace plus
run/packet/PID binding and approved admin metadata/step control files. Private
SDK budget is not instrumented. New positive issued-minus-SDK value, if correctly
bound, is sufficient for the frozen future-time predicate, not sole/historical
cause. Nonfuture rejection remains unlocalized. Inconsistent/absent/multiple/
overflow timing is unavailable, never invented zero. No100ms SDK tolerance.

The finalizer rejects synthetic kinds, wrong packet/run/PID/claim, unknown calls,
missing or stale postflight and namespace drift. Assessment is context-only;
there is no SR18/native/M3 PASS. Parent/bootstrap150s, request15s, source2s,
core90s/all requests120s and permit-check15s remain bounded. Windows descendant
process termination after parent timeout is not proved; no automatic retry or
claim reuse follows a timeout/missing result. No secure RAM-zeroization promise.

Safe offline preparation checks:

```powershell
python tools/progress_runtime/issued_time_b2_retry1_runner.py --check
python tools/progress_runtime/issued_time_b2_retry1_runner.py --bootstrap
python tools/progress_runtime/issued_time_b2_retry1_runner.py --offline
python tools/progress_runtime/issued_time_b2_retry1_offline_checks.py
```

These checks do not create a live root, prompt real credentials or send Auth/DEV
requests. Live commands are intentionally not a substitute for owner approval.
