# NOURA — hồ sơ MVP và hướng dẫn kiểm chứng

NOURA là đồ án ứng dụng di động Flutter theo dõi dinh dưỡng, tập luyện và tiến trình thể chất, với hướng Progress Review/AI tích hợp. Hồ sơ cập nhật09/12/2026; các mốc đạt dưới đây chỉ áp dụng phạm vi DEV được ghi trong receipt, không phải nghiệm thu toàn MVP của GVHD.

## Xem gói minh chứng

- [Tình trạng sáu mục MVP](docs/MVP_EVIDENCE_STATUS_20261209.md).
- [Bảng đối chiếu đề cương](docs/proposal-compliance.md).
- [Kịch bản demo và phần video còn thiếu](defense/demo-script.md).
- [Bảng số đo](evidence/mvp/results/README.md), [CSV snapshot](evidence/mvp/results/nutrition-snapshot-check.csv), [CSV test](evidence/mvp/results/test-summary.csv).
- [Dữ liệu thử và provenance](evidence/mvp/data/README.md), [ảnh giao diện](evidence/mvp/screenshots/), [log kiểm tra](evidence/mvp/logs/).
- [Báo cáo tuần1–10](reports/); tuần10 có bổ sung hồi cố ngày09/12 từ receipt M2 ngày06/12.

M0/M1 đã đạt core Android DEV; M2 đã đạt bounded Android DEV trên app/entrypoint riêng. M3 vẫn PARTIAL, chưa nghiệm thu ảnh/native; Review và AI sản phẩm chưa có nghiệm thu. **Chưa có một video demo thật hoặc APK được nghiệm thu chạy end-to-end toàn phạm vi.** Full Flutter M3 ngày09/12 ghi1404PASS/25SKIP/1FAIL; file đó chạy riêng31PASS. Không bỏ kết quả FAIL khi công bố.

## Tái lập bảng kết quả và kiểm tra báo cáo

```powershell
python scripts/reproduce_results.py
python scripts/reproduce_results.py --check
python -m pip install pyyaml jsonschema
python scripts/validate_submission.py --reports
```

Hai lệnh đầu không cần mạng hay secret; tính lại bảng đối chiếu từ các input/quan sát đã lưu và kiểm SHA256. Chúng không chạy lại Android/Supabase hoặc đo hiệu năng mới. Workflow GitHub `Validate report and evidence` kiểm schema và khả năng tái lập CSV; không phải CI nghiệm thu ứng dụng Flutter.

## Chạy source đúng phiên bản

Nhánh `master` hiện phục vụ hồ sơ báo cáo và source nền cũ; chưa đồng bộ toàn bộ tiến độ M3 local. Để xem baseline M2 đã được checkpoint, clone vào thư mục mới, không đổi nhánh/restore trên checkout đang có công việc dở:

```powershell
git clone https://github.com/bihunganh/noura.git noura-demo
git -C noura-demo checkout --detach baa327057527ba9c3648e0a270e02e3f05b132f7
cd noura-demo
flutter pub get
flutter devices
```

Tạo cấu hình DEV local từ `config/dev.example.json`, dùng URL và publishable client key của môi trường được phép; không commit config thật. Không nhập PAT, Storage secret hoặc service-role key vào app. Chọn device ID được `flutter devices` liệt kê rồi chạy:

```powershell
flutter run -d <device-id> -t lib/main_workout_dev.dart --dart-define-from-file=config/dev.json
```

Entry point trên là Workout DEV riêng; đối chiếu [receipt M2](evidence/mvp/results/m2-owner-acceptance-20261206.json) trước khi diễn. Không coi fresh clone tự có backend/fixture được cấp phép hoặc tự chạy migrations. [Receipt Nutrition](docs/M0_M1_NUTRITION_RUNTIME_20261130.md) ràng buộc nguồn local/hash và APK4003 của lượt30/11; clone M2 không phải bằng chứng đã thử lại Nutrition trên cùng APK.

Flutter dùng `lib/` và `test/`. Bộ kiểm tra cấu trúc tổng quát của mẫu GPRS yêu cầu `src/`/`tests/`, nên vẫn cần GVHD/LMS xác nhận profile mobile phù hợp; không tạo thư mục giả để nhận PASS. Config `web_application` là giá trị mẫu xuất từ LMS, chưa tự đổi loại đánh giá.

## Tài liệu README lịch sử

