# M4 — bridge phiên/phase local, 11/12/2026

Checkpoint tạo bridge được giữ làm lịch sử. Review mới đã sửa thu hồi phiên
khi SDK false/throw; API/hành vi hiện hành, hash và kết quả mới nhất ở
[M4_SESSION_PHASE_REVIEW_20261211.md](M4_SESSION_PHASE_REVIEW_20261211.md).
Các số 24/153/1034 và hash bên dưới là receipt trước lần review này.

Phạm vi: chuẩn bị seam ghép trong workspace M4, bằng fixture/module doubles.
Không sửa M3, module M1/M2, route/provider/entrypoint/dependency hay các tài liệu
điều hành chung. Không Auth/DEV/SQL/Storage, tài khoản, emulator, commit/push.
Không có thay đổi công thức: contract v03, D1/D2/D4/D5 đã duyệt; D3 vẫn null.
Đây chưa phải tích hợp dữ liệu thật hay nghiệm thu M4.

Workspace: `C:/Users/naru miner/.codex/worktrees/noura-m4-review-20261210/noura`;
branch `feat/m4-review-20261210`; HEAD `baa327057527ba9c3648e0a270e02e3f05b132f7`.
Code M4 còn untracked; chỉ lấy HEAD sẽ thiếu code. Giữ nguyên dirty/untracked,
không chép đè cả cây nguồn hoặc reset/stash. Receipt Workout trước đó vẫn ở
[M4_WORKOUT_CAPTURE_REVIEW_20261211.md](M4_WORKOUT_CAPTURE_REVIEW_20261211.md).

## File bàn giao của lát này

- Thêm `lib/features/progress_review/application/review_session_phase_bridge.dart`:
  `ReviewSessionPhaseBridge`, host session hint và hai loại ticket opaque.
- Sửa `lib/features/progress_review/application/review_controller.dart`:
  thêm getter read-only `currentRequest` để lease khớp đúng đối tượng request,
  không chỉ cùng owner/selection. Logic tính số liệu và ba miền không đổi.
- Thêm `test/features/progress_review/review_session_phase_bridge_test.dart`:
  23 unit + 1 widget; sáu fixture đi qua bridge → ModuleReviewSource và đối
  chiếu đầy đủ expected cũ. Phase thứ hai chỉ biến đổi bản sao trong bộ nhớ,
  không sửa JSON gốc.
- Thêm tài liệu này; cập nhật mục phiên/phase và link checkpoint trong
  `M4_INTEGRATION_HANDOFF_20261211.md`. Log mới có prefix `M4_SESSION_PHASE_`.

## Hành vi và giới hạn API

- `beginSessionChange()` xóa ngay selection/số liệu đã render, thu hồi lease
  và ticket cũ, khóa reads trước khi host chờ profile/nguồn xác minh.
  `completeSessionChange(ticket, sessionOrNull)` chỉ nhận ticket mới nhất,
  một lần. Phiên null là signout; false là kết quả cũ hoặc không đủ eligibility.
- `bindSession(sessionOrNull)` là tiện ích cho phiên đã xác minh sẵn. Mọi lần
  gọi đều tạo epoch mới, kể cả A→A cùng đối tượng. A→B→A không phục hồi lease A cũ.
- `beginPhaseChange()` thu hồi reads và xóa dữ liệu trước khi host chờ phase.
  `completePhaseChange(ticket, selection)` chỉ chạy khi ticket/phiên còn đúng,
  owner khớp và selection đã được host/M3 xác nhận. Ticket single-use.
  Đổi range/ngày so sánh/photo IDs/refresh cũng phải đi qua lượt chọn mới.
- `cancelPhaseChange(ticket)` xử lý phase load thất bại hoặc selection không
  hợp lệ; ticket cũ trả false, không xóa phase mới. Không dùng `invalidate()`
  vô điều kiện trong catch của một future phase cũ.
- `capture(request)` dùng cho `ReviewModulePorts.capture`, gắn đúng request,
  selection đã duyệt, owner, epoch và callback eligibility hiện hành. Callback
  false hoặc throw thì lease thất bại. Callback reentrant đổi phiên cũng không
  thể cài lại kết quả cũ.
- `invalidate()` dùng cho sự kiện thu hồi source/snapshot/phase đang hiển thị:
  xóa dữ liệu và thu hồi tất cả lease, giữ session hint để có thể chọn lại sau
  khi eligibility còn đúng. Không tự tải lại hoặc suy đoán thời hạn snapshot.
