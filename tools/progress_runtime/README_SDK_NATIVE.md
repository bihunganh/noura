# M3 SDK reader and offline native diagnostic

Only offline construction/review/APK inspection is authorized. Flutter and the
ordinary SDK write gate stay closed. No live Auth, install, launch, device query,
new DEV fixture, Storage or writer capability is included in this build.

## SDK reader

`sdk_read_runner.py --check` is offline. `--live` fails before prompts/claims
unless a separately pinned owner start record and fresh preflight exist. The
scope fixes 18 ordered attempts (6 Auth, 12 context/read/lookup RPC), the M2 A/B
UIDs, old lookup-only command bytes, and exact34-row oracle. Session creation
is a later explicitly authorized side effect. Credentials are hidden TTY input,
process RAM/child environment only; child output is discarded.

The Dart runner uses the ordinary `SupabaseProgressGateway` and real SDK client,
with auto-refresh disabled. A matching SDK auth event must establish the lease.
Each HTTP method/origin/path/query/header/body is guarded; duplicate/non-allowlisted
routes, redirect, refresh, retry and mutation endpoints cannot dispatch. RPC
nonces are unique per attempt and bound by the SDK decoder. Password/body data
is buffered for validation before send and never logged. One local logout per
getUser-verified current run-owned session is reserved even after a core stop;
unverified sessions are not blindly revoked. Local logout accepted is not JWT
revocation proof. No speculative lookup or automatic retry.

Ordinary preview and synthetic-proof execute probes must throw with zero network
attempts and zero durable pending writes. This is a closed-gate check, not proof
of a valid preview or real SDK writer. Context time is freshly decoded, not copied
from the historical postflight. Snapshots include all phases, even outside the
metric date range. Historical create receipts remain version1 while current
metric tombstones are version5/version2.

`sdk_read.READONLY.sql` is a prepared read query only. This task does not execute
it. Pack/finalize use a new evidence kind but the frozen recovery exact34 oracle,
including both old same-key expired previews and all historical receipts. The
finalizer requires actual claimed run/root/child PID and launcher exit, complete
verified18 trace, eight cases, fresh ordered metadata and unchanged namespace.
Synthetic loopback cannot be finalized as live. Raw result is never overwritten.
`--metadata-sql` prints SQL, it does not connect to Supabase.

## Offline APK

Headless entry `lib/main_progress_native_diag.dart`, package
`com.example.noura.progressm3diag`, build5001, x86_64 debug. There is no product
UI, auth/config composition or Antigravity UI task in this slice. Gradle requires
`-PprogressDevelopment=true` and this exact entry point; conflicting flags,
release/profile and generated integration listeners are rejected. No implicit
test-runner installation or replacement of Food/Workout/normal app.

Build with existing JDK/SDK and Gradle `--offline`; no package/tool download.
Inspection uses existing aapt2 and apksigner, checks compiled package/version,
launcher, absence of INTERNET and normal launcher, backup disabled, debug flag,
transfer rules and signature. An APK build/inspection is not native execution.

The offline debug source set replaces only its manifest and adds a dedicated
activity. Normal/Food/Workout/release source remain outside that conditional
source set. The read-only Food backup exclusion XML is reused; no backup or
transfer is enabled. The APK contains no DEV config/credentials.

## Native command protocol (future authorized device run only)

`PROGRESS_M3_NATIVE_OFFLINE_SCOPE_20261207.json` has install/run=false and
target=null. No ADB script is invoked here. The next device manifest must pin
serial/API/ABI/image/GPU/fingerprint, this APK hash and source capsule, case order,
install/process-stop/reboot caps, and retention. Prefer a dedicated AVD from an
already installed image. Do not use Flutter drive/run/test to install implicitly.

Native launcher without extras stays idle and does not open SQLite. The dedicated
Activity accepts only its pinned `np_run_id` and fixed `np_action` allowlist. No
arbitrary path, owner, command bytes, URL or SQL input. The native package/run
identity handshake must match before any Dart command. Checkpoints are exclusive,
fsynced app-private `files/np-<instance-id>-<sequence>.json`; native adds PID,
process instance and sequence. Canonical synthetic row bytes are hashed by the
native SHA256 method and never put into checkpoint logs. No raw logcat capture.

| Case | Fixed actions and expected checkpoint |
|---|---|
| NP01 | `NP01.stage`, then `NP01.inspect`; DEFAULT_ANDROID_SQLITE_VERIFIED (schema1/FULL/engine), COMMITTED/SURVIVED exact digest |
| NP02 | `NP02.begin` holds BEFORE_SYNTHETIC_EXECUTE after real default-store commit. Kill exact package externally, confirm old process gone, launch new instance, then `NP02.resume`; RECOVERED_EXACT and RETAINED_NO_RESEND, explicit lookup only |
| NP03 | `NP03.begin` records one synthetic applied response and withholds it before retirement. External kill/relaunch, `NP03.resume`; only lookup fixture applied retires, RETIRED_APPLIED_SYNTHETIC |
| NP04 | `NP04.<notFound\|unknown\|rejected\|error>.begin/resume` on four separate fixed synthetic owner slots. Preserve pending through external process stop and block another key |
| NP05 | `NP05.probe`; owner/backend partition, idempotent stage, overwrite blocked, stage/retire invalidation rollback on real SQLite |
| NP06 | `NP06.probe`; app-private disposable future-schema/corrupt files opened via injected Android sqflite path; synthetic open failure. No DB deletion. Real disk-full NOT_RUN |
| NP07 | `NP07.stage`; orderly reboot dedicated authorized AVD; `NP07.inspect`, digest unchanged. Not hard power-loss |
| NP08 | `NP08.probe`; ordinary preview/execute throw before transport. One inactive SDK object uses synthetic.invalid config; no Auth request/token/persistence, no Internet permission |

For a begin action, wait for its durable checkpoint before external force-stop;
do not wait for the intentionally uncompleted Dart Future. Overlap commands are
blocked. Startup never reconciles or sends commands automatically. Do not fake a
process restart by closing SQLite or recreating a Dart controller: host tests do
that only as synthetic unit evidence and never mark NP runtime PASS.

The default Android store is used for NP01-05/07 (NP06 deliberately injected path).
The main gate probe constructs an inactive synthetic SDK object, not a real Auth
client session. Synthetic owner/key/targets are unrelated to M2 A/B. Pending slots
are bounded by the fixed action set (under20). No clear/purge/uninstall fallback;
all synthetic DBs/checkpoints/package/AVD remain until their later disposition.
Only applied+exact target retires pending; not_found is never abandon permission.

The host driver must assess checkpoints across process instances and enforce
budgets before marking cases PASS. Neither the APK nor host unit tests self-award
native/process-kill/physical-power-loss/backend or milestone acceptance.

## Verification

- Dart/Flutter unit tests exercise real SDK HTTP loopback with synthetic JWT,
  read binding/negative cases, and native controller through file SQLite FFI.
- Python tests exercise metadata drift/freshness, exact trace, finalizer under
  mocked temporary roots only, and negative APK inspection contracts.
- Normal full test suite skips live entry. Default reader CLI never prompts.
- Required format/analyze/full suite/Web and actual offline APK inspection are
  recorded in the build review receipt. No fresh DEV state is claimed.

M3 stays PARTIAL. The old25PASS/3NOT_RUN ledger and earlier W16 transport failure
remain immutable. SR/NP live cases remain NOT_RUN; R07-R09, Storage/media,
composition, diagnostic SDK writer and AC-P/S/native acceptance are still open.
