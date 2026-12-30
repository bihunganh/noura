# M4 — chuẩn bị adapter đọc M1/M2/M3, v01 ngày 10/12/2026

Prototype lịch sử trước review. API capture và lifetime hiện hành đã được siết
trong [review adapter v02](M4_READ_ADAPTER_REVIEW_V02_20261210.md); kết quả v01
bên dưới giữ nguyên, không thay receipt cũ bằng số test mới.

Trạng thái: LOCAL_MODULE_PORT_ADAPTERS_WITH_FIXTURE_TESTS. Hành vi theo
[contract v03](REVIEW_M4_CONTRACT_V03_20261210.md): D1/D2/D4/D5 đã duyệt,
D3 tạm chưa tính adherence. Không thay công thức hoặc expected của sáu fixture.

Phạm vi owner giao: chuẩn bị read adapter trong workspace M4 bằng fixture/mock.
Không sửa M3; không nối main route/provider; không gọi nguồn thật, DEV/Auth/SQL/
Storage, tài khoản hoặc emulator M3; không commit/push. Đây chưa phải nghiệm thu
M4 hoặc tích hợp M1/M2/M3 thật.

## Nguồn được đối chiếu

- M1: `nutrition_diary_reader.dart`, `nutrition_diary_read.dart`, đọc code
  `supabase_nutrition_diary_source.dart` để hiểu boundary, không tạo SDK client.
  Reader có paging/dedup/owner/date/session generation; SDK source giữ một HTTP
  snapshot/ngày, exact count và decimal text nhưng chưa public revision/count.
- M2: `workout_history_controller.dart`, `workout_session_controller.dart`,
  `workout.dart`; đối chiếu code `supabase_workout_read_gateway.dart`, không tạo
  gateway thật. History reader kiểm owner/scope/snapshot/cursor/count/order/dedup.
- M3: chỉ đọc `progress_controller.dart`, `progress_review_projection.dart` và
  hash domain tại checkout M3 active. Không sao chép controller/providers/gateway.
  Projection public `noura-m3-review-source-v1` có lease `isCurrent`, read kiểm
  trạng thái/selection và metadata an toàn; snapshot typed nằm ở controller state.
  Hash được ghi ở `M4_ADAPTER_M3_INSPECTED_SOURCE_20261210.json`, đối chiếu lại
  sau lát trong manifest. Snapshot domain M3 trong M4 giữ nguyên pins v00.

## Giao diện thay thế được

`ModuleReviewSource implements ReviewSource`, không có SDK client, provider,
route, writer hoặc network transport. Tất cả tài nguyên do `ReviewModulePorts`
cấp. Test sử dụng `FixtureModulePorts`, không phải fallback cho production.

| Port/capture | Host phải cấp | Adapter kiểm được local |
|---|---|---|
| `capture(request)` → `ReviewModuleLease` | Owner từ verified session; callback gắn cả session epoch lẫn current request/selection, kể cả A→A | Request identity/owner trước và sau await; không bắt đầu đọc khi lease hết hiệu lực |
| `nutritionDay(lease,date)` → `ReviewNutritionDayLease` | Fresh day source, session generation, exact row count, immutable revision/time và callback hiệu lực | Dùng lại `NutritionDiaryReader`, kiểm decimal text, ngày/owner/duplicate, count và hiệu lực từng trang/ngày; kiểm lại tất cả day captures trước publish |
| `workoutHistory(lease)` → `ReviewWorkoutLease` | Gateway history đã capture đúng verified identity/session, thời điểm source được đọc và callback hiệu lực | Dùng lại `WorkoutHistoryController` để kiểm đủ trang, order, cursor, scope, owner, snapshot/count; chỉ trả sessions khi ready |
| `progressProjection(lease)` → `ReviewProgressLease` | Typed snapshot và callable projection của đúng cùng M3 controller state; loaded-at, bằng chứng complete và callback lease hiện hành | So public projection với snapshot typed và lựa chọn: contract/owner/range/phase/version/live metrics/comparison/photo metadata; reject field lạ hoặc dữ liệu stale |

Ports là trách nhiệm của bridge đáng tin cậy, không phải Auth/RLS. `isCurrent`,
complete, expectedRows hay revision tự khai báo bởi fixture không chứng minh DB
thật. Không được lấy owner từ UI để cấp credentials hoặc tự mở gate runtime.

## M1 range: tái dùng reader ngày, không giả transaction

