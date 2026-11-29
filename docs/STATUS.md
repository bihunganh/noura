# Project Status

## Nền đọc nhật ký đã kiểm tra; audit CLI còn bị chặn — 2026-11-29

Diary read foundation has 342 Flutter tests (12 new), clean format/analyze,
Web build and an independent in-chat source review PASS. Technical result is
REVIEWED; controller audit is still BLOCKED (wrong role binding, then CLI usage
quota). Failed implementation/audit logs were preserved. Manager formatted one
test call before the final checks; source/task/log hashes were verified.
See docs/NUTRITION_DIARY_READ_FOUNDATION_20261129.md and its linked receipt.

Owner selected Pixel_7 API36, now booted/online; existing APK metadata recorded
without replacing app or accessing private app data. Main-app Today/Diary still
need adapter/provider/UI integration. Supabase admin login and live read-only
schema/ACL evidence remain next. No current-source Android acceptance or DB,
catalog, dependency or release change is implied. Do not redo completed reader
work merely to hide the CLI quota; its blocked automation record stays visible.

## Dashboard local đã nghiệm thu — 2026-11-29

Owner-requested read-only dashboard is ACCEPTED after independent developer and
reviewer PASS. See docs/AI_DASHBOARD_QA_20261129.md and
docs/ai/evidence/dashboard-audit-20261129.json. Each host pass ran 23 tests:
22 passed, one Windows directory-symlink skip. Browser phase/poll/recovery and
keyboard checks are separately recorded. Historical failed runs remain unchanged.
Dashboard: http://127.0.0.1:8767/ while launcher runs. Curated milestones are in
docs/AI_PROJECT_BOARD.json; future managed tasks MUST use -RunRoot with the scoped
LocalAppData/NouraAI/projects/noura/runs directory. No controller/app/DB/device
changes; next product workstream remains Android/backend evidence then main-app
nutrition read integration. No external ChatGPT bridge is implied.

## First accepted real-project task — 2026-11-28

NOURA-ENV-PREFLIGHT-20261128 completed ACCEPTED in one round on the unchanged
accepted controller. Developer 01a221fe-85b4-7362-b72b-da353c46f47c proposed the
single new preflight document; host diff check passed; independent reviewer
01a221ff-8d8b-78e2-b063-12f00ea26fdb passed all four criteria. See
docs/ANDROID_BACKEND_PREFLIGHT_20261128.md and
docs/ai/evidence/project-preflight-task-20261128.json. The manager additionally
verified document hash/length and all local link targets without editing it.

Fresh manager read-only inventory: SDK and both registered AVDs are present;
no connected device. Config uses the documented Supabase project and a client-safe
key kind; GET /auth/v1/settings returned HTTP 200, anonymous GET /rest/v1/ returned
HTTP 401. This proves reachability only, not live schema, RLS or RPC acceptance.
No credentials, response bodies or user data were recorded. Sanitized observations:
docs/ai/evidence/environment-readonly-20261128.json. Current prerequisite is
target/schema evidence before the proposed main-app read slice; quantity-edit
basis and date-policy differences remain unresolved before write integration.
The next slice is a planning proposal, not an additional permission request now.
Existing authorization must be evaluated against the owner's direct instructions
when concrete implementation begins; historical documents cannot revoke them.

## Current result and next workstream — 2026-11-28

Workflow v2 is ACCEPTED at source checkpoint 6afbecd. A fresh independent reviewer
completed the missing review using verified original developer/check evidence;
the original quota-blocked run remains BLOCKED. Exact provenance is in
docs/ai/QA_WORKFLOW_V2_20261128.md and its exported checkpoint.
Next: read-only Android/backend preflight, then a bounded main-app nutrition slice.
Do not restart workflow QA for documentation/product changes: reopen controller
acceptance only for a controller/protocol change or actual environment regression.
Earlier pending/failure statements below are chronological history, superseded
by this settled result. No Android/backend/product acceptance is implied.

## AI workflow v2 implementation and verification (2026-11-22)

Resumed 2026-11-28: no current-source audit has been accepted yet. The final
November 25 reviewer hit the CLI usage limit. Native lifecycle coverage now uses
private creation notifications plus cumulative process accounting and closes
admission before cleanup. Missing notification coverage is a blocker. Initial
assume-unchanged/skip-worktree flags also block implementation preflight.
The first November 28 full run passed 65 tests but was BLOCKED by cleanup error5.
After inspecting exited controller/test processes and unchanged Git state, its
lock was manually archived; no failed result was upgraded. Birth handles are now
retained during execution by a bounded watcher, joined before final verification.
The native 100 nested-Git probe passed with 302 births = 302 total processes.

Resumed 2026-11-25: the final November 23 audit was blocked by the CLI usage
limit at reviewer launch, not accepted. A separate native edit fixture finished
ACCEPTED. The remaining unknown top-level event gap is corrected with focused
positive/negative regressions. Current-source two-session acceptance is pending.

Owner accepted the takeover report and authorized implementation. New task
branch: `feat/ai-workflow-v2`, base `0f19d0baf1e7fe8a337f637044706c5dfae241fa`.
The previously untracked AI files are now in the authorized editing scope; v1
was backed up outside the repository before changes. No pilot files are reset.
The approved thesis, Vietnamese graduation UI and approximate February 2027
submission replace the old nutrition-only/November 2026 planning assumptions.
See THESIS_SCOPE_V2.md and docs/ai for scope and current evidence.

Takeover validation, before this implementation: Flutter 330 passed; app and
catalog analysis clean; 122 Dart files already formatted; pilot Python tests
3 passed and pipeline Python tests 34 passed. Full catalog run: 677 passed,
3 failed, 1 archive-dependent skipped. One observed research CLI timeout passed
alone; the whole research-contract file then passed 71/71 unchanged. These
reruns do not turn the failed full-suite run into PASS. Full serial catalog
verification and implementation validation are recorded separately when run.

Fresh workflow workstream gates: 122 Dart files already formatted, Flutter
analysis clean, all 330 Flutter tests passed and normal Web build passed.
The existing CupertinoIcons font warning remains. Full catalog suite run on
its own with `--concurrency=1 --reporter expanded` completed exit 0: 680 passed,
one archive-dependent skip, no failed tests, 10m05s. No assertion, timeout,
nutrient source or dependency was changed to obtain this result. The earlier
failed parallel run remains historical evidence; resource contention is a
plausible cause, not a proven diagnosis of every earlier failure.

