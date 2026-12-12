# Clock capture helper/controller — offline build

The owner approved the plan and this build/review only. No DEV measurement, Auth,
clock/TTL change, fixture or Storage operation is authorized. Approved proposal,
271 pins and consumed SDK246/diagnostic262 sources remain unchanged. Build/start
authority is in a separate capsule; its live/measurement flags default false.

The standalone Dart helper uses only dart:io/core/async/convert: local UTC reads,
one continuous Stopwatch and exclusive files. It receives only fixed sample/nonce
commands, never SQL, server payloads, credentials or exception text. Each event is
flushed to disk before ACK. BEFORE precedes connector dispatch; AFTER follows a
validated matching reply. PID/instance/runtime/helper/frequency/sequence and tick
bindings are checked by Python. Canonical bounded stdin rejects duplicate keys.
Windows text-pipe CRLF is accepted only as a line delimiter. This installed SDK's
dart.exe starts a dartvm.exe child; the helper uses the existing, pinned dartvm.exe
directly so the child PID must equal the captured PID. Both binary hashes are
checked. No DartDev/pub/analytics or download command is needed. Startup failure
closes the child and pipes before returning a fixed error code.
10-second query and120-second capture timers stop locally; they do not cancel a
remote query. A stop event/claim is retained and cannot be silently overwritten.

The controller has no network implementation. It gives the bridge one reserved
action at a time and journals DISPATCH before connector invocation. The only
actions are the exact plan's two project reads and five maximum admin SELECTs.
No Auth, PostgREST, direct database connection, HTTP Date, NTP or settings command
exists. The injected bridge can call only list_projects/execute_sql; its SQL text,
target, ordering, dispatch ACK, attempt counts and deadlines are checked.

The bridge's actual connector must be supplied by the conversation's Supabase
tools during a separately approved future run. This repository does not contain
connector credentials or a hidden background network client. The controller pipe
adapter sends `next`, `dispatch`, `reply`, `ambiguous`, `finish` JSON commands;
the reviewed `driveClockProbe` function handles that sequence. Bridge scope has
project_id plus exact query text for CP01/CP02/CP03 and EXACT34_PRE/EXACT34_POST,
loaded from the pinned plan files, not from untrusted replies.

Unknown/rejected/timed-out connector outcome produces POSTFLIGHT_PENDING; no retry
or postflight is sent while completion is unproved. Once a valid clock reply is
known received, a helper/quality failure skips remaining CPs and permits bounded
postflight. A reply with bad nonce/fields is not used to claim the original call
finished. Raw errors and unrelated project metadata are never written to output.
Validated server clock data is retained even if the AFTER capture fails.

Classification uses exact integer/Fraction arithmetic and the approved 100ms pad,
wall/monotonic and endpoint/window limits. Zero-touch/overlap is inconclusive.
No midpoint/RTT symmetry or intersection assumption is introduced. Synthetic
captures and metadata wrappers always carry a distinct kind; they are never
converted into live evidence. No result awards SDK/M3/native acceptance.

`python -B tools/progress_runtime/clock_probe_controller.py --check` verifies the
build and historical evidence offline. `--serve` must fail at
CLOCK_MEASUREMENT_NOT_APPROVED before root/helper/claim/actions while locked.
There is no unlock or owner-approval synthesis command. A later start needs a
pinned explicit clock-start record, new one-shot identity, fresh exact34 metadata
with the unchanged freshness oracle, and the already approved bounded schedule.

Offline verification:

- `clock_probe_offline_checks.py` runs the inherited suites under literal-loopback
  DNS/socket fencing, using TEMP copies for consumed preparation expectations.
  Real wrapper flags, hashes and consumed run roots are never edited.
- Dart state tests cover order, identity, counter reversal and fixed output.
- Python synthetic controller tests cover shape/budget/stop/postflight/math; real
  local Dart IPC tests read the local clock only and prove flush/ACK/PID/timers.
- `node --test tools/progress_runtime/clock_probe_bridge_test.cjs` injects fake
  connectors, including unresolved promises. It does not call Supabase.

Durability here means explicit file flush/fsync calls observed during ordinary
process operation. It is not native crash, storage hardware or power-loss proof.
Stopwatch/wall sampling cannot prove absence of every clock adjustment or absolute
UTC accuracy. Existing metadata freshness may reject large skew before CP01; that
guard is not relaxed. Real connector/TLS/DEV round-trip behavior is still untested.
