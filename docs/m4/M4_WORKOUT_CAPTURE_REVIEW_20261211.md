# M4 — review và chốt bridge Workout, 11/12/2026

Đọc source/test/handoff hiện có và đối chiếu gateway/reader M2 tại M4.
Git root/branch/HEAD giữ nguyên: `noura-m4-review-20261210/noura`,
`feat/m4-review-20261210`, `baa327057527ba9c3648e0a270e02e3f05b132f7`.
Chỉ sửa bridge/test/docs/m4; không sửa M3, nguồn M1/M2, route/provider/entrypoint,
dependency, không DEV/Auth/SQL/Storage, emulator/tài khoản hoặc commit/push.

## Kết quả review

**Một điểm không nhất quán đã sửa:** field `ReviewWorkoutLease.isCurrent()` do
factory trả về trước đây chỉ gọi predicate SDK của caller. Khi parent request
bị thu hồi mà SDK session còn current, field vẫn true. Test tái hiện trước sửa
1 FAIL ở `M4_WORKOUT_CAPTURE_REVIEW_BEFORE_20261211.log`.

Đường qua `ModuleReviewSource.workout` và buffered gateway đã kiểm parent riêng,
nên kết quả cũ vẫn bị chặn ở các đường đó; không có bằng chứng lộ dữ liệu từ lỗi
này. Sửa để tín hiệu public của capture và guard đọc thống nhất, giúp host không
nhầm source-session current với toàn bộ capture còn hiệu lực.

`captureReviewWorkoutHistory` nay trả predicate kết hợp parent request/owner,
identity/session key và SDK lease. Predicate source bị lỗi/disposed thì trả false;
mọi lần đọc buffer/page dùng cùng guard, không phát hành dữ liệu khi không còn
hiệu lực. Không thêm Auth policy hoặc coi predicate local là backend authorization.

**Snapshot/count đã đúng, giữ phép tính cũ:** initial page được lấy một lần và
replay một lần. Không mở initial RPC thứ hai; cursor sau giữ nguyên snapshot ID.
`WorkoutHistoryController` vẫn kiểm đầy đủ owner/scope/request cursor, exact
count/order/dedup/terminal page. Trang đầu chưa được coi là complete chỉ vì capture
thành công. Count/revision đổi, SDK lease thu hồi hoặc gateway báo snapshot expired
ở trang sau đều làm fail cả miền, không partial totals hoặc retry bằng nonce mới.

**Thời điểm đọc đã đúng, không đổi:** observation clock chỉ gọi sau khi page đầu
đã tới và các binding/lease hợp lệ; kiểm lease lại sau callback clock. Timeout
hoặc bị thu hồi trước đó không tạo stamp. `loadedAt` là client observation của
lượt source read, không phải server timestamp, last-modified hoặc bảo đảm DB mới
nhất. Không đổi ngày log hoặc áp timezone máy cho dữ liệu lịch sử.

Không thêm TTL hiển thị hoặc policy tuổi dữ liệu. Expiry cache trong gateway M2
vẫn áp dụng khi xin trang tiếp; nếu source đã hết snapshot thì fail/retry bằng một
lượt chọn mới, không restamp snapshot cũ. Terminal page đã nhận là response của
lượt đọc đó, được dùng một lần theo parent/SDK lease và giữ nguyên observation
stamp. Nó không có nghĩa UI phải tự refresh/clear sau một phút. Host vẫn phải
clear đồng bộ khi session/selection/source bị thu hồi, kể cả giá trị đã hiển thị.

## File sửa và test

- `lib/features/progress_review/data/workout_review_capture.dart`: predicate
  current kết hợp/fail closed, dùng chung cho capture và buffered reads.
- `test/features/progress_review/workout_review_capture_test.dart`: thêm 9 ca:
  parent bị thu hồi; SDK trước/sau capture; source disposed; thu hồi trong clock;
  trang hai đổi count/revision/session hoặc expired. Bộ trực tiếp tăng 19 → 28.
- Tài liệu review này và dẫn chiếu trong gói tích hợp; không thêm framework audit,
  không tạo mock nguồn mới. Expected JSON R01–R06 và D1/D2/D4/D5/D3 giữ nguyên.

## Chốt gói tích hợp

Bridge local có thể bàn giao cho một người ghép app; **chưa** là dữ liệu thật hoặc
nghiệm thu M4. Dùng bản đồ field/hàm trong
[M4_PHASE_TO_SOURCE_MAP_20261211.md](M4_PHASE_TO_SOURCE_MAP_20261211.md) và recipe
ghép/case Android trong [M4_INTEGRATION_HANDOFF_20261211.md](M4_INTEGRATION_HANDOFF_20261211.md).
Không dựng lại screen hoặc adapter đã có; copy chọn lọc code dirty/untracked
đúng workspace đã review, không chỉ lấy HEAD và không chép đè cả lib.