A real CLI fixture run successfully transported a SHA-bound code edit, host
checks and separate reviewer reports, including a feedback round. Its raw
checkpoint is docs/ai/evidence/patch-smoke-20261122.json. Direct child shell
inspection had been rejected by local execution policy; snapshot-only transport
keeps both sessions read-only with shell tools disabled instead of weakening
policy. Independent review then found audit-check/task-hash and mode/diff gaps;
these were corrected with regression tests. That pending audit was subsequently settled on November 28; see the current result above.

Supabase running and emulator use are owner-reported. Current remote migration
state, corrected Android restart and 40-item pilot device acceptance remain
unverified. This workflow task does not apply migrations or touch device data.

## Local pilot completion / local commit gate (2026-11-07)

Owner authorized completion of the existing 12-file pilot scope and one local
commit, not remote delivery. Verified `master` at `a7a1faa85414e0900166c9bcaa0a40f762ae9523`,
six tracked changes, six new pilot files, empty index and exactly two pilot
scripts in tool/. Created `feat/local-catalog-pilot-v1` from that HEAD without
reset/stash/overwriting the working tree. The unrelated untracked docs/ai/ and
tools/noura_ai/ directories remain excluded and untouched.

Implemented atomic runtime membership/catalog/item-version validation and
catalog failure/retry in the real Android development host. Loader, malformed
JSON, missing/duplicate/unknown ID, wrong catalog/item version and late invalid
record failures expose no partial reader and disable new logs. SQLite remains
independent: history and snapshot-preserving gram edits work with no catalog;
retry neither reopens nor resets storage. One production-host widget regression
uses a real fresh temporary SQLite file for failure/edit/retry/log/reopen.
Existing 40-record binding, source/qualifier, gram UI and SQLite regressions are
retained. The generator test also rejects changed nutrients against the fixed
manifest SHA, beyond checking names or lifecycle. No contract expansion needed.

The local commit gate requires fresh execution after this revision: format of
all tracked/new pilot Dart files excluding unrelated untracked work, both
analyzers, focused pilot tests, full Flutter tests, Python generator tests,
manifest validator, normal Web build, immutable baseline/data checks and
git diff --check. Actual exits/counts are reported with the local commit;
the initial implementation evidence below is historical, not reused as new
completion validation. No commit is permitted on a failed gate.

Normal main.dart, non-Android prototype A, SQLite schema/snapshot/profile,
manifest/evidence/review/publication and dependencies stay unchanged. Manual
Android acceptance on a safe target is separate and has not been performed.
C-import and E remain unauthorized; no SQL, Supabase, import, AVD or release.

## Initial local debug pilot implementation (historical validation, 2026-11-07)

Owner approved [local-catalog-pilot.v1](FOOD_CATALOG_LOCAL_PILOT_V1.md), exactly
c01-c40 from `4d3c-reviewed-v1`. Started at local master/origin master
`a7a1faa85414e0900166c9bcaa0a40f762ae9523`, clean tracked/index state.
`docs/ai/` and `tools/noura_ai/` were separate untracked directories and were
left untouched. No branch, commit or remote write was performed.

The Android debug host now reads a pinned, reproducible Dart projection of all
40 records. Names/preparation, exact decimal nutrition, digests, item/catalog
versions, source objects and original curator notes match the manifest. New
grams start blank; per-100-g basis is explicitly not an approved serving.
Qualifiers remain verbatim, with expandable complete provenance. No inferred
raw/cooked, yield, edible-trim or new fit/estimate labels. Historical gram
edits use stored basis without catalog/metadata lookup. The six-fixture memory
prototype A, normal main.dart, SQLite schema/database/profile and dependencies
remain unchanged.

Fresh validation (process exit 0 required):

- Installed Dart `--suppress-analytics --help`: exit 0; official flag documents
  suppression for this invocation without changing analytics configuration.
- `dart --suppress-analytics format --output=none --set-exit-if-changed`
  over all 119 tracked Dart files plus three new Dart files: exit 0,
  122 files, zero changes. Protected untracked directories are excluded.
- `flutter --suppress-analytics --no-version-check analyze --no-pub`: exit 0,
  no issues. Flutter invocations also set process-local
  `FLUTTER_SUPPRESS_ANALYTICS=true`; no global analytics/ACL/HOME change.
- `dart --suppress-analytics analyze` in tools/food_catalog: exit 0, no issues.
- `flutter --suppress-analytics --no-version-check test --no-pub
  test/features/food_logging/local_catalog_pilot_test.dart`: exit 0, 4/4.
  Exact 40 bindings/search, real-file SQLite persist/reopen of 40 plus a prior
  snapshot, old-basis edits, explicit-gram UI, provenance and no live lookup.
  SQLite and widget checks are separate component tests, not device evidence.
- `flutter --suppress-analytics --no-version-check test --no-pub`: exit 0,
  329/329, including existing normal-entrypoint isolation, profile isolation,
  storage-failure and historical-date regressions.
- `python -B -m unittest discover -s tool -p 'test_local_catalog_pilot.py' -v`:
  exit 0, 3/3; deterministic projection, LF/CRLF equivalence, changed-snapshot
  rejection without changing the original manifest.
- `python -B -m unittest discover -s pipeline -p 'test*.py' -v` from
  tools/food_catalog: exit 0, 34/34.
- `dart --suppress-analytics run bin/validate_food_catalog.dart` from
  tools/food_catalog: exit 0, STRUCTURE VALID, errors=0, warnings=3,
  coverage 23/10/7, RELEASE NOT_READY. All 40 remain reviewed/unpublished,
  catalog_status curation; no lifecycle or portion-policy waiver.
- Independent read-only Git blob/checkout check: 23/23 original baseline
  size/SHA-256 pins match; each checkout is its pinned LF or CRLF representation.
  No data/evidence, SQL, normal main, domain/storage, dependency or Android
  configuration diff. Index remains empty; `git diff --check` exit 0.

- `flutter --suppress-analytics --no-version-check build web --no-pub`: exit 0,
  normal lib/main.dart build succeeded (94.9 s). Wasm dry run succeeded;
  build warned about missing CupertinoIcons font and reported MaterialIcons
  tree shaking. No dependency/font change was made to silence the warning.
  A read-only normal-main import graph walk (including self-package imports)
  reaches no development code; compiled normal Web JS has no pilot contract,
  catalog-version or selected source marker. No manifest asset registration.

