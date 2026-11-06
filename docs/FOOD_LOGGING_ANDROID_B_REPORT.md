# Android food logging B development report

2026-10-29. Branch `feat/food-logging-vertical-slice-dev`, starts at
`d774f6db1389873bffa47984fa25e44b6fea00ef` (A), parent strategy checkpoint
`85e15652c9bbb2a066193b7ac3f0932e452bc556`. Clean index/worktree verified before
work. This report belongs to the B change set; local commit ID is in Git history
and handoff. No A implementation or long import audit was repeated.

## Separate milestone outcomes

- A: original memory prototype preserved at d774f6d; Web still uses that adapter.
- B: Android durable development slice, within the owner's explicitly approved
  single fixed offline profile scope. Actual app two-process restart evidence
  below supplements native integration, file repository, unit and widget tests.
  Real multi-account authentication has NOT been accepted or implemented.
- C: approved catalog pilot/import development NOT AUTHORIZED or executed.
- E: production release NOT AUTHORIZED or executed.

## Changes and storage contract

See [approved plan](FOOD_LOGGING_ANDROID_B_PLAN.md) for package versions/licenses,
owner decisions and existing tooling inventory. sqlite3 3.8.0 could not resolve
without changing Flutter's meta pin; owner approved 3.5.2. All 109 original locked
versions remain unchanged. No new tooling, SDK/emulator installation, license
acceptance, machine setting or Flutter upgrade. Existing SDK build completed;
project disables automatic SDK/JDK downloads. No further dependency approval is
pending for this scope.

`SqliteDiaryRepository` adapts existing DiaryRepository, independently from
CatalogReader and unchanged deterministic domain arithmetic. SQLite schema v1 /
snapshot v1 stores structured snapshot fields and four-place decimal TEXT:
owner/id, date/meal, grams, calculated kcal/protein/carb/fat, immutable per-100-g
basis, item key/name/preparation, provenance JSON, item/catalog version/digest,
optimistic version and audit timestamps. Composite owner/id PK, owner/date index,
parameterized owner CRUD and transaction rollback/idempotent replay prevent
cross-owner writes, stale overwrites and false successful saves. Old gram edits
use saved basis even when catalog identity/nutrients change.

Existing database is inspected read-only before versioned open. Unknown schema,
unversioned existing tables, corrupt data and unknown snapshot versions produce
preservation errors, no reset/delete/regeneration. Future migrations require
explicit transactional transitions/tests; there is no pre-v1 migration invented.
Loading/empty/error/retry and safe corrupt/version messages are visible. Failed
writes keep input and do not report success. Schema checks validate version,
SQLite integrity and expected columns; this is not forensic tamper detection.

Android debug entrypoint uses fixed `offline-development-profile-v1`, no persona
dropdown or Supabase/auth bootstrap. Isolated package `com.example.noura.fooddev`
stores `noura_food_development.v1.db` in app-private getDatabasesPath(), normally
`/data/user/0/com.example.noura.fooddev/databases/`. Debug cloud/transfer backups
are excluded. Data is unencrypted; debug/root access can read it. Uninstall,
clear-data or loss may destroy it. No token/credential, sync, backup, recovery,
automatic upload or production privacy claim. Repository owner partition tests
cannot substitute for future authenticated identity/session binding.

## Actual Android app evidence

Existing Pixel_7 emulator, Android36 x86_64; full fingerprint, APK/source and PNG
SHA-256 values: [evidence.json](evidence/food_logging_android_b/evidence.json).
The tested app APK was built from this B working tree before documentation and
a formatting-only brace fix in the integration test; runtime source hashes are
recorded. This is a debug development APK, not a production release artifact.

1. Used the visible app to choose **raw, boneless, skinless chicken breast**.
   The list also explicitly distinguished cooked/roasted chicken. 100 g preview
   and save for Meal 1 / 2026-10-29 gave 112 kcal, 22.5 protein, 0 carb, 1.93 fat.
