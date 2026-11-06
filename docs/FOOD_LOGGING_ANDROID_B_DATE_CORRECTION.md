# Android B historical date-picker correction

2026-10-29. Branch `feat/food-logging-vertical-slice-dev`; starting HEAD
`e59e30f9ec5a674dc4ef400294bc7c5110bf4319`, parent
`d774f6db1389873bffa47984fa25e44b6fea00ef`. Verified exact branch/HEAD and clean
worktree/index before editing; diff check passed. This is one local correction
commit after e59e30f, not a catalog/import milestone or B acceptance decision.

## Independent audit blocker and policy

The independent read-only audit was delivered in the task conversation with
verdict CORRECTION REQUIRED. Its external widget reproduction is
`C:/dev/noura-b-audit-scratch/historical_date_audit_test.dart` (not a repository
file). At fixed clock 2026-10-29, view diary 2020-01-01 -> Add food -> select food
-> open diary-date picker raised initialDate-before-firstDate at the entry
picker (old food_diary_page.dart:495). The new widget suite exercises the full
history-viewing UI flow, not just direct construction of an editor.

Read AGENTS.md, B plan/report, audit reproduction, gate audit, relevant UI/domain/
repository/tests and FOOD_LOGGING_SPEC.md:20-28. Policy is unambiguous: today
through the previous 365 local dates for creation/date moves; retained entries
may still be viewed, edited at their existing date, or deleted. No owner policy
change is needed or inferred. Domain/repository validation remains unchanged.

## Resulting UI behavior

- Adding from 2020-01-01 retains that visible date and explains that it cannot
  be used for a new log; Save is disabled until a valid date is confirmed.
- Opening a picker bounds only its highlighted candidate. Opening/cancelling
  never changes the form's date or creates a log. Confirming a date updates the
  displayed form date; saving uses that explicitly confirmed date.
- Both diary-view and entry pickers bound initialDate within firstDate/lastDate,
  including a clock rollback. Entry picker predicate reuses validateDiaryDate.
- Existing historical entries can keep their original date. Out-of-window
  intermediate dates are not selectable as moves. Gram edits retain historical
  date/meal/createdAt/food identity/basis/provenance and calculate from saved
  basis even if the current catalog changes. Confirmed deletion is preserved.

No domain, adapter, schema, snapshot serialization, catalog reader, development
package identity, backup rules, dependency, lockfile, fixture, nutrient evidence,
review state, canonical manifest or import/publish policy is changed. The patch
is confined to UI date validation/picker initialization, new regression tests
and correction documentation.

## Tests and validation

Six new widget cases use fixed 2026-10-29 clock:

1. Complete 2020 history -> new-log flow; explanation/disabled Save, bounded
   picker without assertion, cancel retaining 2020, explicit 2026-10-28 selection,
   then saved date exactly 2026-10-28; no implicit today/2020 row.
2. Exactly 365 days (2025-10-29) remains valid and saves at that date.
3. One day outside (2025-10-28) remains invalid; picker rejects it, then accepts
   explicit boundary selection; no row at the rejected date.
4. Today (2026-10-29) remains valid and unchanged on picker cancel/save.
5. Clock rollback bounds both pickers; cancelled candidate does not change or
   persist the form date.
6. View a genuine retained 2020 row (created while in-window), open/cancel its
   picker, edit100 ->150 g with a different current catalog, verify old date,
   full food snapshot/provenance and exact168/33.7500/0/2.8950 totals, then cancel
   and confirm deletion of the memory fixture row.

| Check | Result |
|---|---|
| Focused Flutter food-logging suite | 37/37 passed (31 existing + six new) |
| Full Flutter suite | 325/325 passed |
| Format | 119 files, zero changes in final check |
| Flutter analyze | No issues |
| Food-catalog analyze | No issues |
| Focused catalog manifest/gate checks | 55/55 passed |
| Manifest validator | STRUCTURE VALID, errors=0, three nonblocking coverage warnings; RELEASE NOT_READY (curation) |
| Normal Web / development debug Web | Both passed; Wasm dry-run succeeded |
| Raw baselines | 23/23 size/SHA-256 identical |
| Governed code/data/config diff | None: catalog tools/data, domain, storage adapter, fixture, Android config and pubspec/lockfile unchanged |
| Git diff check | Passed |
| Android native integration/manual restart | NOT RUN; no established disposable target |

Executed commands (Flutter calls include --suppress-analytics --no-version-check):

```text
dart format --set-exit-if-changed .
flutter analyze --no-pub
flutter test --no-pub test/features/food_logging/historical_date_widget_test.dart --reporter expanded
flutter test --no-pub test/features/food_logging --reporter expanded
flutter test --no-pub --reporter expanded
flutter build web --no-pub
flutter build web --debug --no-pub -t lib/main_food_dev.dart
# tools/food_catalog:
dart analyze
dart test test/starter_manifest_consistency_test.dart test/food_catalog_manifest_test.dart test/strategy_v2_v1_boundary_test.dart --reporter expanded
dart run bin/validate_food_catalog.dart
# repository root:
git diff --check
```

All checks use installed SDK/dependencies with --no-pub on Flutter commands.
No installation, upgrade, dependency resolve or SDK license acceptance. The
full food-catalog research/extraction suite was not rerun: this UI correction
changes none of its code, fixtures or inputs; the focused 55 tests and validator
check the relevant catalog invariants/gates. Existing gram, SQLite persistence/
error/owner and snapshot tests are kept unmodified and passed in focused/full
Flutter runs. No assertion or timeout was weakened. No Android diary data was
modified for testing. Software test success is not a new nutrient-content audit.
Both Web builds completed successfully. Normal Web retains the existing
CupertinoIcons font-family warning; Wasm dry-run informational output was not
silenced or treated as an Android acceptance result.


## Evidence limits and next gates

Android native integration/manual restart is NOT RUN for this correction: no
disposable target with safely replaceable app data has been established. The
existing development diary is preserved; no install/uninstall/clear/reset or
integration lifecycle is attempted. Prior DELETE_FAILED_INTERNAL_ERROR during
integration teardown is historical, not a passing persistence test or permission
to retry deletion. Prior APK/runtime hashes and screenshots remain the evidence
for e59e30f only; changed UI code requires new Android evidence on a separately
identified disposable target if required for re-acceptance. No claim that the
old APK contains this correction.

A remains a memory prototype. B correction requires a new independent audit
before B is accepted. C/catalog development import and E/production remain
unauthorized. No Supabase, import, SQL/seed, source research, push, PR or merge.
Software regression results are separate from nutrition-content review; accepted
evidence and canonical catalog retain all 23 baseline size/hash invariants:
40 manifest items remain reviewed/unpublished; accepted c41-c50 evidence remains
outside manifest; c51-c60 has no new source acceptance. Strategy checkpoint and
all prior evidence remain intact.

## Files

- lib/features/food_logging/presentation/food_diary_page.dart
- test/features/food_logging/historical_date_widget_test.dart
- docs/FOOD_LOGGING_ANDROID_B_DATE_CORRECTION.md
- docs/PLAN.md
- docs/STATUS.md
- docs/DECISIONS.md