No AVD/device smoke or visual accuracy claim. No SQL, development database catalog import,
Supabase access, publication or release. B remains the accepted one-profile
offline development slice. C-import and E require separate approval; backend
connection first needs migration-state and saved-basis update-contract
reconciliation described in the local contract.

Changed scope: docs/FOOD_CATALOG_LOCAL_PILOT_V1.md, docs/PLAN.md,
docs/DECISIONS.md, docs/STATUS.md; lib/development/local_catalog_pilot.dart,
local_catalog_pilot_data.dart, android_food_development_app.dart,
development_catalog_reader.dart; shared food_diary_page.dart presentation
options; local_catalog_pilot_test.dart; tool/render_local_catalog_pilot.py and
tool/test_local_catalog_pilot.py. No delivery has been performed.

## Nutrient CLI test subprocess analytics correction (2026-11-07)

Owner authorized diagnosis and a separate local test-harness correction on
`fix/food-baseline-checkout-v2-1`, starting at
`004d68170c6dbcb571701454325afcddc80c3b2e`. Tracked worktree/index were
clean; only `docs/ai/` and `tools/noura_ai/` were untracked and left untouched.

A disposable TEST ONLY copy logged the complete command, working directory,
exit code, stdout and stderr for the two failing nutrient CLI tests. Parent:
installed `C:/flutter/bin/cache/dart-sdk/bin/dart.exe --suppress-analytics test`;
child: `dart run bin/validate_expansion_nutrient_curation.dart ...`, without
suppression. Both children returned exit 1 with empty stdout and stderr
`FileSystemException: Failed to set file modification time` at
`%APPDATA%/.dart-tool/dart-flutter-telemetry-session.json`,
`Access is denied, errno = 5`. This was Dart analytics, not validator output.

Adding the official `--suppress-analytics` directly before `run` in that copy
made both tests pass: all 16 child invocations returned their existing expected
0/1/64 exits. Valid children had empty stderr and real validator/PIN output;
negative children retained their validator or argument diagnostics. Full
before/after command/cwd/stdout/stderr records are outside the repository in
`%TEMP%/noura-child-cli-diagnosis-zwdxj6n4/{before,after}-child-results.json`.
The cwd was the prior audit's `validation-copy/tools/food_catalog`.

The single test file now routes its Dart children through `_runDart`, which
passes this per-invocation flag and returns the actual ProcessResult without
retry or exit translation. Existing fixtures, expected exits, timeouts and
assertions are unchanged; success assertion failures now include stderr.
A new regression checks real CLI exit 64 plus `arguments.invalid`, and verifies
a child returning exit 37 retains both stdout and stderr unchanged. No
production CLI, verifier, data, pins, dependency or review state changed.

Fresh validation used the corrected test in a temporary tracked-file copy,
installed dependencies, and no pub/install/upgrade. Dart commands used
`--suppress-analytics` before their subcommand. Flutter commands used
`FLUTTER_SUPPRESS_ANALYTICS=true` only in their process environment, plus
`--suppress-analytics --no-version-check`; no user preferences were changed.

| Validation | New result |
|---|---|
| Targeted two original cases plus new child-result regression | 3 passed, exit 0 |
| Same six-file focused command recorded below, `--concurrency=1 --reporter expanded` | 529 passed, exit 0; original timeouts |
| `python -B -m unittest discover -s tools/food_catalog/pipeline -p 'test*.py' -v` | 34 passed, exit 0; trust-anchor rebound mutation remains rejected |
| Windows production pipeline, original shadow plan/baseline, both pinned local archives, explicit sidecar | Exit 0, 23/23 accepted (22 CRLF / 1 LF); 60 drafts (40 A / 12 B / 8 C); all historical fields equal |
| Same production pipeline without sidecar | Expected exit 1, `baseline.changed:.../candidate_spec.batch_02.json` |
| Independent anchor, HEAD/base blobs, original raw/blob pins and input hashes/mtimes | Original 38987-byte LF anchor and all 23 pin pairs verified; CLI inputs unchanged |
| `dart --suppress-analytics format --output=none --set-exit-if-changed` on 119 tracked Dart files | Exit 0, 0 changes |
| Catalog `dart --suppress-analytics analyze` | Exit 0, no issues |
| Catalog `dart --suppress-analytics run bin/validate_food_catalog.dart` | Exit 0, STRUCTURE VALID, 0 errors / 3 existing coverage warnings; RELEASE NOT_READY |
| Flutter `analyze --no-pub lib test integration_test` | Exit 0, no issues |
| Flutter `test --no-pub --reporter compact` | 325 passed, exit 0 |
| Flutter `build web --no-pub` | Exit 0; Wasm dry run succeeded; existing CupertinoIcons font-family warning remains |

The diagnostic instrumentation initially produced one lint info in the
temporary copy (analyze exit 0); that disposable file was removed and clean
catalog analysis rerun. One Flutter launch failed before execution because
PowerShell could not create its temporary stdout log; it supplied no Flutter
exit code and was not counted. The unchanged command then ran successfully
with output captured directly by the tool. No ACL, telemetry file, HOME or
machine configuration was changed to resolve either issue.

Only the test file and this status entry belong to this local correction.
Android smoke, full catalog research suite, visual/manual checks, Supabase,
import and AVD were not run. No push/PR/merge is authorized. The separate local
commit requires a new independent audit before delivery; prior two-commit
READY scope cannot be carried over to the newly extended branch.


## Baseline authority correction after independent audit (2026-11-07)

Starting branch `fix/food-baseline-checkout-v2-1`, HEAD
`5a6d042bb7b225082fdaf0024910e2161f2f60ef`, parent/master/origin/master
`3cf0c7947bf939b7cebd6fdbf3ce5c27f7746771`; tracked worktree and index
were clean. Only `docs/ai/` and `tools/noura_ai/` were untracked; neither was
read, edited, staged, stashed or removed.

Independent audit found accepted-invalid, not merely missing tests: adding a
final LF to candidate batch_02 and updating both reference pin pairs plus the
sidecar's baseline binding returned production CLI exit 0. The verifier now
independently anchors the unchanged original baseline LF document at
38987 bytes / SHA-256
`380d08283ff78180477c2b2d98eba3d616a40dcca2d35422830f0e1e891ed1cd`.
The code is the authority; caller paths, baseline, sidecar, Git HEAD and network
are not. The anchored document fixes 23 paths/pins/reviews and the existing
suffix rule binds their kinds. New baseline activation requires a separately
reviewed/versioned verifier change. This enforces v2.1 without broadening its
byte set or altering v2 raw-only. No runtime anchor override was introduced.

