# Food logging development checkpoint (2026-10-29)

## Separate outcomes

**A: implemented prototype, session memory only.** Six copied fixture foods,
including raw and roasted chicken breast, support search, clear preparation,
gram preview, meal/date, save, diary totals, snapshot-basis gram edits and
confirmed deletion. Automated domain/widget coverage verifies these flows.
The normal app's Diary/Add placeholders are unchanged; run the dedicated debug
entrypoint to use A. This is not a completed durable vertical slice.

**B: NOT COMPLETE / awaiting owner storage approval and actual UI access.** No
durable adapter or direct dependency has been added. Recreating the in-memory
repository, refreshing or closing the app loses A's entries. JSON snapshot
round-trip tests are not real-storage persistence tests and are not reported as
such. No claim of real authenticated-account isolation or restart durability.

**C: NOT AUTHORIZED.** No publication/import-ready promotion, catalog population,
renderer/SQL/seed/import, database contact or remote verification. Production
release **E** is also not authorized and cannot follow from A or B alone.

## Git and data baseline

Started exactly at `85e15652c9bbb2a066193b7ac3f0932e452bc556` on
`feat/food-dataset-strategy-v2`, parent `83eee3cb85bcc27c6fdfa9b4a775025a71b99461`.
Worktree/index were clean and the actual 17-file checkpoint change set matched
the previous report. Created `feat/food-logging-vertical-slice-dev` at that HEAD.
Strategy-v2 and all 4C5 tools/history are retained, not reset or overwritten.

All 23 raw baseline files are byte/SHA-256-identical to checkpoint. Forty
manifest items remain reviewed/unpublished, catalog status curation; names,
preparation, nutrient values, digests, accepted ledgers and review states are
unchanged. c41-c50 are not manifest items; c51-c60 still lack accepted sources.
No research/pipeline expansion occurred. No push, merge or Supabase access.

## Implementation and calculations

* `lib/main_food_dev.dart`: independent debug-only app, two explicitly simulated
  development personas, no auth gateway, no Supabase initialization. Fails
  closed if selected as a release/profile entrypoint. Normal `main.dart` is
  untouched and a test walks its import graph to reject development imports.
* `lib/development/food_fixture.dart`: c01/c02/c04/c16/c26/c39 copied from the
  checkpoint, preserving exact numeric source tokens, preparation, source
  identity/license/evidence, versions and nutrition digest. Not added to the
  canonical manifest, production assets or normal production import graph.
* `development_catalog_reader.dart`: bounded in-process fixture search across
  names/preparation/source, including Vietnamese accent variants. Empty query
  browses the fixture subset; this is not the full production seven-tier
  backend search, alias or owner-recents implementation.
* `features/food_logging/domain/food_diary.dart`: immutable food basis and entry,
  per-100-g calculation, four-place decimal strings, meal/date validation and
  separate CatalogReader/DiaryRepository contracts. No backend or widget math.
* `data/memory_diary_repository.dart`: owner-bound session-memory repository,
  create replay guard, optimistic versions, immutable food-basis update checks,
  idempotent missing delete, local 365-day creation/move checks and retained
  historical-date edits. Personas partition memory; they are not authentication.
* `application/food_diary_controller.dart`: load/error/retry state, duplicate
  submit suppression, stale-load generation and disposal protection, stored
  snapshot totals; no credentials or network access.
* `presentation/food_diary_page.dart`: query debounce/stale response handling,
  preparation labels, per-100-g and gram previews, meal/date input, entries,
  edit/delete confirmation, loading/empty/error and failure input retention.
* Two files under `test/features/food_logging`: domain/data/fixture invariants,
  production import separation and full widget flow plus failure/retry tests.

Amounts parse plain decimals, reject invalid/nonfinite/exponent/negative/zero
grams, excess (>4-place) precision and >5000 g. Nutrients remain nonnegative
source values. BigInt fixed decimals compute the exact product; one explicit
half-away final round to four places matches PostgreSQL snapshot scale. Display
rounding is separate. At 100 g c01 is 112.0000 kcal / 22.5000 protein /
0.0000 carb / 1.9300 fat; at 150 g, 168.0000 / 33.7500 / 0.0000 / 2.8950.
There is no AI, 4/4/9-derived energy or source nutrient repair.

