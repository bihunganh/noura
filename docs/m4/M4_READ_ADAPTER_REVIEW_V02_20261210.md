# M4 — review adapter đọc, v02 ngày 10/12/2026

Phạm vi: workspace riêng `feat/m4-review-20261210`, HEAD nền
`baa327057527ba9c3648e0a270e02e3f05b132f7`. Review và sửa local fixture/mock
theo contract v03. Không sửa M3, M1/M2 source, route/provider/app, dependency,
không DEV/Auth/SQL/Storage hoặc tài khoản/emulator, không commit/push.

Đây là author rereview, không phải audit độc lập hoặc nghiệm thu M4. Quyết định
D1/D2/D4/D5 giữ nguyên; D3 vẫn tạm chưa tính adherence. Không sửa expected của
sáu fixture, không repin/ghi đè các receipt/manifests cũ.

## Finding và sửa

| ID | Mức | Trước sửa | Sửa local |
|---|---|---|---|
| AR-01 | P2 | Capture M1/M2/M3 không mang liên kết bắt buộc tới parent lease. Port trả nhầm cached capture của lượt cũ nhưng cùng owner/range và callback vẫn true có thể được nhận | Mỗi capture bắt buộc có `lease`; adapter kiểm cùng object identity với lease đã capture cho request hiện tại trước khi dùng payload |
| AR-02 | P2 | M1 capture không có ngày riêng. Response rỗng của ngày khác có thể lọt vì không có row để kiểm date | `ReviewNutritionDayLease.date` bắt buộc khớp ngày yêu cầu, kể cả complete-empty |
| AR-03 | P2 | M1 chỉ kiểm session từng ngày riêng lẻ; các capture có thể giữ những generation A khác nhau nhưng mỗi callback riêng đều current | Giữ một `NutritionDiarySession` identity cho toàn range; đổi generation xuyên ngày bị từ chối, kể cả cùng owner |
| AR-04 | P2 | M2 chỉ kiểm các page đồng nhất với nhau, chưa gắn snapshot ID đó với capture chứa loaded-at/identity | `ReviewWorkoutLease.expectedSnapshotId` bắt buộc; kiểm ngay từng page trước khi cho reader dùng. ID lệch metadata fail ở trang đầu |
| AR-05 | P2 | Timeout chỉ bao phần reader M1/M2; chờ Future cấp capture M1/M2/M3 có thể treo vô hạn | `captureTimeout` configurable, mặc định 15s, áp dụng từng acquisition. Capture về muộn không được dùng để mở page/projection |

AR-01/02/03 có 5 ca tái hiện **5 FAIL / 0 PASS** trước sửa trong
`M4_ADAPTER_REVIEW_BEFORE.log`. AR-04/05 là gap của interface/lifetime được
bổ sung field/timeout và regression riêng sau sửa; không gán sai log before đó
cho những ca chưa tồn tại lúc đầu.

## Adapter-port contract v02 (hành vi Review vẫn v03)

Đây là thay đổi giao diện local so với prototype adapter v01, không đổi public
projection `noura-m3-review-source-v1` hoặc contract nghiệp vụ `noura-review-local-v03`.
Các constructor capture nay bắt buộc:

- `ReviewNutritionDayLease`: `lease`, `date` bên cạnh source/session/currentSession/
  revision/loadedAt/expectedRows/isCurrent. Cùng range dùng cùng session identity
  theo quy tắc M1 tạo một object cho mỗi authenticated generation; source vẫn mới
  cho từng ngày/load. Không tạo NutritionDiarySession riêng cho mỗi ngày.
- `ReviewWorkoutLease`: `lease`, `expectedSnapshotId` bên cạnh gateway/identity/
  loadedAt/isCurrent. Bridge phải cấp metadata của chính snapshot đó; không lấy
  timestamp của capture cũ rồi đọc snapshot mới. Gateway/page đầu phải khớp witness.
- `ReviewProgressLease`: `lease` bên cạnh typed snapshot + callable projection,
  complete/loadedAt/isCurrent của cùng controller state.

`ReviewModuleLease.requireCurrent(request)` vẫn kiểm request identity/owner và
callback current. Cả parent lease lẫn module/source lease phải hiện hành trước/sau
await. Binding identity chỉ bắt sai capture/cache; không xác thực Auth hoặc RLS.
Bridge đáng tin cậy vẫn phải chứng minh epoch, completeness và source revisions.

`captureTimeout` mặc định 15s cho từng acquisition; `nutritionDayTimeout` mặc định
15s cho phần đọc ngày sau acquisition. Đây là budget transport riêng từng bước,
không phải TTL/freshness hoặc timeout tổng của range. M2 reader vẫn giữ budgets
cũ. Timeout không hủy vật lý Future/I/O đã chạy: host/port phải quản lý cleanup
hoặc hủy tài nguyên acquisition về muộn; adapter chỉ bỏ kết quả, không đọc tiếp.

Loaded-at là metadata quan sát của đúng lượt source read, không phải thời điểm
last-modified hay bảo đảm DB hiện tại chưa thay đổi. M1 vẫn giữ vector revision
theo ngày và thời điểm sớm nhất; không tuyên bố snapshot transaction xuyên ngày
hoặc xuyên ba miền. Các page/count/duplicate/order/cursor checks tiếp tục tái dùng
`NutritionDiaryReader` và `WorkoutHistoryController`, không nhân bản công thức.

## Test và sáu fixture

13 ca mới trong `module_adapter_review_test.dart`:

