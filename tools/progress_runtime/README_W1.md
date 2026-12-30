# W1 raw HTTP diagnostic — approved scope, live start locked

Owner approved manifest `PROGRESS_M3_W1_MANIFEST_20261207.json` and retained
UTC preferences/tombstones/ledger. Its bytes/hash stay unchanged. Approval is
recorded separately in `PROGRESS_M3_W1_OWNER_APPROVAL_20261207.json`.

Current authorization: build/test/review only; **no real Auth or fixture writes**.
The reviewed execution wrapper has `live_permitted=false` and
`auth_start_approved=false`. `--live` and `--child` reject before prompt/claim/IO.
Never repin the approved scope or reset a consumed run to bypass a check.

## Offline checks

```powershell
C:\Python314\python.exe -B tools/progress_runtime/w1_runner.py --check
C:\Python314\python.exe -B tools/progress_runtime/w1_runner.py --check-bootstrap
C:\Python314\python.exe -B -m unittest discover -s tools/progress_runtime -p "test_w1_*.py" -v
```

Defaults/imports do not connect, prompt or dispatch. No new dependencies. HTTP
uses Python stdlib TLS with hostname/certificate verification, fixed DEV host,
no proxy/redirect/retry. Test factory accepts only literal127.0.0.1 loopback.
Each dispatched request is frozen to its approved ID/route/method/nonce/body,
captured bearer/proof, exact sequence and6Auth/67RPC caps. Daemon network workers
bound DNS/connect/read wall time; already reserved/sent requests can commit late
after timeout. Cancellation fences unsent work after connect. Timeout always
retains ambiguity, never implies no write. No mutating request is retried.

## Future owner-requested start only

Do not run these live steps until explicitly instructed. Record a separate
source-pinned `PROGRESS_M3_W1_START_YYYYMMDD.json` binding approved scope/run and
owner start statement. Activate only wrapper live/start flags, preserving scope.
Review sources/pins/Git index before any Auth. M2 idle and session-impact consent
are required; no account substitution or password reset.

Operator uses separate admin/MCP tools for the exact pinned read-only SQL:

```powershell
C:\Python314\python.exe -B tools/progress_runtime/w1_runner.py --metadata-sql --phase pre
C:\Python314\python.exe -B tools/progress_runtime/w1_runner.py --pack-metadata --phase pre --project-result "<project.json>" --sql-result "<sql.json>" --output "<preflight.json>"
```

Preflight includes schema/ACL/history/flags, all owner counts0, global generated
entity-ID hits0, and no A/B preview/receipt namespace collision. Pre SQL returns
no saved fixture/business values. No admin credential enters the runtime driver.
Metadata max5minutes, rechecked after hidden input and in child before entry.
The claim pins the exact preflight file hash. Engine rechecks this hash/freshness
after package verification and before constructing the live client; every Auth
dispatch also checks freshness. Git helper calls have a10second timeout each.

Future interactive entry uses `--live --run-id <approved-id> --m2-idle
--preflight <fresh-file>`. Input publishable/legacy anon key, A email/password,
B email/password locally via hidden prompts, RAM/child env only. Never chat,
args, files, transcript, stored M2 token discovery or raw SDK/HTTP logging.
Parent creates claim exclusive, child adds started marker exclusive before Auth.
Raw child stdout/stderr discarded. Parent timeout/interrupt targets only spawned
PID/tree. Keep claim/result on every failure; no automatic restart/rekey.

Raw fixture payloads and proofs go only to approved live RPCs. App and ordinary
SDK write gates remain closed. This is not a forTesting loopback bypass to DEV.
Proofs remain RAM-only, including original W08 proof for W11 historical replay.
Preview targets/warnings are compared before confirmation; no production UI or
blanket app confirmation is added. W08 writes only exact synthetic command/key/
hash in its own run journal, discards response before parsing/acceptance, then
requires the preallocated bound applied lookup. Verified lookup renames journal
to resolved; not_found/unknown/rejected retains it. No app/SQLite queue access.

W16 naturally waits TTL+2seconds via monotonic clock, segmented<=30seconds; no
polling/clock/TTL modification. Fresh token/timebox guards stop before unsafe
wait; no re-preview. Live max20minutes with60seconds cleanup reserve. Unexpected
errors stop all writes/disposition. Only one unused preallocated same-command
lookup may run, then cleanup/postflight; lookup never resumes failed flow.

Cleanup only freshly owned getUser-verified session, explicit local scope.
Accepted200/204 is not revocation proof; manifest expects204 for overall PASS.
No global/other-session revoke, no cleanup of older unverified sessions.
Sanitized progress/result records contain IDs/status/enum verdicts, not bodies,
credentials, returned unknown UID/email or proof. They are not RAM zeroization.

## Postflight and evidence

Use pinned `w1_postflight.READONLY.sql` after runtime finished and pack with
`--phase post`. It validates exact namespace/33rows, UTC preferences, tombstone
versions/values,14preview keys/TTL and13historical receipt targets/envelope hashes.
It never reads confirmation_secret, auth.sessions or unrelated row bodies.
This is a separate validator; do not replace W1 footprint with R0 zero checks.

`--finalize` requires actual live entry/claim/launcher binding, all73exact trace
verdicts,18cases,302second wait, resolved journal, accepted cleanup and fresh
independent pre/post metadata. Writes a new finalized.json, never raw result.
Synthetic kind/test metadata cannot become live PASS. M3 remains PARTIAL;
R07-R09/SDK writer E2E/SQLite/native/media/Storage are not proven by raw W1.

`validate_w1_postgres_local.py` creates/stops its own loopback PG17 cluster using
existing binaries. Synthetic auth claims only. Its short expiry is injected into
that local challenge plus a fake monotonic clock, not natural/live expiry proof.
Never point it at DEV or re-use an existing data directory. No remote credentials.

Scope approval is retained; current work does not require approving it again.
Actual live start remains explicitly withheld by the owner.
Git helpers receive only system/Git-config environment, preserving empty Windows
Git values while dropping W1 credentials, admin keys, proxy and runtime opt-ins.