2. `adb shell am force-stop com.example.noura.fooddev`; pidof was empty. Relaunch
   with `am start -n com.example.noura.fooddev/com.example.noura.MainActivity`.
   PID changed 6484 -> 6763; entry and daily totals remained 100 g / 112 kcal.
3. Used **Edit saved snapshot**, changed grams to 150 and saved: 168 kcal,
   exact protein33.7500/carb0.0000/fat2.8950 (UI displays 33.8/0.0/2.9).
4. Second force-stop verified no PID; relaunched same activity. PID changed
   6763 -> 6955. Saved 150 g entry and 168 kcal daily totals remained.

Screenshots: [100 g preview](evidence/food_logging_android_b/01-raw-100g-preview.png),
[saved](evidence/food_logging_android_b/02-saved-100g.png),
[first restart](evidence/food_logging_android_b/03-restart-one-100g.png),
[150 g edit](evidence/food_logging_android_b/04-edit-150g-preview.png),
[second restart](evidence/food_logging_android_b/05-restart-two-150g.png).
These are actual visible app captures using the
[computer-use skill](<C:/Users/naru miner/.codex/plugins/cache/openai-bundled/computer-use/26.1023.51421/skills/computer-use/SKILL.md>).
Exact decimals are asserted by tests; screenshots establish UI/restart behavior,
not independent laboratory validation of nutritional content. Manual deletion,
corruption injection and invalid-input permutations were not performed against
the real stored diary; automated widget/native repository tests cover them.
No real diary data was cleared, uninstalled or reset by manual verification.

Reproduce using existing sufficient tooling only:

```powershell
$env:ORG_GRADLE_PROJECT_foodDevelopment='true'
flutter build apk --debug --no-pub -t lib/main_food_dev.dart
# Installs the isolated development package; never clear/uninstall old diary.
adb -s emulator-5554 install -r build/app/outputs/flutter-apk/app-debug.apk
adb -s emulator-5554 shell am start -n com.example.noura.fooddev/com.example.noura.MainActivity
# After saving via UI:
adb -s emulator-5554 shell pidof com.example.noura.fooddev
adb -s emulator-5554 shell am force-stop com.example.noura.fooddev
adb -s emulator-5554 shell pidof com.example.noura.fooddev
adb -s emulator-5554 shell am start -n com.example.noura.fooddev/com.example.noura.MainActivity
# Inspect UI, edit/save, and repeat the process stop/start and UI verification.
```

Native integration command: `flutter test --no-pub
integration_test/food_diary_android_test.dart -d emulator-5554 --reporter expanded`
with the same foodDevelopment property. Run on a disposable development target:
Flutter integration-test lifecycle may replace/uninstall its target app package.
The executed run passed all 12 tests; teardown attempted uninstall but Android
returned DELETE_FAILED_INTERNAL_ERROR. This warning is not a persistence proof.
The normal APK was then installed with `-r`, before any manual diary was created.
No destructive retry was attempted. Do not rerun integration lifecycle against
valuable offline diary data without a separately reviewed preservation plan.

## Validation

| Check | Result |
|---|---|
| Focused food logging tests | 31 passed: 15 A tests retained + 12 file SQLite + 4 Android startup widget cases |
| Full Flutter tests | 319 passed |
| Format | 118 Dart files, 0 changes |
| Flutter analyze | No issues on final source; a missing brace in the new integration test was corrected, no behavior change |
| Android native integration | 12/12 passed on emulator-5554, actual Android sqflite/file operations |
| Actual Android UI/process restart | Passed create100/restart/edit150/restart; screenshots and process evidence above |
| Android debug APK | Built successfully with existing SDK; package/activity verified using aapt |
| Food-catalog tests | 680 passed, both pinned archives supplied; default timeouts unchanged |
| Food-catalog analyze | No issues |
| Normal Web build | Passed, Wasm dry-run succeeded |
| Development Web debug build | Passed, Wasm dry-run succeeded; Web remains memory prototype |
| Manifest validator | STRUCTURE VALID, 0 errors, 3 coverage warnings; RELEASE NOT_READY (curation lifecycle) |
| Baselines / existing lock versions | 23/23 raw hashes/sizes match; 109/109 original versions unchanged |
| Git diff check | Passed after removing an extra pubspec EOF blank line |