The original audit artifacts were reused read-only at
`%TEMP%/noura-INDEPENDENT-TEST-ONLY-chkrxax0`: the same production CLI now
returns exit 1 with
`baseline.trust_anchor_mismatch:original_v2.1_reference_required`, leaving all
artifact bytes/mtimes unchanged. Regression tests independently reconstruct
that mutation and run the production CLI from a temporary directory outside
Git. All mutation invocations compare the complete input file set, bytes and
mtimes before/after. Tests retain baseline-only, sidecar-only, wrong path/kind,
swapped ledgers, missing/duplicate declarations, malformed sidecar, BOM, bare
CR, mixed EOL, final-newline, reformat and content-byte rejection. The frozen
production contract has no binary paths: it rejects an invented binary
baseline; binary fidelity is tested through a disposable TEST ONLY CLI build
whose code anchor explicitly pins the binary fixture, never a production flag.

Validation executed (installed dependencies; no upgrade/install):

| Command / check | Result |
|---|---|
| `python -B -m unittest discover -s tools/food_catalog/pipeline -p 'test*.py' -v` with `PYTHONDONTWRITEBYTECODE=1` | 34 passed; LF/CRLF/per-file mixed exit 0; all negative CLI cases exit 1; input bytes/mtimes unchanged |
| Exact old audit production CLI with its temporary plan/baseline/contract/archive | Previously exit 0; now exit 1, trust-anchor diagnostic; artifacts unchanged |
| README Windows pipeline with both pinned archives and explicit sidecar | Exit 0; all historical report fields identical, 60 drafts (40 A / 12 B / 8 C); 23/23 accepted, 22 CRLF / 1 LF; raw before/after identical |
| Same Windows production pipeline without sidecar | Expected v2 exit 1, `baseline.changed:.../candidate_spec.batch_02.json` |
| Independent `git show HEAD:<path>` blob checks; baseline/sidecar/input observations | Original baseline LF anchor and all 23 blob pins verified; production run preserves hashes AND mtimes of all 23 inputs plus baseline/sidecar |
| `dart format --output=none --set-exit-if-changed` on `git ls-files -- '*.dart'` | 119 files, 0 changes; untracked AI directories excluded |
| `flutter --suppress-analytics --no-version-check analyze --no-pub lib test integration_test` | No issues |
| `flutter --suppress-analytics --no-version-check test --no-pub --reporter compact` | 325 passed |
| `flutter --suppress-analytics --no-version-check build web --no-pub` | Passed; Wasm dry run succeeded; existing CupertinoIcons font-family warning remains |
| Catalog `dart analyze` | No issues |
| Focused six-file catalog/contract suite, `--concurrency=1 --reporter expanded` (exact command below) | 528 passed, exit 0; same default timeouts/expectations |
| Catalog `dart run bin/validate_food_catalog.dart` | Exit 0; STRUCTURE VALID, 0 errors / 3 coverage warnings; RELEASE NOT_READY |
| `git diff --check`; protected data/baseline/sidecar/CLI-entry-point diff | Passed |

The first six-file focused catalog run encountered the default 30-second
timeout in `read-only CLI noncanonical Survey releases exit 1 through CLI`
while Flutter build/Python/archive work ran concurrently; it was interrupted,
not counted as a pass. That exact test passed alone in 13 seconds with unchanged
timeout/expectations. The complete six-file rerun with `--concurrency=1` passed all 528 tests.
Initial sandboxed Dart/Flutter wrappers waited on the SDK cache lock and were
interrupted; validation was rerun with cache access. A temporary comparison
script initially used nonexistent report key `counts`; the corrected script
compared every historical field, including `counts_by_source`, successfully.

Final focused command, from `tools/food_catalog`:

```powershell
dart test test/starter_manifest_consistency_test.dart test/food_catalog_manifest_test.dart test/strategy_v2_v1_boundary_test.dart test/expansion_source_selection_v2_contract_test.dart test/expansion_nutrient_curation_contract_test.dart test/expansion_research_contract_test.dart --concurrency=1 --reporter expanded
```

Manifest remains 40 reviewed/unpublished; data, accepted evidence, original
23 reference pins, sidecar and historical shadow artifacts are unchanged.
No full catalog research suite, development Web build, Android/native
integration, manual/visual smoke, Supabase, import or AVD action was run.
No delivery is authorized: only one separate local correction commit after
validation, followed by a new independent audit before push/PR/merge.


## Post-merge checkout-verification correction (2026-11-06)

Base: master/origin/master `3cf0c7947bf939b7cebd6fdbf3ce5c27f7746771`,
branch `fix/food-baseline-checkout-v2-1`. Initial status had exactly untracked
`docs/ai/` and `tools/noura_ai/`; these separate work directories were not read,
edited, staged or included in tests. They remain untracked at handoff.

Windows core.autocrlf=true reproduced v2 exit 1:
`baseline.changed:data/food_catalog/research/expansion_v1/candidate_spec.batch_02.json`.
Its committed LF blob is 35250 bytes / SHA-256
`1fdd3cb0887cc6a56c907d317ac03f9c561cc20bb7af94167c0a531fa28f7b02`;
checkout CRLF is 35936 bytes / SHA-256
`a90bf9932b1be4f5b040fd753978c337d6857dc98f00e229e567ab7dd4caa7f1`.
All 23 committed blobs matched existing reference pins. Historical raw pins
still match 22/23 working files: those pins were deliberately not rewritten.

Owner approved explicit checkout-verification v2.1. New sidecar binds the
original baseline LF bytes and declares its 23 JSON paths. Production verifier
accepts the exact pinned LF / derived CRLF byte pair, rejects content, BOM,
mixed/bare EOL, final-newline, JSON-format, path and declaration changes, and
reports actual raw size/hash/representation. Binary has no text conversion.
The original v2 raw-only invocation remains unchanged. CLI suppresses local
bytecode caches and never rewrites input. Tests include all-LF, all-CRLF,
per-file mixed checkout copies using all 23 real baseline paths/candidate bytes,
negative cases, binary fidelity and a mid-run representation swap.