Each entry stores owner-scoped local ID, food key/name/preparation, grams,
per-100-g basis, four calculated nutrients, complete copied provenance JSON,
catalog/item version and nutrition digest, meal/date, optimistic version and
device-clock created/updated audit timestamps. Nutrient/name/provenance basis
does not refresh from a changed catalog. Editing grams uses that saved basis.
The existing backend update contract refreshes current food values; this task's
explicit snapshot edit rule applies to A and requires a documented compatibility
decision before connecting a backend update adapter. No server audit claim.

## B storage decision — pending

Architecture is web-first with constructor/provider-injected gateways; there is
no approved local diary store. Existing lockfile includes shared_preferences
2.5.5 transitively. Asked owner whether to add that exact version as a direct
dependency (no upgrade) for a development-only owner-partitioned JSON snapshot
store. The question remains unanswered at this checkpoint; no dependency,
lockfile or persistence implementation was changed.

Proposed limitations requiring acknowledgement: plaintext data under the same
browser origin/profile is accessible to scripts and users of that profile;
owner namespacing is application isolation, not cryptographic isolation or RLS.
Browser clearing/eviction, profile loss and quota can lose data; no backup,
cross-device sync, multi-tab conflict merging or production durability promise.
No auth token/password/credential goes into diary payloads. Real authenticated
identity binding requires a future approved adapter, not the persona switcher.

Alternative: finish A only and leave B pending, or owner chooses a different
reviewed storage/security approach. Existing memory interfaces allow either
without changing calculation/UI. No speculative durable adapter is committed.

## Validation and actual-app attempt

| Check | Result |
|---|---|
| Focused food logging tests | 15 passed: exact 100/150 g, precision/range, date/meal, fixture identity/provenance, snapshots/catalog replacement, owner CRUD/version/retry, UI add/edit/delete, invalid grams, loading/empty/error and save/delete failure recovery |
| Full Flutter tests | 303 passed on final A code |
| Format / Flutter analyze | 111 files, 0 format changes; no analyzer issues |
| Full food-catalog tests with both pinned archive paths | 680 passed on isolated final rerun, default timeouts unchanged |
| Food-catalog analyze | No issues |
| Manifest validator | STRUCTURE VALID, 0 errors, 3 nonblocking coverage warnings; RELEASE NOT_READY because lifecycle remains curation |
| Normal production-entrypoint web build | Passed; Wasm dry-run passed; existing CupertinoIcons font-family warning visible. No UI visual-accuracy claim |
| Debug development entrypoint compilation | `flutter run` compiled and served at http://127.0.0.1:5137; stopped safely after UI access blocker |
| Actual app UI / restart persistence | NOT VERIFIED: browser access host unavailable; native Chrome Computer Use access approval timed out before app interaction. No real save/restart/edit flow or screenshot evidence claimed |
| Raw baseline / governed Git diff / diff check | All 23 raw files identical; no governed data diff; diff check passed |

The initial focused run exposed an overly narrow raw-search assertion (banana
is also raw), test scroll timing, and four analyzer brace findings. Corrected
the assertion to distinguish chicken raw/cooked without excluding other raw
foods, awaited scroll layout before widget taps, and fixed the braces. No test
or validator was removed or weakened. Existing SDK/dependencies used unchanged. The first full catalog run had three
30-second archive/CLI timeouts while Flutter SDK jobs ran concurrently; the
full suite was rerun after those jobs finished, without changing tests or
timeouts. Its final result is recorded above.

Manual prototype command (no config/key/Supabase required):

```text
flutter run --no-pub -d chrome -t lib/main_food_dev.dart --web-port 5137
```

This runs A only. Refresh intentionally loses entries. To finish B after owner
approval, add the chosen durable adapter, real-storage repository recreation
and restart integration tests, two-owner isolation checks, corrupt/quota/error
behavior, changed-catalog old-log tests, and an actual close/open/save/edit
verification on the app. If UI access remains unavailable, B stays incomplete
even with green automated storage tests.

## C preparation, not execution

See [gate audit](FOOD_LOGGING_DEV_GATE_AUDIT.md) for precise policy/schema/
validator line references and the planned DB verification checklist. Current
coverage warnings are not the sole readiness obstacle. Owner must authorize
exact pilot snapshot, policy activation and portion/B decisions as applicable,
publication/import-ready lifecycle, collision/evidence clearance and separately
reviewed import tooling/environment access. Gram-only A does not waive portions.

After authorized and verified C, replace CatalogReader via injection. Resolve
snapshot-edit semantics before implementing the backend diary adapter and an
explicit history transition policy; never auto-upload, merge or recalculate A's
logs. C does not authorize production release E. No such action occurred here.