- `dispose()` thu hồi ticket/lease, xóa dữ liệu, không dispose controller.
  Host phải dispose bridge trước controller và dừng listener/nguồn của mình.
- `select(selection)` tiện ích cho selection đã xác minh sẵn. Future bool true
  chỉ nói selection còn hiện hành; vẫn có thể có miền unavailable/empty.
  Không suy ra cả ba miền ready, atomic cross-domain hay nghiệm thu.

Session hint và ticket không phải Auth authority. Host phải dùng lease thực
của SDK/nguồn; không dùng owner string, UI choice hoặc callback `() => true`
để xác minh người dùng. Fixture dùng callback true chỉ trong test local.
Bridge không poll hoặc tự subscribe: callback current chặn reads; để xóa dữ
liệu đã render khi nguồn bị thu hồi, host vẫn phải chuyển sự kiện vào bridge
ngay. Timeout không hủy vật lý I/O; host/port vẫn cleanup acquisition về muộn.

## Những chỗ người tích hợp cần nối

1. **Khởi tạo/lifecycle, chưa làm trong lát này.** Host sở hữu một
   `ReviewController(ModuleReviewSource(ports: ports, maxNutritionDays: ...))`
   và một `ReviewSessionPhaseBridge(review)`. Constructor không đọc dữ liệu.
   Implementation ports chuyển `capture(request) => bridge.capture(request)`;
   cả M1/M2/M3 giữ nguyên parent lease và kiểm lại sau các await.

2. **Sự kiện phiên.** Ngay khi raw auth/session thay đổi (kể cả replacement A→A),
   gọi `beginSessionChange` trước await. Sau bước profile/SDK hiện hành đã được
   xác minh, gọi `completeSessionChange` với chính ticket đó và
   `ReviewHostSession(ownerId: verifiedOwner, isCurrent: verifiedLeasePredicate)`.
   Profile cũ về muộn bị từ chối, không được bindSession từ callback cũ.
   Khi signout, hoàn tất với null; nếu xác minh thất bại, giữ màn đã clear/khóa
   hoặc hoàn tất ticket với null. Lease nguồn phải gắn đúng thế hệ phiên, không
   tự hợp lệ lại khi cùng owner đăng nhập lần sau.

3. **Sự kiện chọn phase/range/mốc/ảnh.** Gọi `beginPhaseChange` trước khi chờ
   `ProgressController.selectPhase(id, version)` hoặc lượt chuẩn bị projection.
   Chỉ khi M3 xác nhận thành công và scope còn đúng, lấy phase còn live từ
   state.snapshot: owner/id/version/range; xác nhận hai ngày và photo IDs explicit
   trong range. Dùng `compareDates` theo API M3 nếu cần để projection và selection
   trùng nhau. Tạo `ReviewSelection`, gọi `completePhaseChange(ticket, selection)`.
   Khi false/exception/invalid selection, gọi `cancelPhaseChange(ticket)`; callback
   cũ không được tự chọn hoặc clear selection mới. Ticket không tự xác minh
   version/snapshot M3 đang sống; host và ports phải cung cấp witness thật.

4. **Màn hiện có.** Widget local vẫn nhận controller và choices. Nút choices
   hiện tại gọi thẳng `controller.select` phục vụ mock. Khi ghép bằng picker M3
   của host, truyền `choices: const {}` và cho picker đi qua bridge. Nếu cần giữ
   choices trong UI ghép thì người tích hợp phải đổi dispatch sang bridge sau
   bước xác minh phase; không mount nguyên mock choices vào luồng dữ liệu thật.
   Lát này không đổi widget, không thêm picker, route hay provider.

5. **Nguồn module còn chờ.** M2 đã có `captureReviewWorkoutHistory` nhận gateway,
   identity và SDK lease thực, metadata snapshot/count/observation từ response;
   không đọc first page lần hai. M1 vẫn thiếu public count/revision/read-time
   receipt của cùng snapshot ngày. M3 vẫn cần typed snapshot + projection cùng
   state/scope và read witness/completeness thật. Không tự tạo metadata để các
   miền thiếu bridge hiện ready. Khi source/phase/version bị thu hồi hoặc thay
   đổi, chuyển event current vào `invalidate()` đồng bộ, rồi xác nhận lại scope.
   Ảnh private đi theo SDK session hiện hành M3 đã bàn giao; M4 không tải ảnh.

