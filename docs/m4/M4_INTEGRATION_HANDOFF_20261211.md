# M4 — gói ghép sau rà soát witness capture M3 ngày 11/12/2026

> Cập nhật ngày 12/12 tại [bàn giao tích hợp app](M4_APP_INTEGRATION_20261212.md).
> Phần dưới ghi nhận mốc 11/12 trước khi owner cho phép nối app trong M4.

Checkpoint mới nhất: sửa freeze map cấp ngoài, test count/snapshot/scope/lease:
[M4_WITNESS_CAPTURE_REVIEW_20261211.md](M4_WITNESS_CAPTURE_REVIEW_20261211.md).
Chỉ local/mock; source hook M3 và app/data integration vẫn chưa nối.

Recipe tạo capture, contract nguồn và hook còn chờ:
[M4_WITNESS_CAPTURE_HANDOFF_20261211.md](M4_WITNESS_CAPTURE_HANDOFF_20261211.md).
Chỉ fixture/mock; chưa nối M3, route/provider/gateway hoặc đọc dữ liệu thật.

Checkpoint review adapter trước đó:
[M4_COMPLETENESS_ADAPTER_REVIEW_20261211.md](M4_COMPLETENESS_ADAPTER_REVIEW_20261211.md).
Chỉ fixture/mock; chưa nối route/provider/gateway hoặc đọc dữ liệu thật.

Checkpoint producer và forwarding gateway:
[M4_RECEIPT_PRODUCER_REVIEW_20261211.md](M4_RECEIPT_PRODUCER_REVIEW_20261211.md).
Chỉ local/mock; chưa nối route/provider/delegate SDK hoặc đọc dữ liệu thật.

Checkpoint factory M3 và recipe bọc projection hiện có:
[M4_PROGRESS_CAPTURE_REVIEW_20261211.md](M4_PROGRESS_CAPTURE_REVIEW_20261211.md).
Chỉ fixture/local, chưa nối app hoặc gọi nguồn thật.

Checkpoint phiên/phase và trình tự nối raw session events, ticket, lease:
[M4_SESSION_PHASE_REVIEW_20261211.md](M4_SESSION_PHASE_REVIEW_20261211.md).
Chỉ chuẩn bị local; chưa nối host/router/provider hoặc nguồn thật.

Đã review bridge và chốt phần code local: xem
[M4_WORKOUT_CAPTURE_REVIEW_20261211.md](M4_WORKOUT_CAPTURE_REVIEW_20261211.md)
cho sửa predicate current, kiểm snapshot/count/observation và kết quả lát Workout trước.
Các kết quả 19/120/1001 bên dưới giữ làm lịch sử của lát tạo bridge.

## Checkpoint đã xác minh và việc đã làm

Workspace đúng Git root `C:/Users/naru miner/.codex/worktrees/noura-m4-review-20261210/noura`,
branch `feat/m4-review-20261210`, HEAD `baa327057527ba9c3648e0a270e02e3f05b132f7`.
14 file code/test lúc tiếp nhận khớp manifest adapter review v02. Không có
checkpoint M4 mới hơn trước lát này. Mã mới còn untracked; copy HEAD sẽ thiếu.
Giữ nguyên mọi thay đổi trước đó, không reset/stash/commit/push/merge.

Đã đọc gói bàn giao 00–03/SOURCE_INDEX và tài liệu M4 được chỉ định. Bản đồ đầy
đủ **file/hàm → field có/thiếu → người nối** cùng một lượt chọn phase ở
[M4_PHASE_TO_SOURCE_MAP_20261211.md](M4_PHASE_TO_SOURCE_MAP_20261211.md).

M1 chưa public revision/read-time/count witness nên không thể nhận “đọc đủ”
trung thực qua public reader hiện có chỉ bằng sửa M4. Không tự tạo revision hoặc
gán thời gian hiện tại cho một snapshot ngày đã đọc trước. Chuyển sang lát M2 có
thể hoàn thành độc lập, không thêm tầng mock/controller hoặc công thức nghiệp vụ.

### File mới/sửa của lát này

- **Thêm** `lib/features/progress_review/data/workout_review_capture.dart`:
  `captureReviewWorkoutHistory(...)` nhận đúng `WorkoutHistoryGateway` + identity
  + parent/session lease từ host. Đọc page đầu, capture snapshot ID/count thật
  của response, buffer và replay page đó **một lần** cho ModuleReviewSource.
  Những trang tiếp dùng cùng snapshot ID; không gọi lại initial RPC để tạo nonce
  hoặc snapshot mới. Existing history reader vẫn kiểm đủ count/order/dedup/pages.