<details>
<summary>Nội dung README trước khi bổ sung hồ sơ09/12 — giữ để truy vết, không dùng làm trạng thái mới nhất</summary>

# NOURA

NOURA là đồ án ứng dụng Android giao diện tiếng Việt liên kết **Nutrition,
Workout, Progress và AI** theo người dùng, thời gian và goal phase. Điểm trọng
tâm là Progress Review đa miền và AI READ–ANALYZE–ACT có xác nhận; backend/nghiệp
vụ tính toán, kiểm quyền và lưu dữ liệu. Web hỗ trợ phát triển. Hạn khoảng
tháng 2/2027 chưa có ngày cụ thể; không còn kế hoạch nutrition-only/tháng 11.

## Tài liệu đang điều hành

- [Phạm vi và đối chiếu đề cương](docs/THESIS_SCOPE_V2.md).
- [Đặc tả bản cốt lõi](docs/PRODUCT_SPEC.md).
- [Milestone M0–M6, phụ thuộc và thời gian giả định](docs/PLAN.md).
- [Tiêu chí nghiệm thu đo được](docs/ACCEPTANCE_CRITERIA.md).
- [Trạng thái và bằng chứng](docs/STATUS.md), [quyết định](docs/DECISIONS.md),
  [board dự án](docs/AI_PROJECT_BOARD.json).

## Hiện trạng có giới hạn

Nutrition app chính đã tìm món → gram → preview/xác nhận → lưu Supabase và
Today/Diary thật.416tests/format/analyze/Web/Androidbuild và source review PASS.
Pixel_7/4003 đã kiểm A→B→A/restart/coldboot/update, exact snapshots và quyền/
replay backend với postflight hoàn tác. M0/M1 coreAndroid/dev6 đã nghiệm thu
qua verdict độc lập PASS_CORE_DEV_ANDROID; [report](docs/M0_M1_NUTRITION_RUNTIME_20261130.md). Web write
còn chặn. Workout M2 đã nghiệm thu bounded Android DEV06/12 theo
[receipt](docs/m2/WORKOUT_M2_OWNER_ACCEPTANCE_20261206.json); Progress/Review/AI
chưa triển khai. [Bàn giao M3/chat mới](docs/handoff/NOURA_M3_HANDOFF_20261206.txt). AuditCLI BLOCKED lịch sử
giữ nguyên, không phải verdict của kiểm chứng runtime mới.

Q3 đã chốt ngày/snapshot app chính theo Supabase. Q4 cho phép riêng sáu món
gram-only noura-dev, import/postflight xong; canonical40 reviewed/unpublished
giữ nguyên. Không cần 100 món và không suy ra quyền production. Wearable/Health
Connect/Apple Health/barcode/nhà hàng/giáo án tự động/ảnh nâng cao/timelapse là
hướng sau đồ án; bốn module chính giữ nguyên.

Khung 13 tuần đến cuối tháng 2 là ước lượng có điều kiện, gồm 2 tuần đánh giá/
hồ sơ và 1 tuần buffer; chi tiết/giả định/điểm cần GVHD xác nhận trong PLAN/scope.
Các lệnh và mốc cũ bên dưới được giữ để tham khảo; chúng không tự cấp quyền chạy
runtime, sửa dữ liệu hay phủ quyết phạm vi mới nhất.

<!-- NOURA_HISTORY_START: README.md -->
<details>
<summary>Bản trước đối chiếu phạm vi ngày 29/11/2026 — lưu nguyên văn để truy vết, không điều hành kế hoạch hiện tại</summary>

# NOURA

NOURA is an English-language, international calorie and meal tracker with stronger Vietnamese-food coverage. It is a solo graduation project targeting November 2026, developed on Flutter Web first and validated on Android before release.

## Current state

Milestones 0-3 establish the Flutter foundation, responsive app shell, nutrition
onboarding, Daily Plan Calculator v2, and authenticated profile/plan persistence.
The merged UI foundation and nickname setup are part of the current Flutter app.
The core schema and onboarding RPC migrations were manually applied to the
development project and passed their documented postflight, isolation, and
runtime checks.