1. Người tích hợp sở hữu route/provider/entrypoint và host session. Cấp đúng
   verified identity từ `workoutSdkSessionSourceProvider`, gateway từ
   `workoutReadGatewayProvider`, SDK lease `source.capture(identity)` còn current.
   Gọi `captureReviewWorkoutHistory` trong `ReviewModulePorts.workoutHistory`.
   Giữ gateway/provider sống đến hết lượt đọc, parent lease gắn current request
   và epoch; callback SDK phải là lease thật, không `() => true` như fixture.
2. Trước mọi đổi user/phase/range/session hoặc revoke source, `review.clear()`
   đồng bộ; không chờ response và không chỉ theo dõi request đang pending. Dispose
   controller/nguồn theo lifecycle. Future timeout không hủy vật lý I/O của SDK;
   host/port vẫn quản lý tài nguyên hoặc cleanup kết quả acquisition về muộn.
3. M1 còn thiếu public receipt count/revision/observation của cùng snapshot ngày;
   M3 cần snapshot + current projection của cùng state/scope và read witness.
   Không dùng metadata tự tạo hoặc fixture để làm các miền đó có vẻ ready.
4. Bước Android nhỏ nhất: cùng APK/phiên đã được phép, lấy phase thật từ M3,
   nối Workout qua bridge và route Review, để M1/M3 unavailable nếu chưa đủ
   output. So sessions/working sets/PR/volume với màn Workout cùng range; đổi
   phase/A→B phải xóa giá trị cũ và loại late callbacks. Không cấp quyền runtime
   mới qua tài liệu này. Ảnh dùng đường private SDK session hiện hành do M3 bàn giao.
5. Sau khi đủ bridge thật, đối chiếu đủ sáu kịch bản R01–R06 trên cùng APK với
   màn nguồn, ghi build/source hashes và actual. D3 vẫn tạm chưa tính adherence.
   Chỉ lúc đó mới đề nghị owner nghiệm thu M4.

## Kiểm tra lượt review

| Lệnh thực sự chạy | Kết quả | Log local |
|---|---|---|
| `flutter test --no-pub test/features/progress_review/workout_review_capture_test.dart --reporter expanded` | 28 PASS | M4_WORKOUT_CAPTURE_REVIEW_DIRECT_20261211.log |
| `flutter test --no-pub test/features/progress_review --reporter expanded` | 129 PASS: 114 unit + 15 widget | M4_WORKOUT_CAPTURE_REVIEW_FOCUSED_20261211.log |
| `dart format --set-exit-if-changed .` | 233 files / 0 changed | M4_WORKOUT_CAPTURE_REVIEW_FORMAT_20261211.log |
| `flutter analyze --no-pub` | No issues | M4_WORKOUT_CAPTURE_REVIEW_ANALYZE_20261211.log |
| `flutter test --no-pub --reporter expanded` | 1009 PASS / 19 SKIP / 1 FAIL | M4_WORKOUT_CAPTURE_REVIEW_FULL_TEST_20261211.log |
| Chạy riêng `binding budget covers sequential preference and calendar reads` | 1 PASS, không sửa source/test | M4_WORKOUT_CAPTURE_REVIEW_BASELINE_RETRY_20261211.log |
| `flutter test --no-pub --concurrency=2 --reporter expanded` | **1010 PASS / 19 SKIP** | M4_WORKOUT_CAPTURE_REVIEW_FULL_RETRY_C2_20261211.log |
| `flutter build web --no-pub` | Built build/web; Wasm dry run pass | M4_WORKOUT_CAPTURE_REVIEW_WEB_BUILD_20261211.log |

Lần full mặc định có một lỗi tại test Workout sẵn có dùng request budget 200ms,
`supabase_workout_host_context_loader_test.dart`. Source/test đó không đổi; chạy
riêng đạt rồi chạy lại toàn bộ với concurrency=2 đạt. Đây là dấu hiệu nhạy tải/
timing, không đủ để gán nguyên nhân chắc chắn hoặc tuyên bố sửa test đó. Giữ log
FAIL và các retry, không xóa/skip test, không sửa module ngoài M4 để lấy PASS.

19 SKIP giữ nguyên (hai live runtime opt-in disabled trong process test, 17 ca
cần SQL fixture không chạy). Web còn cảnh báo font CupertinoIcons cũ; không sửa
dependency. Full suite chỉ của checkout M4, không phải test toàn M3. Web build
entrypoint chính chưa mount Review; không phải visual/native/data acceptance.

Log mới dùng `M4_WORKOUT_CAPTURE_REVIEW_*_20261211`, giữ nguyên các log/receipt
của lát trước. Tất cả dữ liệu test vẫn synthetic/local double; không gọi dữ liệu
thật, app thật hoặc emulator. Kiểm hash nguồn M1/M2 và pins v00 vẫn khớp; không
có diff app/router/native/dependency. Không thao tác ghi tại checkout M3.

Hash hai file code/test chốt cho người tích hợp (không đổi API hàm capture):

| File | SHA-256 |
|---|---|
| lib/features/progress_review/data/workout_review_capture.dart | 629b0d3f5006db567d25e2ff990aedb53e905505ecf92b7f5ca140d724829e7a |
| test/features/progress_review/workout_review_capture_test.dart | 309ff948d09cf77a65602fdc35658c5ef4f651f544e3d189b1c465591ea45708 |
