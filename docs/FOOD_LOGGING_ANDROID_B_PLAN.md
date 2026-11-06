# Android food logging B: approved scope and storage contract

2026-10-29. Implementation and evidence: [B report](FOOD_LOGGING_ANDROID_B_REPORT.md).

## Verified start and owner approvals

Started on `feat/food-logging-vertical-slice-dev` at
`d774f6db1389873bffa47984fa25e44b6fea00ef`, parent
`85e15652c9bbb2a066193b7ac3f0932e452bc556`, clean index/worktree.
Read AGENTS.md, prototype A report and its gate audit. Referenced policy,
schema and validator remain byte-identical to the checkpoint. The 23 governed
raw baselines, 40 reviewed unpublished items and accepted evidence are preserved.

Owner selects Android for B; Web is regression/development only. Owner explicitly
approved the SQLite stack and one fixed offline development profile without a
persona dropdown, with no claim of real authenticated multi-account acceptance.
Owner separately approved sqlite3 **3.5.2** after 3.8.0 failed resolution against
Flutter's pinned meta 1.18.0. No dependency override or existing locked package
upgrade: all 109 original versions remain unchanged.

| Declaration | Exact version / license | Platform/use |
|---|---|---|
| sqflite | 2.4.5 / BSD-2-Clause | Native Android SQLite; package also supports iOS/macOS |
| path | 1.9.1 / BSD-3-Clause | Existing transitive promoted to direct; paths |
| sqflite_common_ffi (dev) | 2.4.5 / BSD-2-Clause | Desktop real-file test adapter |
| sqlite3 (dev) | 3.5.2 / MIT | FFI tests including approved native artifacts/hooks |
| integration_test (dev) | Flutter SDK / SDK license | Android native SQLite integration tests |

Official package details/licenses: [sqflite](https://pub.dev/packages/sqflite/versions/2.4.5),
[path](https://pub.dev/packages/path/versions/1.9.1),
[sqflite_common_ffi](https://pub.dev/packages/sqflite_common_ffi/versions/2.4.5),
[sqlite3](https://pub.dev/packages/sqlite3/versions/3.5.2).
Eighteen new locked packages were reviewed against installed LICENSE files:
sqflite family BSD-2-Clause; code_assets/hooks/native_toolchain_c/process/
record_use/sync_http BSD-3-Clause; sqlite3/synchronized MIT; webdriver Apache-2.0;
flutter_driver/fuchsia_remote_debug_protocol/integration_test Flutter SDK.

## Existing tooling used, no installation authority inferred

Flutter 3.44.2/Dart 3.12.2 at C:/flutter. Existing C:/Android/Sdk: platform36,
build-tools36.0.0, NDK28.2.13676358, command-line tools19.0; emulator37.1.11.0.
Existing Pixel_7 Android36 Google APIs Play Store x86_64 AVD was booted without
wipe or snapshot load/save. Android Studio bundled OpenJDK25.0.2; existing
Gradle9.1.0/AGP9.0.1/Kotlin2.3.20 project configuration sufficed.
Initial doctor reported some licenses unaccepted. None was accepted, and no
SDK/emulator/JDK installation, upgrade or machine configuration was performed.
Project properties disable automatic SDK/JDK downloads; missing tools or license
requirements remain an owner approval gate. Build warnings are in the report.

## Local schema, privacy and identity boundary

`SqliteDiaryRepository` implements DiaryRepository independently of the diary
domain/calculation and CatalogReader. Android uses `getDatabasesPath()` plus
`noura_food_development.v1.db`, under the app-private development package
`com.example.noura.fooddev`; debug suffix avoids replacing normal NOURA data.
The normal auth/Supabase bootstrap is not used by this debug-only entrypoint.

SQLite user_version=1 and snapshot_version=1. Structured rows contain owner/id,
meal/date, optimistic version, immutable item key/name/preparation, source JSON,
item/catalog version/digest, per-100-g basis, grams, four calculated totals and
audit timestamps. Decimal TEXT preserves four-place domain arithmetic.
Composite owner/id PK and owner/date index; parameterized owner-constrained CRUD.
Every mutation validates existing owner rows; conflicting retries/stale versions
fail rather than overwrite. Safe idempotent replays preserve committed data.

Existing files are inspected read-only before any write/version callback.
Unknown versions, corrupt files/rows block unsafe operations, preserve bytes/rows,
and offer errors/retry without reset. No migrations exist before v1; future
versions require explicit transactional migrations and preservation tests. Never
reinterpret an existing unversioned database or downgrade/reset an unknown one.
Catalog changes cannot modify old snapshots; gram edits use saved basis.

Fixed owner `offline-development-profile-v1` is development identity, not login.
Repository owner isolation tests do not prove real account authentication. No
token/password/credential enters diary data. SQLite is not encrypted; debug/root
access can read it. Debug backup/cloud/device-transfer exclusions are declared,
but no forensic or all-device security guarantee is claimed. Uninstall/clear data,
device loss or file loss can remove logs. No backup/sync/recovery/upload exists.
Real account binding/unlock and production privacy need separate design/approval.

## Acceptance and remaining gates

Automated domain/widget/file/native-SQLite tests plus actual Android UI create,
process-stop/relaunch, edit, second process-stop/relaunch are separate evidence.
See report and checked-in screenshots. A remains the preserved memory prototype;
B is limited to the owner-approved offline Android development scope.
C (approved catalog pilot/import development) and E (production release) remain
separate, unauthorized. No fixture becomes published/imported catalog; no waiver
of portions, identity estimates, source review or import/release policy.