Milestone 4B implements the food schema, authenticated search and custom-food
lifecycle RPCs, and trusted food-log mutation RPCs. The migrations were applied
to the development project and their approved runtime and cleanup scopes were
verified. This is development evidence only and is not a production deployment
or production-readiness claim. The local `4d3c-reviewed-v1` curation manifest
now contains 40 reviewed but unpublished starter foods backed by 40/40 reviewed
and accepted nutrient-curation records. Its catalog status remains `curation`,
and it is not approved, import-ready, or release-ready. No catalog import,
remote verification, Supabase deployment, or Flutter food implementation was
part of this review slice.

## Backend schema design

Canonical ordered SQL migrations are under `supabase/migrations/`. The
`20260821000100_complete_nutrition_onboarding_rpc.sql` and
`20260822000100_harden_onboarding_rpc_idempotency.sql` migrations were manually
applied and runtime-verified in the development project. Review
`docs/BACKEND_SCHEMA.md`, `docs/SECURITY.md`, and `supabase/README.md` before any
manual apply step. The repository is not linked to the Supabase CLI.

Milestone 4B is implemented through ordered migrations for the eight-table food
schema, authenticated search and custom-food lifecycle, stale-conflict handling,
and trusted food-log mutations. The tracked operator evidence records successful
development application and verification for 4B1, 4B2a, and 4B2b within their
documented boundaries, including runtime and cleanup scopes. Catalog-dependent,
timezone/session-manipulation, historical-fixture, and account-deletion cascade
cases remain deferred or elevated as documented. No production application is
claimed, and every future schema or data change still requires a separately
reviewed forward migration and apply plan.

## Development configuration

Copy `config/dev.example.json` to the ignored `config/dev.json` and add only the
development project URL and Supabase publishable client key. Never use a service-role
key. Start Flutter Web with:

```powershell
flutter run -d chrome --dart-define-from-file=config/dev.json
```

In VS Code, open **Run and Debug**, select **NOURA Web (noura-dev)**, and press
F5. The shared launch target passes
`--dart-define-from-file=config/dev.json`. Create that ignored local file from
`config/dev.example.json`; do not commit real configuration values. After
changing a compile-time Dart define, stop and restart Flutter because hot reload
and browser refresh do not replace compile-time configuration.

Missing or malformed defines show a safe setup screen. Development confirmation
email is captured by Mailtrap Email Sandbox at `sandbox.smtp.mailtrap.io` on port
`2525`, not delivered to the recipient's real inbox. SMTP username/password remain
dashboard-only and must never be added to this repository. Supabase Email OTP Length,
the Confirm Signup template copy using `{{ .Token }}`, Flutter validation, and tests
must all remain aligned to six digits.

Development runtime verification completed real signup, six-digit signup OTP,
transactional RPC persistence, navigation to Today, and session restoration after a
browser refresh without a Welcome flash or Flutter exception. Auth logs also exposed
two corrected SMTP setup failures (TLS mode on port 465 and invalid SMTP credentials).
The app now classifies Auth HTTP 5xx/`unexpected_failure` as a sanitized server error,
not as an offline condition. This is development evidence only; production SMTP,
domain configuration, and real-inbox delivery remain deferred.

Milestone 4A defines the food-logging product contract, and Milestone 4B
implements its backend schema and trusted RPC boundary. Milestone 4C adds the
versioned Git manifest/schema under `data/food_catalog` and isolated local
validation tooling under `tools/food_catalog`. Milestone 4D3c atomically
populated 40 items with stable candidate-based keys and exact accepted USDA
nutrient evidence; the follow-on 4C owner review marks all 40 items reviewed at
`2026-10-06T10:30:51Z` without publishing them. Aliases and household portions
remain empty. Direct gram logging is technically supported by the backend
contract. Validation reports three expected coverage
soft-target warnings (fitness/basic 23/30, Vietnamese 10/40, Western 7/30);
the manifest is structurally valid and `releaseReady` remains false. No
renderer, generated SQL, seed/import, Supabase operation or deployment,
publication, Flutter food repository, RPC adapter, state, UI, or production
food API is included. No catalog import or remote verification occurred in
this milestone. See `docs/FOOD_LOGGING_SPEC.md` and
`docs/FOOD_DATA_STRATEGY.md` for the remaining curation and release gates.

## Local validation

```powershell
dart format --set-exit-if-changed .
flutter analyze
flutter test
flutter build web
```

Tests use injected gateways and require neither Supabase credentials nor network access.
Never put private service credentials in the Flutter client; keep them in backend secrets.

See `docs/PLAN.md` and `docs/STATUS.md` before starting work.

</details>