- Clock được ghi sau khi page đầu **đã tới** và lease còn current. `loadedAt`
  là thời điểm client quan sát lượt đọc đó, không phải server time, last-modified
  hay bảo đảm DB vẫn chưa đổi. Không bịa server metadata; snapshot ID/count lấy
  nguyên từ response. Timestamp injected trong test là clock của fixture.
- **Sửa** `lib/features/progress_review/presentation/progress_review_page.dart`
  và assertion `progress_review_page_test.dart`: không có ngày log thì hiện
  “Chưa có dữ liệu để tính trung bình”. Số liệu/coverage/mean/D1/D2/D4/D5 không đổi,
  D3 vẫn tạm chưa tính adherence; JSON R01–R06 không sửa.
- **Thêm** `test/features/progress_review/workout_review_capture_test.dart`:
  test trực tiếp capture → gateway → reader → Summary; có widget test ngay trên
  màn hiện có khi Nutrition unavailable mà Workout đọc thành công.
- Chỉ thêm/sửa các đường dẫn feature/test/docs/m4 trong M4. Không sửa các docs
  điều hành chung, module M1/M2, M3, route/provider/entrypoint hoặc dependency.

### Người dùng xem được gì ở checkpoint này?

Trong screen/widget độc lập có thể xem cùng phase/range: coverage Nutrition,
trung bình trên ngày có log; sessions, PR, working sets và volume từ gateway
Workout qua bridge mới; exact metric delta và photo metadata nếu nguồn module
đọc được. Miền lỗi/thiếu báo riêng, không dùng 0 thay cho chưa tải được.

**Ở lượt này, dữ liệu được chạy đều là fixture qua interface module.** Không
mở app thật, emulator, đăng nhập tài khoản hay gọi nguồn thật; chưa có route
Review chung. Test page chỉ xác nhận widget local, không phải demo trên Android
hoặc ảnh private thực. Banner mock hiện có vẫn giữ nguyên, không che nguồn fixture.

## Chỉ dẫn ghép cụ thể cho một người tích hợp

Không chép đè thư mục lib giữa workspace. Chọn đúng file M4 đã review và giữ
nguồn dirty/untracked theo checkpoint; không tạo checkout từ HEAD rồi coi đủ mã.

1. **Session/request và phase**
   - Host sở hữu `ReviewController(ModuleReviewSource(...))`, bridge phiên/phase
     mới và implementation `ReviewModulePorts`; `capture(request)` chuyển sang
     `bridge.capture(request)`, giữ parent lease cho cả ba miền.
   - Khi raw auth/session đổi, gọi `beginSessionChange()` đồng bộ trước await,
     xác minh profile/SDK rồi `completeSessionChange(ticket, verifiedSession)`.
     Bắt đầu đổi phase/range gọi `beginPhaseChange()` trước await; thất bại gọi
     `cancelPhaseChange(ticket)`. Source revoke gọi `invalidate()` ngay.
     A→A cũng thay epoch; ticket cũ không được bind/clear lựa chọn mới.
     Khi phát hiện SDK false/throw, bridge tự bỏ binding, clear và thu hồi epoch;
     callback true trở lại không phục hồi lease/ticket. Host phải xác minh và
     bind phiên mới, không chỉ retry select phase.
   - Sau `ProgressController.selectPhase(id,version)` trả true, lấy phase còn
     live trong `controller.state.snapshot.phases`, đúng version/range/owner.
     Chọn hai ngày explicit và photo IDs; gọi `compareDates` nếu khác ngày để
     projection M3 đúng selection. Tạo ReviewSelection và gọi
     `bridge.completePhaseChange(ticket, selection)`; không gọi raw review.select.
   - Picker host đi qua bridge; truyền `choices: const {}` cho screen mock hiện
     tại. Dispose bridge trước controller. Xem checkpoint mới nhất để ghép đúng
     lifetime/lease và giới hạn true/false của các API.