- Duyệt từng ngày logic gồm hai biên; mỗi ngày lấy một source/capture mới.
  Không đổi ngày lịch sử theo timezone máy. Source gửi decimal text như boundary
  M1 hiện có; dữ liệu số đã decode qua float bị từ chối tại adapter.
- Gọi `NutritionDiaryReader.readDay`; reader xử lý limits 100 rows/trang,
  20 trang/ngày, kiểm trùng/owner/date. Kiểm thêm exact count của capture và ID
  không trùng xuyên ngày. Một ngày hoặc một trang lỗi thì cả miền unavailable.
- Kiểm lại cả các capture ngày trước sau khi đọc các ngày tiếp theo, không giữ
  số cũ nếu lease/revision của ngày đó đã bị thu hồi giữa chừng.
- Revision của miền là vector có cấu trúc `m1-day-vector:{date: revision,...}`,
  kể cả ngày complete-empty. `loadedAt` là thời điểm sớm nhất trong các day capture
  (bảo thủ); không nói tất cả ngày được đọc trong một transaction/thời điểm.
- `maxNutritionDays` là ngân sách transport bắt buộc host cấp, không phải rule
  nghiệp vụ giới hạn custom range. Test dùng 31; host thật chưa chọn ngân sách.
  Timeout ngày mặc định 15 giây kế thừa controller M1 hiện có, configurable để
  test. Timeout đóng wrapper để response muộn không tiếp tục mở trang/ngày khác.

## M2 history: dùng lại máy đọc hiện có

- Tạo controller history local, activate cùng identity và date range; không nối
  controller/provider/app host hiện có. Controller này chỉ dùng cổng đọc.
- Reuse limits/timeouts của `WorkoutHistoryController` (page 50, tối đa 100 trang,
  1000 sessions, 15 giây/request và 1 phút/load). Không tự nới hoặc đổi nghiệp vụ.
- Wrapper giữ snapshot ID làm revision và kiểm lease trước/sau mỗi trang.
  Chỉ publish sau ready; lỗi/partial/duplicate/count drift/cursor cycle/owner/
  scope/snapshot drift đều unavailable. Dispose reader/wrapper sau load.
- Gateway thật phải cấp loaded-at của chính snapshot được đọc. Hiện chỉ fixture
  cấp timestamp; adapter không biến thời gian trên máy thành freshness của DB.

## M3 projection: không dựng snapshot thiếu metadata

- Không dựng typed snapshot mới chỉ từ JSON projection (JSON không chứa tất cả
  phase/tombstone). Bridge phải capture snapshot gốc và projection từ đúng cùng
  state. Adapter trả snapshot typed đã kiểm, không tạo phase/audit/timezone giả.
- Dùng lại `ReviewProgress.calculate`, `ProgressComparison` và `progressPhotoPair`
  để đối chiếu delta/mốc/ảnh đã chọn. Public map phải khớp chính xác, kể cả null,
  version và `atomic_with_other_domains=false`. Field lạ bị reject thay vì copy
  URL/key/token vào Review. Chưa gọi bất kỳ image gateway hay đọc bytes ảnh nào.
- Capture `complete=true` phải xuất phát từ verified M3 gateway read, không chỉ
  từ state ready. Lease projection phải được kiểm trước/sau read, không giữ map
  đã capture qua session/selection change.
- Chưa chạy/copy `ProgressReviewProjection` thật trong M4; test hiện dùng shape
  đã đối chiếu nguồn và fixture theo interface. Class/host bridge thật vẫn chờ.

## File thêm và bằng chứng test

- `lib/features/progress_review/data/module_review_source.dart`: ports, capture
  leases và ba adapter. Không sửa UI/contract v03, M1/M2/M3 source, route/provider.
- `test/features/progress_review/module_adapter_fixtures.dart`: day-page/history-
  page/projection fixtures; timestamp, alias và session đều synthetic.
- `test/features/progress_review/module_review_source_test.dart`: 44 test mới,
  gồm sáu expected map đầy đủ, M1 multi-page/vector/count/decimal/duplicate giữa
  ngày/session/timeout, M2 snapshot/count/cursor/order-binding và M3 schema/phase/
  revision/metric/photo/private-field/revocation. Có widget test D4 qua adapter.
- STATUS/DECISIONS trong checkout M4 và các báo cáo/hash/log mới của lát này.
  Manifests/fixture/receipt cũ không sửa.