Full production pipeline on the current Windows checkout with the new explicit
sidecar exited 0: baseline_diff empty, 23/23 accepted (1 LF / 22 CRLF), identical
raw before/after observations and 60 drafts/counts identical to the historical
shadow report (40 A / 12 B / 8 C; all pending/unselectable). All 23 input hashes
remained unchanged. Software validation is separate from nutrient acceptance.
No baseline, manifest, candidate/accepted ledger, nutrient, review state,
SQLite/app or dependency changed. Manifest remains 40 reviewed/unpublished,
curation; RELEASE NOT_READY. No new Android smoke claim.

Validation executed with installed SDK/dependencies (no resolve or upgrade):

| Command | Result |
|---|---|
| `python -m unittest discover -s pipeline -p 'test*.py' -v` (PYTHONDONTWRITEBYTECODE=1) | 29 passed, including 13 new production-path checkout tests |
| README production pipeline command with explicit v2.1 sidecar and both pinned local ZIP paths | Exit 0; empty baseline diff; identical 60 historical drafts/counts; all 23 input hashes unchanged |
| Same production command without sidecar | V2 exit 1 remains expected; batch_02 raw mismatch (reproduced before correction) |
| `dart format --output=none --set-exit-if-changed` on explicit tracked Dart file list | 119 files, 0 changes; AI directories excluded |
| `flutter --suppress-analytics --no-version-check analyze --no-pub lib test integration_test` | No issues |
| `flutter --suppress-analytics --no-version-check test --no-pub --reporter compact` | 325 passed |
| `flutter --suppress-analytics --no-version-check build web --no-pub` | Passed; Wasm dry run passed; existing CupertinoIcons font-family warning remains |
| Catalog `dart analyze` | No issues |
| Catalog `dart test test/starter_manifest_consistency_test.dart test/food_catalog_manifest_test.dart test/strategy_v2_v1_boundary_test.dart --reporter expanded` | 55 passed |
| Catalog `dart run bin/validate_food_catalog.dart` | STRUCTURE VALID, 0 errors / 3 coverage warnings, RELEASE NOT_READY |
| Python AST parse; base/HEAD 23-blob hash/size and raw representation comparison; protected-scope diff | Passed |
| `git diff --check` / staged diff check and commit scope scan | Passed before local commit |

No full catalog research suite or development Web build was rerun: no Dart,
fixture or source-extraction mapping changed. No Android/native integration or
manual smoke was run; prior B evidence is historical, not rerun here. No visual
accuracy claim. Delivery requires independent audit; no push/PR/merge/import/
Supabase/AVD action here.

## Android B date-picker correction (2026-10-29)

Independent audit at `e59e30f` returned CORRECTION REQUIRED: adding from an
old diary could pass an out-of-range initialDate to the entry date picker.
Correction preserves the 365-day creation/move window, keeps the original
context visible, explains invalid new-log dates and requires explicit date
confirmation before saving. Existing historical entries retain their date and
snapshot on gram edits. See [correction report](FOOD_LOGGING_ANDROID_B_DATE_CORRECTION.md).

This correction still requires a new independent audit before B acceptance.
Android restart has NOT been rechecked for the correction; old APK/screenshots
belong to `e59e30f` and do not establish runtime evidence for changed UI code.
A remains prototype; C/import and E/production remain unauthorized. Historical
B implementation results below describe their original checkpoint.

## Android B development slice (2026-10-29)

Started at verified clean `d774f6d`, parent `85e1565`, on
`feat/food-logging-vertical-slice-dev`. Approved SQLite adapter now persists
full immutable snapshots with explicit schema/snapshot v1, owner partitions,
transactional CRUD and preservation/error behavior. All original locked package
versions remain unchanged; sqlite3 3.5.2 replacement was separately approved.

Actual existing Pixel_7 API36 Android UI: save raw chicken 100 g, force-stop,
relaunch/verify, edit 150 g, force-stop, relaunch/verify. Evidence and validation
are recorded in [B report](FOOD_LOGGING_ANDROID_B_REPORT.md). No SDK/emulator
installation, upgrade, license acceptance or machine configuration performed.

A = preserved memory prototype. B = Android local development slice within the
explicitly approved single offline profile scope; no real multi-account auth
acceptance. C/catalog import and E/production release = not authorized.
All 23 governed baselines remain identical; no nutrient evidence/catalog review
state changed. Historical A report below describes its own checkpoint only.

## Food logging development checkpoint: prototype A

Branch `feat/food-logging-vertical-slice-dev` starts at exact `85e1565`, parent
`83eee3c`; index/worktree were clean and the checkpoint's 17-file change set was
verified before editing. All 23 raw data baselines and 40 reviewed unpublished
manifest items are unchanged; no c41-c50 population or c51-c60 source approval.

Prototype A has an isolated debug development entrypoint and six-item fixture,
including raw/roasted chicken breast. It supports gram preview, meal/date,
immutable-basis snapshots and diary add/edit/confirmed delete using session
memory. [Gate audit](FOOD_LOGGING_DEV_GATE_AUDIT.md) separates import/lifecycle,
publication, warnings and production gates; the three coverage warnings do not
cause the current curation lifecycle to become NOT_READY by themselves.

B is NOT COMPLETE: storage dependency/security approval is pending and actual
UI verification was blocked by browser host unavailable / Chrome app approval
timeout. No persistent diary adapter was added and restarting loses A's logs.
The development profiles are offline test personas, not authenticated accounts.
C and production release E are NOT AUTHORIZED. Strategy-v2 tooling/history stays
intact; no dataset research, SQL/import, Supabase, push or merge in this task.
See [development report](FOOD_LOGGING_DEV_REPORT.md) for checks and next gates.

## Food dataset strategy v2 ? local implementation

On `feat/food-dataset-strategy-v2`, based on 4C5 `83eee3c`; fetched remote master
is `cd0141b`, 0 behind / 9 ahead at start. Worktree/index were clean. Those
4C5 commits are unmerged and preserved. This milestone changes future draft
strategy, not accepted evidence or release state.

Policy version `food-data-v2.0` adds bulk draft extraction and exception-first
human review. [Policy diff and owner gates](FOOD_DATA_POLICY_V2.md) explicitly
mark the proposed supersession of exactly six batches/exactly 60 additions.
Owner activation and snapshot membership remain pending, so no population is
unblocked. Atomic approved snapshot semantics and all existing release/import
and default-portion gates remain. B/gram-only production support is a versioned
next-contract proposal only. Software and nutrition audit conclusions are
reported separately in [the milestone audit](FOOD_DATA_STRATEGY_V2_AUDIT.md).