- 3 ca cached capture từ request cũ của M1/M2/M3, cùng selection nhưng khác lượt.
- M1 empty-day binding và cross-day same-owner generation.
- M2 expected revision khác snapshot page, reject trước khi đọc trang tiếp.
- 3 ca chờ capture timeout; cho gate trả muộn và xác nhận không mở page hoặc đọc projection.
- 4 ca page M2: request cursor sai, thiếu count, empty-page còn cursor,
  completed row nằm ngoài khoảng. Reader không silently filter rồi coi complete.

44 ca adapter v01 giữ nguyên assertions, tiếp tục kiểm owner/epoch/count/revision,
duplicate, partial pages, lease thu hồi giữa lượt, M3 schema/private field và D4.
Helper fixture được cập nhật để cấp lease/date/snapshot ID của đúng lượt hiện tại.
Sáu expected map R01–R06 và trạng thái ready/empty vẫn khớp, kể cả biên ngày,
thiếu mốc, volume null và B empty. Callback JSON không bị coi là test runtime;
các Future/lease test riêng là bằng chứng local cho lifetime, chưa phải host thật.

## File thay đổi

- `lib/features/progress_review/data/module_review_source.dart`: binding capture,
  range session identity, snapshot witness và timeout acquisition.
- `test/features/progress_review/module_adapter_fixtures.dart`: thêm các field
  bắt buộc đúng parent lease/ngày/snapshot. Không đổi JSON gốc.
- Thêm `test/features/progress_review/module_adapter_review_test.dart`.
- Thêm báo cáo/manifest/log review; cập nhật STATUS/DECISIONS chỉ tại M4.
  Không đổi domain/UI/formatter v03 hoặc bất kỳ source M1/M2/M3 nào.

## Bàn giao phần còn chờ tích hợp

1. **Session/request host:** cấp lease từ verified session; cùng epoch xuyên
   module và current selection/phase; clear Review đồng bộ khi logout, A→A,
   A→B, đổi selection/revision, kể cả giá trị đã được hiển thị. Binding local
   không tự nối các event hoặc thu hồi UI đã publish.
2. **M1 bridge:** công khai/capture exact count, immutable revision và loaded-at
   thực của từng ngày; gắn đúng `lease`/`date`, reuse một auth-generation identity
   suốt range, chứng minh source pages cùng snapshot. Chốt transport budget/
   timeout tổng cho range và lifecycle tài nguyên muộn trong lát tích hợp.
3. **M2 bridge:** lấy expected snapshot ID và loaded-at của cùng snapshot, ví dụ
   capture/buffer từ gateway read đã xác minh trước khi expose pages. Gateway
   hiện có chưa public đầy đủ witness metadata này; không tự bịa stamp/ID. Giữ
   identity/lifetime/expiration và kiểm actual gateway sau khi được giao nối thật.
4. **M3 bridge:** typed snapshot + current projection từ đúng một controller
   state/scope, completeness witness/loaded-at và đúng parent lease. Kiểm lại
   compatibility nguồn M3 ở handoff; chưa copy/chạy class projection thật trong M4.
5. **App/media/runtime:** route/provider/calendar/phase/photo choices, ảnh private
   qua gateway đã duyệt; kiểm sáu kịch bản đối chiếu từng module trên cùng APK,
   permission/session/paging/failure, hashes và owner acceptance ở lát riêng.
6. **D3:** chưa có công thức hoặc fixture goal để tính adherence; giữ null và nhãn
   tạm chưa tính. Không hạ hoặc xóa AC-R2 vì mock/UI/test local pass.

Không có quyền tích hợp/live mới hoặc quyết định nghiệp vụ mới phát sinh từ review.
Các mục trên vẫn chưa được chứng minh bởi fixture hoặc interface tự khai báo.

## Validation

| Lệnh | Kết quả (exit 0) | Log local |
|---|---|---|
| `dart format --set-exit-if-changed .` | 231 files / 0 changed | M4_ADAPTER_REVIEW_FORMAT.log |
| `flutter analyze --no-pub` | No issues | M4_ADAPTER_REVIEW_ANALYZE.log |
| `flutter test --no-pub test/features/progress_review --reporter expanded` | 101 PASS: 87 unit + 14 widget; thêm 13 regression | M4_ADAPTER_REVIEW_FOCUSED.log |
| `flutter test --no-pub --reporter expanded` | 982 PASS / 19 SKIP | M4_ADAPTER_REVIEW_FULL_TEST.log |
| `flutter build web --no-pub` | Built build/web; Wasm dry run pass | M4_ADAPTER_REVIEW_WEB_BUILD.log |

19 skip giữ nguyên (hai runtime opt-in disabled, 17 ca thiếu SQL fixture), không
bật live để thay thế bằng chứng mock. Không xóa/vô hiệu hóa test để lấy PASS.
Web còn cảnh báo CupertinoIcons cũ, không sửa dependency. Build entrypoint chính
không mount Review; widget test là bằng chứng local, không có visual/native/live
acceptance. Full suite chỉ cho checkout M4 + snapshot nguồn đã chọn, không phải
toàn bộ M3 active.

Log mới có tiền tố `M4_ADAPTER_REVIEW_`; manifest
`M4_ADAPTER_REVIEW_SOURCE_CHECK_20261210.json` ghi hash 14 file code/test, so với
v01 chỉ thay adapter + fixture helper và thêm regression file. 10 source copies
v00, 10 file code/test v03 và 8 nguồn M1/M2 giữ nguyên. Các log/manifests v01 giữ
nguyên làm lịch sử, không repin receipt hoặc commit/push.