2. **Workout — bridge M4 đã có, không cần tự tạo metadata**
   - Lấy gateway từ `workoutReadGatewayProvider`, SDK source từ
     `workoutSdkSessionSourceProvider` và chính `source.identity` hiện hành;
     capture SDK lease bằng `source.capture(identity)` theo host contract.
     Giữ provider/gateway sống trong toàn bộ lượt đọc, không tạo SDK client mới.
   - Trong `ReviewModulePorts.workoutHistory(parent)`, gọi:

     ```dart
     return captureReviewWorkoutHistory(
       lease: parent,
       gateway: existingWorkoutGateway,
       identity: currentWorkoutIdentity,
       isCurrent: () => currentWorkoutSdkLease.isCurrent,
     );
     ```

   - Không tự gọi page đầu một lần nữa sau factory này. Không tái dùng capture
     cho refresh/request khác. Bridge yêu cầu first-page limit 50 khớp reader
     hiện có; reader/gateway giới hạn/expiry cũ vẫn giữ, oversized/incomplete
     thành unavailable. Host vẫn chịu lifecycle và cleanup của I/O về muộn.
   - `expectedSnapshotId` lấy từ gateway response; loaded-at là observation mới
     sau response, không stamp lại một capture cũ. Không nâng API/SDK hoặc gate.

3. **Nutrition — cần người phụ trách M1/người tích hợp cấp thêm output**
   - Giữ `SupabaseNutritionDiarySource`/`NutritionDiaryReader.readDay` và saved
     totals. Public `NutritionDiaryPage(rows,isComplete)` chưa có immutable
     revision/count/time receipt; exact HTTP count đang private bên source.
   - Cần expose receipt của **cùng snapshot ngày**: owner/date/exact count/
     revision/observed-at cùng session-generation/current predicate. Source mới
     từng ngày, cùng NutritionDiarySession cho toàn range. Thay đổi owning module
     do người tích hợp/M1 làm ở workspace được phân công, không phải chat M4 này.
   - Khi chưa có output đó: `nutritionDay` báo unavailable, không total 0 giả,
     không revision/time placeholder. Sửa xong nối vào adapter ngày M4 đã có.

4. **Progress/ảnh — M3 và người tích hợp**
   - Lấy `progressControllerProvider`/current scope do host M3 đang giữ. Capture
     `ProgressReviewProjection.capture(controller,currentScope)` và typed
     `controller.state.snapshot` đúng cùng state. Cấp parent lease, readProjection,
     completeness witness/loaded-at thực từ read/host; trước/sau đều kiểm current.
   - Consumer factory M4 đã có: `captureReviewProgressProjection<State,Scope>`
     trong `data/progress_review_capture.dart`. Bọc projection hiện có bằng
     `ReviewProgressProjectionBinding`, cấp `ReviewProgressReadReceipt` đúng
     snapshot/scope từ read đã xác minh. Xem checkpoint mới nhất cho recipe.
     Current/getter callbacks chỉ quan sát nguồn; không gọi lại cùng capture
     trong callback. Nested validation/read bị thu hồi, không retry capture cũ.
   - Projection hiện không public complete/read-time witness; không gán `true`
     hoặc DateTime.now cho state cũ để lấp chỗ thiếu. Producer M4 đã có:
     `ReviewProgressReceiptProducer`, wrapper giữ nguyên result và lookup exact
     snapshot/scope. Adapter M4 `adaptReviewProgressCompleteness` đã có, kiểm
     source witness và dùng chung requireCompleteRead với producer. Capture local
     `captureReviewProgressReadBoundary` đã có cho verified full-read v1: đóng
     băng source snapshot, đếm từng source array, gọi decoder M3 được truyền vào
     một lần và bind exact result sau context/cleanup. Còn chờ người tích hợp mở
     internal hook cho envelope/expected nonce/SDK read lease và xác minh contract
     full-read thực đang deploy, rồi bọc gateway/nối factory. Public result hiện
     tại không đủ; Progress unavailable khi chưa có chứng cứ. Xem checkpoint mới
     nhất trước khi nối; không dựng envelope/nonce từ UI hoặc typed snapshot.
   - Dùng AC-P3 M3 hiện hành: Flutter + Supabase Free SDK user session/private
     Storage, không legacy signed URL/server worker. M4 không download ảnh trực
     tiếp, không thêm ảnh riêng vào fixture; integrator dùng path M3 đã bàn giao,
     withdraw ảnh delete_pending/session revoked ngay khỏi Review.