Read-model số liệu vẫn dùng logic hiện có; Nutrition text vẫn 2 chữ số theo D5;
adherence vẫn null theo D3. Tests là local author checks, không phải chứng cứ
module/live integration, RLS hoặc nghiệm thu độc lập.

## Bàn giao: phần còn chờ tích hợp

1. **Host session/request:** implement ports từ verified session; thống nhất
   epoch giữa module, bind request/phase/selection và nguồn module. Clear Review
   đồng bộ khi logout/A→A/A→B/selection/revision bị thu hồi, kể cả giá trị đã hiện.
   Callback adapter chỉ ngăn phát hành kết quả mới, không tự nối event host.
2. **M1 metadata bridge:** source ngày hiện tại chưa public snapshot revision,
   exact count và loaded-at. Cần đường cấp chứng cứ đúng hoặc range endpoint được
   review ở lát sau; không gắn nhãn complete/revision bằng ID tự bịa khi đọc thật.
   Chốt ngân sách transport/timeout tổng cho range và UX quá giới hạn tại lát đó.
3. **M2 bridge:** capture đúng gateway/identity và source-loaded-at của snapshot,
   quản lý gateway lifecycle/lease expiry. Dùng giới hạn gateway/reader thật;
   test mapping nguồn thật và snapshot expiration trước runtime acceptance.
4. **M3 bridge:** capture `controller.state.snapshot` + `ProgressReviewProjection`
   từ cùng state/scope, giữ `isCurrent`/completeness witness và loaded-at từ gateway;
   kiểm compatibility lại theo source pins khi M3 bàn giao. Không sửa M3 ở lát này.
5. **Integration UI:** nối route/providers/calendar/phase/photo choices ở lát
   riêng được giao. Ảnh thật phải qua authenticated gateway M3, không raw URL.
6. **Kiểm chứng thật sau này:** nguồn/cùng range so với từng màn module, paging/
   version/count/permission/session changes, sáu kịch bản trên cùng APK Android,
   source/APK hashes và owner acceptance. D3 vẫn chưa có công thức/fixture goal.

Không có quyết định nghiệp vụ mới cần chốt trong lát này. Các mục trên là việc
chuẩn bị và chứng minh tích hợp, chưa được biến thành quyền gọi dữ liệu thật.

## Validation

| Lệnh | Kết quả (exit 0) | Log local |
|---|---|---|
| `dart format --set-exit-if-changed .` | 230 files / 0 changed | M4_ADAPTER_FORMAT.log |
| `flutter analyze --no-pub` | No issues | M4_ADAPTER_ANALYZE.log |
| `flutter test --no-pub test/features/progress_review --reporter expanded` | 88 PASS: 74 unit + 14 widget, gồm 44 test adapter mới | M4_ADAPTER_FOCUSED.log |
| `flutter test --no-pub --reporter expanded` | 969 PASS / 19 SKIP | M4_ADAPTER_FULL_TEST.log |
| `flutter build web --no-pub` | Built build/web; Wasm dry run pass | M4_ADAPTER_WEB_BUILD.log |

19 skip giữ nguyên: hai live runtime opt-in đặt disabled trong process test,
17 ca cần SQL fixture không chạy. Không xóa test hoặc mở gate để lấy PASS. Web
còn cảnh báo font CupertinoIcons cũ của app; không sửa dependency. Web build
vẫn dùng entrypoint chính, không mount Review và không chứng minh ảnh/native.

Manifest `M4_ADAPTER_SOURCE_CHECK_20261210.json` ghi hash 13 file code/test M4,
các nguồn M1/M2 tái dùng và source M3 đã đọc. Cả 10 source copies v00 và 10 file
code/test v03 có sẵn giữ nguyên; ba file mới là implementation/test của lát này.
Ba source M3 được đối chiếu sau lát vẫn khớp lúc inspection; không ghi checkout M3.
Không repin/ghi đè manifest hoặc receipt cũ, không commit/push.

Theo hướng dẫn skill Supabase đã đọc, chỉ đối chiếu tài liệu công khai và source
SDK được pin; không thay API/SDK hoặc chạy query thật trong phạm vi owner cấm:
[changelog](https://supabase.com/changelog.md),
[Flutter v3 notice](https://supabase.com/changelog/supabase-flutter-v3),
[Dart select/count reference](https://supabase.com/docs/reference/dart/select).
Các tài liệu công khai không thay cho bằng chứng runtime/backend của dự án.