Commands (Flutter calls used `--suppress-analytics --no-version-check`):

```text
dart format --set-exit-if-changed .
flutter analyze --no-pub
flutter test --no-pub test/features/food_logging
flutter test --no-pub --reporter expanded
flutter test --no-pub integration_test/food_diary_android_test.dart -d emulator-5554 --reporter expanded
flutter build apk --debug --no-pub -t lib/main_food_dev.dart
flutter build web --no-pub
flutter build web --debug --no-pub -t lib/main_food_dev.dart
# tools/food_catalog working directory:
dart analyze
dart test --reporter expanded
dart run bin/validate_food_catalog.dart
# repository root:
git diff --check
```

Full catalog tests used NOURA_SR_ARCHIVE and NOURA_FOUNDATION_ARCHIVE pointing
to existing `C:/dev/food-archive-4c5/FoodData_Central_sr_legacy_food_json_2018-04.zip`
and `FoodData_Central_foundation_food_json_2026-04-30.zip`. No archive downloads.
Build diagnostics: existing CupertinoIcons font-family warning in normal Web
build; Android Java native-access/SDK XML parser-version warnings. Builds passed;
no warning was silenced by installing/upgrading tools. Integration teardown
warning is disclosed separately above. No visual-design accuracy claim.


## Preserved evidence and gate audit

All 23 strategy-v2 raw-file size/SHA-256 baselines match, including the canonical
manifest and accepted evidence. Forty items retain review/publication state;
c41-c50 remain accepted evidence outside manifest; c51-c60 remain source-unaccepted.
No fixture, original test, canonical manifest, accepted ledger, policy/schema/
validator or nutrient evidence was changed. Existing [gate audit](FOOD_LOGGING_DEV_GATE_AUDIT.md)
continues to point to the same policy/schema/validator and was not rewritten.

Software checks validate implementation; they are not a new nutrition audit.
No import artifact/production seed, Supabase access, catalog expansion, source
research, publish, push or merge occurred. Gram-only development logging does
not waive default portions, B estimate restrictions or any catalog gate.

C requires owner-approved catalog snapshot/membership, policy activation and
portion/estimate decisions where relevant, publication/import-ready lifecycle,
identity/collision/evidence clearance, and separately reviewed import tooling,
environment authorization and verification. E additionally requires production
identity/privacy/security, production catalog/release review and explicit release
authorization. B completion in this limited development scope authorizes neither.

## Changed files in this checkpoint

```text
android/app/build.gradle.kts
android/app/src/debug/AndroidManifest.xml
android/app/src/debug/res/xml/food_dev_data_extraction_rules.xml
android/gradle.properties
docs/DECISIONS.md
docs/FOOD_LOGGING_ANDROID_B_PLAN.md
docs/FOOD_LOGGING_ANDROID_B_REPORT.md
docs/PLAN.md
docs/STATUS.md
docs/evidence/food_logging_android_b/01-raw-100g-preview.png
docs/evidence/food_logging_android_b/02-saved-100g.png
docs/evidence/food_logging_android_b/03-restart-one-100g.png
docs/evidence/food_logging_android_b/04-edit-150g-preview.png
docs/evidence/food_logging_android_b/05-restart-two-150g.png
docs/evidence/food_logging_android_b/evidence.json
integration_test/food_diary_android_test.dart
lib/development/android_food_development_app.dart
lib/features/food_logging/application/food_diary_controller.dart
lib/features/food_logging/data/sqlite_diary_repository.dart
lib/features/food_logging/domain/diary_storage_failure.dart
lib/main_food_dev.dart
pubspec.lock
pubspec.yaml
test/features/food_logging/android_storage_widget_test.dart
test/features/food_logging/sqlite_diary_repository_test.dart
test/support/sqlite_diary_contract.dart
```