The 40 reviewed/unpublished manifest items and c41?c50 accepted evidence are
frozen by raw bytes and digests; no canonical/accepted file changes. c51?c60
remain source-unaccepted; eight recipe routes stay quarantined and c56/c58
are limited generic draft leads only. Priorities are explicit product
hypotheses, not measured usage. Release remains NOT_READY. Historical status
entries below describe their original checkpoints; v2 draft work takes
precedence prospectively without approving a population/import policy change.

- The **4C5 batch-02 source evidence matrix** reruns the read-only screen
  against both pinned USDA ZIPs and verifies 22/22 requested SR records:
  two conditional generic research leads (c56/c58) and 20 excluded
  comparators. It removes only the screen's obsolete rationale-key exception;
  the source-v2 contract and owner reviews are unchanged. Eight governed
  recipes still lack exact pins and measured yields, and c56/c58 retain their
  explicit formulation/edible/salt uncertainties. A complete production
  source-v2 batch remains 0/10; no source review is accepted. See
  `FOOD_CATALOG_BATCH_02_SOURCE_EVIDENCE_MATRIX.md`.

- The **4C5 source-v2 binding amendment** removes the validator's dependence
  on candidate owner-rationale wording. It uses the existing v2 structured
  candidate ID/key fields and leaves schema and c41-c50 accepted ledgers
  unchanged. CLI tests pass for pending c51-c60 TEST ONLY entries and the
  accepted c41-c50 ledger. A transient pending c56 entry using screened real
  archive evidence validates when supplied with the unchanged c56 candidate
  object alone; the committed ten-candidate ledger still reports nine missing
  source entries. **0 complete batch-02 production source proposals and 0
  accepted source reviews** exist. See
  `FOOD_CATALOG_SOURCE_V2_BINDING_AMENDMENT.md`.

- The **4C5 batch-02 source screen** verified the pinned Foundation and SR
  Legacy ZIP byte sizes, SHA-256 digests, single JSON members and extraction
  integrity, then found all 22 requested SR records. Its typed research plan,
  read-only extractor, structured report and exception register record exact
  descriptions and nutrient/row IDs **without amounts**. Routes are eight
  governed recipes and two conditional generic leads (c56, c58). There are
  **0 source-v2 proposals and 0 accepted source reviews** at that screening
  checkpoint. All ten candidates then hit the validator's free-text
  candidate-key binding gap, resolved by the later amendment above; eight
  recipes also lack exact ingredient pins and measured finished yields.
  The structured-key amendment above resolves the contract issue; further
  source evidence is required. The accepted candidate identities, 40-item
  curation manifest and atomic
  c41-c100 population gate remain in force.

- Milestone **4C5 - lean expansion evidence workflow** adds a read-only,
  archive-pinned nutrient draft and structured exception report for future
  accepted source batches. The c51-c60 Western candidate batch now has ten
  schema-valid, identity-accepted records with cultural references,
  bounded identities and edible bases, route recommendations, and a
  120-name full-catalog collision check in
  `FOOD_CATALOG_BATCH_02_RESEARCH.md`. The owner accepted all ten bilingual
  identities and bounded preparations for Western research at shared UTC
  `2026-10-26T17:10:02Z`, including generic c52, unfilled c53, Brussels
  c57 and chocolate c60. c56 is now `Bánh pancake sữa bơ` /
  `Buttermilk pancakes`, with topping presence unasserted; the 120-name
  pinned-normalizer audit remains collision-free. The
  `FOOD_CATALOG_BATCH_02_SCREENING.md` matrix separates verified,
  estimated and missing evidence. SR Legacy FDC 175012 cannot prove
  c55 pastry material/top geometry, so the owner requires a governed recipe
  with upper-crust geometry unspecified. FDC 175047 directly supports
  buttermilk prepared-from-recipe pancakes, and FDC 169064 supports soft
  pretzel but
  not surface-salt state, which the owner left unspecified; archived generic
  and unsalted sodium values invert the expected order and are unapproved
  comparability evidence. All three records remain unselected. Seven original
  recipe routes plus the now-required c55 recipe lack complete accepted
  ingredient pins and exact measured finished edible yields; USDA's
  approximate c59 yield cannot finalize a NOURA recipe.
  Candidate identity review is 10/10 accepted; no c51-c60 source or nutrient
  ledger or manifest item is created.
  The generator cannot produce c51-c60 nutrient rows until an accepted
  source-v2 batch exists; the accepted c41-c50 batch is used for its workflow
  regression and exception report.
  c41-c50 candidate, source and nutrient evidence remain **10/10 accepted**.
  All six c41-c100 evidence batches and the full-catalog collision audit must
  pass before a separately authorized atomic 60-item population. Expansion
  manifest items remain **0/60**; the canonical manifest has 40 reviewed
  curation items and remains **RELEASE NOT_READY**.

- Milestone **4C4 - expansion nutrient evidence batch 01** records 10/10
  c41-c50 per-100-g entries from the pinned USDA archives. Candidate identities,
  source selections, and independently audited nutrient evidence are each
  **10/10 accepted** by `project_owner`; all 42 retained nutrient rows belong
  to the accepted evidence set.
  Existing `acceptable_unspecified` source dispositions and unresolved risks
  remain binding. Expansion manifest items remain **0**; the original 40-item
  manifest stays in `curation` and **RELEASE NOT_READY**. Later manifest-entry
  work remains gated by all six accepted evidence batches and a global collision
  audit. No alias, portion, recipe, product, publication, import, SQL,
  deployment, or Supabase approval is implied.

- Milestone **4C3 - expansion nutrient-curation contract** defines a separate
  versioned schema and read-only validation tooling for c41-c50. Candidate
  identities and source selections remain **10/10 accepted** by `project_owner`;
  that contract did not accept any production nutrient amount. At that
  contract-only stage, production nutrient curation and reviews were **0/10**,
  and expansion manifest items were **0**. The accepted source's
  `acceptable_unspecified` dispositions, unresolved risks, and approval limits
  remain binding. Import, deployment, and Supabase access are not authorized.