6. **Tích hợp và nghiệm thu còn chờ.** Người tích hợp duy nhất nối route/provider,
   session lifecycle và các ports thật trong checkout tích hợp được phép; kiểm
   sáu kịch bản trên cùng APK/phiên với màn nguồn, gồm đổi phase và A→B→A khi
   đọc chậm, ghi build/source pin/actual. Không dùng PASS local hoặc web build
   entrypoint chưa mount Review làm bằng chứng nghiệm thu Android/M4.

## Kiểm thử và kiểm nguồn

Đã kiểm: ready → phase mới clear đồng bộ; ticket phase cũ/duplicate/cancel;
range phase mới; A→B→A với kết quả cũ thành công và lỗi ở cả ba miền; A→A;
profile cũ về muộn; null/invalid/throwing/reentrant session; sai owner; sai request;
source invalidate/dispose khi ready hoặc pending; widget bỏ tổng cũ; R01–R06
qua module adapter khớp tất cả expected v00 (adherence vẫn null).

10/10 source pin v00 khớp, gồm fixture JSON giữ SHA-256
`5ffe52cd0f3bffa0b2b6ee390fef5e49ab6bc553f777063ca61f2520aafcf30e`.
Các file dùng lại M1/M2/M3 trong M4 không sửa; checkout M3 không có thao tác ghi.
8/8 owning-source M1/M2 khớp manifest adapter review v02; hai file Workout
capture/test giữ nguyên hash của checkpoint trước. Chi tiết pin/owning-source
ở `M4_SESSION_PHASE_SOURCE_CHECK_20261211.log`. Không có diff tracked trong
app/core/main, pubspec/lock hoặc android/ios/web; các dirty docs chung đã có
trước lát này vẫn giữ nguyên.

Hash code/test để đối chiếu khi ghép (không lấy HEAD làm bản sao đầy đủ):

| File | SHA-256 |
|---|---|
| application/review_controller.dart | 287d56c254fbd17eb044fbb1253028f2649915e8883016b148090efde1f6a3c7 |
| application/review_session_phase_bridge.dart | 4b6491a09c91f1c07048582914e392d31a5c84a1ec8afe910b5059b04fd3f876 |
| review_session_phase_bridge_test.dart | 30129211a37f5e60d9da726b3d507f174680acfcfbfc4f10a54e5b8858e3d51f |

Hai đường dẫn application nằm dưới `lib/features/progress_review/`; test nằm
dưới `test/features/progress_review/`.

| Lệnh thực sự chạy | Kết quả | Log trong docs/m4 |
|---|---|---|
| `flutter test --no-pub test/features/progress_review/review_session_phase_bridge_test.dart --reporter expanded` | 24 PASS: 23 unit + 1 widget | M4_SESSION_PHASE_DIRECT_20261211.log |
| `flutter test --no-pub test/features/progress_review --reporter expanded` | 153 PASS: 137 unit + 16 widget | M4_SESSION_PHASE_FOCUSED_20261211.log |
| `dart format --set-exit-if-changed .` | 235 files / 0 changed | M4_SESSION_PHASE_FORMAT_20261211.log |
| `flutter analyze --no-pub` | No issues | M4_SESSION_PHASE_ANALYZE_20261211.log |
| `flutter test --no-pub --concurrency=2 --reporter expanded` | 1034 PASS / 19 SKIP, 0 FAIL | M4_SESSION_PHASE_FULL_20261211.log |
| `flutter build web --no-pub` | Built build/web; Wasm dry run pass | M4_SESSION_PHASE_WEB_20261211.log |

Hai live runtime opt-in được disabled trong process full-test; 19 SKIP gồm hai
live opt-in và 17 ca cần SQL fixture. Không bật service hoặc gọi dữ liệu thật.
Full-test dùng concurrency=2 để hạn chế tải theo finding timing của checkpoint
trước; không sửa/xóa/skip thêm test để lấy PASS.

Web còn cảnh báo font CupertinoIcons đã có từ checkpoint trước; không sửa
dependency. Build entrypoint chính chưa mount Review không chứng minh UI native,
nguồn thật hoặc nghiệm thu M4. Không mở app/emulator hoặc kiểm visual thực trong
lát này. Đây là tự kiểm local trong cùng chat, không phải reviewer độc lập.