5. **Route/provider/entrypoint — một người tích hợp sở hữu**
   - Gắn `ProgressReviewPage(controller: review, choices: const {})` vào luồng
     app chung sau khi có phân công; picker host đi qua bridge phiên/phase. Nếu
     giữ choices trong UI thì đổi dispatch qua bridge sau xác minh; không
     đưa alias/fixtures A/B vào runtime. Chỉ bỏ/đổi mock banner khi source thật
     đã được nối và xác định rõ trạng thái từng miền.
   - Không sửa gate DEV/SDK/write/media để mở màn Review. Reuse đúng cấu hình/
     APK và quyền runtime đã được owner cấp riêng cho người tích hợp/M3.

## Bước nhỏ nhất để thấy Review thật và ca Android đầu tiên

Trong **workspace tích hợp** được phân công, nối cùng phiên + phase đang chọn
và chỉ `workoutHistory` trước bằng bridge trên, thêm route Review. M1/M3 chưa có
read witness thì hiển thị unavailable, không thay bằng fixture. Chạy trên exact
APK được phép, ghi SHA và source provenance. Đây là một lát Review thật từng
miền, chưa phải nghiệm thu M4; không đợi ảnh xong mới xem được Workout.

Ca đầu: owner A đã đăng nhập, phase có range thật bao gồm một buổi completed
đã kiểm ở màn Workout (hoặc fixture vàng được quyền tạo). Mở Workout history
cùng range → ghi sessions/working sets/PR/volume → mở Review từ phase đó, kiểm
đúng các số và snapshot nhất quán. Dữ liệu ngày/miền chưa ghi nói “chưa ghi”;
lỗi nguồn nói unavailable. Đổi phase hoặc A→B thì dữ liệu A biến mất ngay, kể cả
response A trả muộn. Không yêu cầu tạo/xóa dữ liệu mới ngoài scope runtime.

Sau đó nối Nutrition witness và Progress/media host: so cùng APK trong đủ
R01–R06 (đủ ba miền/hai ảnh, Nutrition thiếu, Workout thiếu, mốc/ảnh thiếu, biên
ngày + ngoài khoảng, đổi A/B). Đối chiếu màn nguồn và tổng hợp, native permission/
restart/source/APK receipts theo scope. Chỉ lúc đó đề nghị owner nghiệm thu M4.

## Kiểm tra lượt này

| Lệnh thực sự chạy trong M4 | Kết quả (exit 0) | Log local |
|---|---|---|
| `flutter test --no-pub test/features/progress_review/workout_review_capture_test.dart --reporter expanded` | 19 PASS trực tiếp | M4_WORKOUT_CAPTURE_DIRECT_20261211.log |
| `flutter test --no-pub test/features/progress_review --reporter expanded` | 120 PASS: 105 unit + 15 widget | M4_WORKOUT_CAPTURE_FOCUSED_20261211.log |
| `dart format --set-exit-if-changed .` | 233 files / 0 changed | M4_WORKOUT_CAPTURE_FORMAT_20261211.log |
| `flutter analyze --no-pub` | No issues | M4_WORKOUT_CAPTURE_ANALYZE_20261211.log |
| `flutter test --no-pub --reporter expanded` | 1001 PASS / 19 SKIP | M4_WORKOUT_CAPTURE_FULL_TEST_20261211.log |
| `flutter build web --no-pub` | Built build/web; Wasm dry run pass | M4_WORKOUT_CAPTURE_WEB_BUILD_20261211.log |

Hai live runtime opt-in đặt disabled trong process full test; 17 ca cần SQL
fixture giữ skip. Không xóa/vô hiệu hóa test để lấy pass. Web còn cảnh báo font
CupertinoIcons cũ của entrypoint chính, không phải lỗi build. Web không mount
Review; không có native/visual/media acceptance trong lượt này. Trước khi chạy
checks đã quan sát không có process Dart build M3 mang đường dẫn checkout M3;
không dùng emulator hoặc công cụ Android.

Kiểm hash: chỉ hai file cũ UI/test thay nhãn empty-state; 12/14 file code/test
checkpoint còn lại và cả 10 pinned source copies giữ nguyên. Tất cả tám nguồn
M1/M2 được ghi ở checkpoint v02 vẫn cùng byte, không sửa dependency/main app.
Giữ nguyên tất cả receipt/manifest/JSON fixture cũ; không tạo framework audit mới.
Đây là gói ghép và danh sách nguồn cần nối, không phải thêm một tầng mock.