- Milestone **4C2c - expansion source research batch 01** has 10/10 accepted
  candidate identities and complete source research for `c41`-`c50` under
  the closed v2 contract. Both pinned Foundation/SR Legacy archives were
  integrity-checked locally; neither is committed. All ten source reviews and
  the batch review were **accepted** by `project_owner` at the shared timestamp
  `2026-10-11T17:40:00Z`; accepted source coverage is **10/10**. This decision
  covers selected USDA record identity, archive/provenance evidence, 30
  rejected alternatives, preparation/edible-basis dispositions, unresolved
  risks, and required nutrient-identifier presence only. All ten entries
  remain `acceptable_unspecified`, with risks unresolved. At that historical
  source-review stage, nutrient-amount curation and its reviews were **0/10**,
  and canonical energy had not been selected for the `c44`/`c45` dual 2047/2048
  evidence. Aliases, household/default portions, unresolved edible-material
  and formulation questions, recipes,
  products, manifest population, publication/import readiness, SQL/migrations,
  development or production database import, deployment, and Supabase access
  remain unapproved. None of `c41`-`c50` is a canonical manifest food.
  The 40 reviewed items in `4d3c-reviewed-v1` remain at 23 fitness_basic /
  10 Vietnamese / 7 Western, with status `curation` and **RELEASE NOT_READY**.
  The subsequent nutrient-amount curation and owner acceptance are recorded
  in the current 4C4 status above, without manifest population.

- Milestone **4C2b-contract - versioned expansion source-selection evidence**
  adds a closed v2 research contract and synthetic validator/CLI tests before
  any production source batch. Historical v1 and the ten accepted batch-01
  candidates remained unchanged. At that contract-only stage, source-selection
  coverage was **0/10**; nutrient presence was not nutrient-value approval.
  License and source reviews were separate, and no FDC record was selected at
  that stage. The 40-item curation manifest remains at 23/10/7 coverage and
  release **NOT_READY**. Independent audit was required before that milestone's
  delivery.

- Milestone **4C2a - expansion candidate batch 01** records owner acceptance
  of ten identities and coverage groups for research progression only:
  `c41`-`c47` fitness/basic and `c48`-`c50` Western. Candidate evidence includes
  full `4d3c-reviewed-v1` name/semantic comparison and independent cultural
  classification references for the three Western foods. It contains no
  source selection, nutrient values, aliases, portions, recipes, products, or
  manifest population. The canonical 40-item catalog remains `curation` and
  release remains **NOT_READY**; independent audit is required before delivery.

- Milestone **4C1 - coverage taxonomy and expansion evidence contract** is
  implemented locally. `coverage-expansion-v1` preserves and grandfathers the
  current 40 coverage assignments, defines objective prospective taxonomy, and
  freezes `c41`-`c100` into six batches totaling 7 fitness/basic, 23 Western,
  and 30 Vietnamese slots. Four closed research schemas cover candidates,
  eligible source variants, no-retention recipes, and exact manufacturer labels.
  That contract milestone contained no actual candidate food, source selection, nutrient,
  alias, portion, recipe/product instance, or manifest change. Later evidence batches,
  global collision review, atomic 60-item population, owner review, approval,
  publication, renderer/SQL, Supabase, and Flutter work remain pending and
  separately authorized.

- Milestone **4D3c - starter manifest population** is complete as local
  curation. Source selection is **40/40**, nutrient curation is **40/40
  reviewed/accepted**, and the separate 4C owner review records **40/40 reviewed
  but unpublished items** in the canonical `4d3c-reviewed-v1` manifest. Catalog
  status remains `curation`. Its natural Vietnamese names preserve technical
  qualifiers in preparation state and curator notes; stable keys are
  `starter-v1-c01` through `starter-v1-c40`. Aliases and household/default
  portions remain unavailable and empty, while direct gram logging remains
  technically supported by the backend contract. The manifest is structurally
  valid with exactly three expected
  coverage warnings: fitness/basic 23/30, Vietnamese 10/40, and Western 7/30.
  All three groups remain below target and `releaseReady` remains false. No food
  is approved, imported, deployed, or published; there is no renderer, generated
  SQL, seed/import, Supabase contact, or Flutter food repository, RPC adapter,
  state, or UI. No catalog import or remote verification occurred in this
  milestone. Supabase work needs separate authorization.

- Milestone **4B2a - Food Search and Custom-Food RPCs** is implemented on
  `feat/milestone-4b-food-rpcs`. The 4B1 schema and original 4B2a
  search/custom-food RPC migrations were applied and VERIFIED. The corrective
  migration `20260830000100_use_nonretryable_food_stale_conflicts.sql` was
  applied successfully exactly once, and its postflight was VERIFIED.
  `save_user_food` and `archive_user_food` now use `PT409` for deterministic
  stale-version conflicts; the stale-version `40001` contract is absent.
  Sequential executable cases 1-35 PASS. Cases 36-37 remain DEFERRED, not
  PASS: catalog ranking requires approved deterministic catalog fixtures,
  and recent-log ranking requires an approved log mutation or fixture route.
  Concurrency cases 38-42 PASS. Case 43 cleanup was VERIFIED, removing all
  49 runtime artifacts, and post-cleanup verification passed 17/17 checks. The
  two test auth users and profiles were intentionally preserved, no active food
  RPC backend remains. The forward-only 4B2b migration
  `20260901000100_create_food_log_mutation_rpcs.sql` was applied successfully
  exactly once and its manual postflight was VERIFIED. Sequential cases 1-43
  and their observation PASS; concurrency cases 44-52 and their observation
  PASS. Case 53 cleanup was VERIFIED, removing all 72 test artifacts (18 log
  entries, 42 mutation receipts, two aliases, six portions, and four foods),
  and post-cleanup verification passed 7/7 checks. Both test users and profiles
  were intentionally preserved (4/4); all three 4B2b RPC definitions and ACLs
  (3/3), and both stale `PT409` contracts (2/2), remain verified. No active food
  RPC backend remains. The migration and cleanup must not be rerun. Catalog,
  timezone/session-manipulation, historical-fixture, and account-deletion
  cascade coverage remains DEFERRED or ELEVATED as documented, not PASS.
- Milestone **4C - Curated Catalog and Search** is in LOCAL SAFE curation. The
  versioned manifest in Git is the authoritative curation/audit record for
  coverage group, reviewer role, curator notes, and mixed-dish rationale. Its
  40 production items are reviewed but unpublished and are not catalog-approved
  or import-ready. This phase adds no renderer, migration, database column,
  Supabase operation, or Flutter food implementation; Flutter integration
  remains separately gated.
- The 4C foundation validator is isolated under `tools/food_catalog`; its pinned
  dependencies do not alter the Flutter app. It performs actual Draft 2020-12
  validation, PostgreSQL-17-pinned normalization, exact-decimal and 4B1 storage
  checks, structured source/license review, reproducible no-retention recipe
  calculations, audited readiness waivers, and value-free diagnostics.
- The 3B core migration was manually applied. Trigger creation, 21/21 postflight checks, two-user RLS isolation, and cascade cleanup passed.
- Flutter now rejects server-side Supabase keys, safely handles auth-stream errors with retry, discards stale session-resolution results by generation and expected user, preserves allow-listed protected deep links through bootstrap, and stops OTP cooldown timers when verification is abandoned or completed.
- Explicit snake-case serialization uses the existing calculator v2 output and never sends a user ID.
- The forward-only `complete_nutrition_onboarding` RPC migration was manually applied on 2026-08-21. RPC preflight passed 9/9 and postflight passed 12/12; function ownership, `SECURITY DEFINER`, empty `search_path`, authenticated-only execute, RLS, three owner SELECT policies, revoked direct writes, and the four existing triggers were verified.
- `20260822000100_harden_onboarding_rpc_idempotency.sql` was manually applied successfully to the development project. Its preflight passed 10/10, its postflight passed 10/10, and its transaction-based runtime idempotency verification passed before rolling back all test changes. Identical retries preserved row counts plus completion, calculation, and audit timestamps; a changed payload updated only the affected nutrition rows and timestamps.
- `supabase_flutter` was resolved through Flutter tooling. `config/dev.example.json` is empty; the real `config/dev.json` is ignored.
- Development email uses Mailtrap Email Sandbox at `sandbox.smtp.mailtrap.io:2525`. SMTP username/password are dashboard-only; Confirm Signup uses `{{ .Token }}`; Supabase Email OTP Length, template copy, Flutter validation, and tests remain aligned to six digits. Sandbox mail does not reach real recipient inboxes.
- Real development signup, Mailtrap OTP capture, `OtpType.signup` verification, transactional persistence with matching Daily Plan values, Today navigation, and refresh-time session restoration passed without a Welcome flash or Flutter exception.
- Auth logs diagnosed a port-465 TLS mismatch and invalid SMTP credentials during setup. Auth HTTP 5xx/`unexpected_failure` now receives sanitized server-error copy instead of the connection message; real pre-response fetch failures retain the connection copy.
- At the recorded 4B2b closure gate, local validation passed formatting,
  analysis, 231 tests including 44 migration static tests, and `git diff --check`.
  That historical count is not a repository-wide test-count invariant.
- Production SMTP/domain configuration and real-inbox delivery remain deferred; this development verification is not a production-readiness claim.
- Account deletion/reset, password reset, social/magic-link auth, food/AI runtime features, long-term fitness modules, and Android runtime verification remain out of scope.
- Milestone 4A selects separate curated and private-food domains, Meal 1-8 plus
  Snack without empty meal rows, immutable per-entry snapshots, recent foods
  derived from owner logs, and trusted snapshot-calculation RPCs. It defines only
  documentation: no Flutter source/test/dependency, SQL migration, Supabase
  connection, or catalog record is added.
- Food-data strategy targets approximately 40 Vietnamese, 30 Western, and 30
  fitness/basic records with source/version/review metadata. Exact counts may
  vary after duplicate/source review and do not block 4B; a complete manifest and
  item-level source review are required before 4C import. USDA FDC is a future
  server-side CC0 source; Open Food Facts/barcode use and its ODbL review are
  deferred. NIN/FAO are candidate/cross-check references only until explicit
  reuse permission exists; mixed dishes use reproducible versioned NOURA recipes
  derived from eligible ingredient records.
- The approved diary contract permits local today and the previous 365 dates for
  creation/moves, retains and allows in-place content edits to older entries,
  rejects future dates, and has no bulk historical import. Without a verified
  IANA timezone, RPCs use a UTC one-day safety envelope rather than claiming
  exact local-date enforcement. Optional `consumed_time` is local wall-clock
  input independent of server `logged_at`.
- MVP delete requires confirmation, duplicate-submit protection, failure
  restoration/retry, timeout reconciliation, and idempotent not-found RPC
  semantics. Timed Undo/restore RPC remains a future enhancement.
- 4B1 defines eight empty food tables, 14 explicit query/FK indexes in addition
  to constraint-backed indexes, two internal normalization helpers, six
  normalization triggers, six updated-at triggers, seven SELECT-only policies,
  seven authenticated SELECT grants, and zero client write grants/policies. The
  milestone does not assert current remote row state: no catalog import or
  remote verification occurred. The versioned Git manifest contains 40 reviewed
  but unpublished curation items, while coverage completion, alias and portion
  review, catalog approval, renderer/import work, and database population remain
  pending.
- The 4B1 review patch restricts catalog sources to `usda_fdc`, `noura_recipe`,
  and `manufacturer_label`; makes recipe/USDA provenance consistent; requires
  non-null log source snapshots; pairs portion provenance; adds the missing
  catalog-food FK index; and caps receipt JSON objects at 16 KiB.
- Static migration tests now contain 35 checks, preserve the five pre-correction
  canonical migration hashes, and mechanically compare both corrective function
  bodies against applied 4B2a.
  The 4B2a checks now isolate each function and assert its security/ACL boundary,
  branch-local owner filters, ordering, normalized-input guards, version checks,
  and receipt behavior while preserving the 4B1 canonical hash. They remain
  supporting evidence and do not prove SQL parsing, advisory-lock concurrency,
  `unaccent` behavior, RLS isolation, or runtime constraint behavior.
- The 4B2a review patch aligns source-neutral ranking, rejects normalized-empty
  searchable mutation text before locking, documents anon `42501` versus the
  body-only `28000` defense, and expands two-session race, pagination, and query-
  plan coverage. The approved 4B2a transactional two-user runtime scope and
  cleanup are complete except for deferred cases 36-37. The 4B2b migration,
  sequential and concurrency runtime scope, observations, and cleanup are now
  VERIFIED within the documented boundaries. The remaining catalog,
  timezone/session, historical-fixture, and account-deletion cascade cases stay
  DEFERRED or ELEVATED. Do not begin 4C catalog import or 4D Flutter food UI
  before their own gates pass.

## Settled workflow result — 2026-11-28

ACCEPTED: separate developer/reviewer PASS; 69 tests passed twice; diff checks
exit0. See ai/QA_WORKFLOW_V2_20261128.md and its settled evidence for exact source
hashes/session IDs. Earlier NEEDS_FIX/BLOCKED runs remain historical failures;
this result accepts the bounded workflow, not Android/backend/product readiness.
Only result documentation was finalized after the frozen-source audit.
