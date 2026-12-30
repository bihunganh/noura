# M4 — rà soát bridge phiên/phase, 11/12/2026

Trạng thái: đã sửa và kiểm local; chưa nối route/provider hoặc nguồn thật, chưa
nghiệm thu M4. Đây là tự rà soát trong cùng chat, không phải review độc lập.
Contract `noura-review-local-v03` không đổi; D1/D2/D4/D5 đã duyệt, D3 vẫn null.

Workspace: `C:/Users/naru miner/.codex/worktrees/noura-m4-review-20261210/noura`,
branch `feat/m4-review-20261210`, HEAD `baa327057527ba9c3648e0a270e02e3f05b132f7`.
Không reset/stash/commit/push, không ghi đè dirty/untracked. Source M4 vẫn chưa
nằm đủ trong HEAD; người ghép phải lấy file workspace theo hash bên dưới.
Receipt tạo bridge 24/153/1034 trước lượt này giữ nguyên tại
[M4_SESSION_PHASE_HANDOFF_20261211.md](M4_SESSION_PHASE_HANDOFF_20261211.md).

## Finding và sửa lỗi

| Finding | Trước sửa | Sau sửa và bằng chứng |
|---|---|---|
| SP-01 — phát hiện SDK false/throw nhưng vẫn giữ số liệu | `capture(...).isCurrent` chỉ trả false; request và giá trị ready còn trên controller | `_sessionCurrent` bỏ session hint, thay epoch, thu hồi toàn bộ ticket/lease và clear đồng bộ khi phát hiện phiên hiện hành không còn hợp lệ. Hai test tái hiện trước sửa FAIL vì currentRequest không null; sau sửa PASS. |
| SP-02 — binding cũ có thể dùng lại sau false → true | Phase ticket bị từ chối khi SDK false vẫn được nhận lại nếu callback trở về true; lease cũ cũng không có trạng thái thu hồi vĩnh viễn ở bridge | Epoch/session bị thu hồi khi phát hiện false/throw. Callback true trở lại không đủ: host cần xác minh và bind phiên mới. Test phase trước sửa FAIL (actual true, expected false); test mới giữ lease cũ bị từ chối cả sau fresh bind. |
| SP-03 — phiên hết hiệu lực lúc hoàn tất domain cuối | `completePhaseChange` trả false nhưng dữ liệu đã ready vẫn giữ; ticket đã dùng nên cancel không thể clear | Kiểm tra session ở cuối lượt chọn đi qua cùng cơ chế thu hồi, xóa cả miền đã ready. Test trước sửa FAIL vì request còn lại; sau sửa PASS. |

Kiểm epoch/session cả trước và sau callback SDK. Nếu callback chen vào đổi
phiên hoặc phase, đường cũ không được clear/thu hồi context mới. Test mới dựng
callback của lease A chuyển sang B rồi false/throw: B vẫn ready/empty theo nguồn
và lease B vẫn hợp lệ. Không cần sửa controller, ModuleReviewSource hay Workout.

Hai log tái hiện trước sửa được giữ riêng, không ghi đè bằng log PASS:

- `M4_SESSION_PHASE_REVIEW_REPRO_SDK_20261211.log`: 1 PASS / 3 FAIL (hai mask
  false/throw, một phase-ticket revival).
- `M4_SESSION_PHASE_REVIEW_REPRO_COMPLETION_20261211.log`: 0 PASS / 1 FAIL
  (session bị thu hồi lúc domain cuối trả về).

Không đặt TTL, công thức nghiệp vụ, quyền Auth hoặc cơ chế tải dữ liệu mới.

## File thay đổi và gói code để ghép

- Sửa `lib/features/progress_review/application/review_session_phase_bridge.dart`:
  thêm kiểm phiên có thu hồi vĩnh viễn theo binding; dùng trong begin phase,
  confirm phase, parent lease và kiểm cuối lượt đọc. Giữ nguyên public API.
- Sửa `test/features/progress_review/review_session_phase_bridge_test.dart`:
  thêm 8 unit regression; hiện 31 unit + 1 widget. Có test qua ModuleReviewSource
  khi một miền đã ready còn Progress pending và parent session hết hiệu lực.
- Thêm tài liệu này; cập nhật pointer/recipe trong hai bàn giao M4. Không sửa
  docs điều hành chung, module M1/M2/M3, UI, route/provider/entrypoint/dependency.
- Log mới dùng `M4_SESSION_PHASE_REVIEW_*_20261211.log`; receipt cũ giữ nguyên.

| File | SHA-256 hiện hành |
|---|---|
| lib/features/progress_review/application/review_session_phase_bridge.dart | 31a42fa0c748dfdf7bf999633055ba1fc77e0bbbff6c19b234dc694656e0c4f8 |
| test/features/progress_review/review_session_phase_bridge_test.dart | 33e99e07bed02e5aec740b13788f8901f3e672e323b1e785881a453666ceb365 |
| lib/features/progress_review/application/review_controller.dart — giữ nguyên getter currentRequest của lát trước | 287d56c254fbd17eb044fbb1253028f2649915e8883016b148090efde1f6a3c7 |

Giữ các file M4 đã bàn giao trước: domain/calc/UI, ModuleReviewSource, Workout
capture và dependencies source đã pin. Không lấy riêng bridge rồi ghép với
controller thiếu currentRequest; không chép đè thư mục lib giữa các checkout.

## Người tích hợp cần nối

1. **Sự kiện phiên đã xác minh.** Host sở hữu controller và bridge. Gọi
   `beginSessionChange()` ngay tại raw session event, trước await profile/SDK;
   hoàn tất với đúng ticket và session đã xác minh, hoặc null khi signout/lỗi.
   SDK predicate phải giữ đúng thế hệ lease, không chỉ so owner string. A→A
   replacement vẫn cần epoch mới. Không bind từ profile callback cũ.
2. **Sau phiên bị phát hiện hết hiệu lực.** Bridge đã clear và bỏ session hint;
   callback SDK trở về true hoặc gọi select phase không mở khóa được. Host cần
   xác minh và bind phiên mới qua session event/ticket; đây không phải refresh
   tự động, retry Auth hay quyền đọc thật.
3. **Phase/range/mốc/ảnh.** `beginPhaseChange()` trước khi chờ M3 chọn phase và
   chuẩn bị projection. Khi M3 xác nhận, kiểm owner/id/version/range cùng các
   ngày/photo ID explicit rồi `completePhaseChange(ticket, selection)`. Khi
   lỗi hoặc selection không hợp lệ, `cancelPhaseChange(ticket)`; ticket cũ
   không được clear phase mới. Không gọi raw controller.select từ picker thật.
4. **Module ports/lifecycle.** `ReviewModulePorts.capture(request)` chuyển sang
   `bridge.capture(request)`; cả ba miền giữ parent lease và kiểm sau await.
   Host vẫn phải chuyển raw session/revoke/phase events ngay để xóa số liệu đã
   render, kể cả khi không còn đọc. Bridge không poll/subscribe; kiểm SDK chỉ
   thu hồi lúc được gọi, không thay listener của host. Source/snapshot revoke
   current dùng `invalidate()`, rồi xác nhận lại selection; dispose bridge trước
   controller. Timeout không hủy vật lý I/O, port/host phải cleanup acquisition.
5. **Nguồn thật/route còn chờ.** M1 thiếu public count/revision/read-time receipt
   của cùng snapshot ngày. M3 cần typed snapshot + projection cùng state/scope,
   read witness và completeness thật. M2 dùng captureReviewWorkoutHistory với
   gateway/identity/SDK lease hiện hành, không đọc first page lần hai. Các đầu
   nối này cùng route/provider chỉ do người tích hợp làm trong phạm vi được phép.
   Widget mock dùng choices rỗng nếu picker host điều khiển; không mount mock
   choices gọi thẳng controller.select vào luồng thật. Ảnh private theo SDK
   session M3 đã bàn giao; M4 không tải ảnh.
6. **Nghiệm thu còn chờ.** Sau khi đủ nguồn thật, so R01–R06 với màn nguồn trên
   cùng APK/phiên, gồm phase đổi nhanh, A→B→A, session hết hiệu lực lúc pending
   và lúc đã ready. Ghi build/source pins/actual. Không dùng mock/local test hoặc
   web entrypoint chưa mount Review làm bằng chứng nghiệm thu Android/M4.

Không có quyết định nghiệp vụ mới cần owner chốt trong lượt sửa này. D3 tiếp
tục hoãn; không tính adherence, score hay dùng mục tiêu hiện tại cho lịch sử.

## Kiểm thử và phạm vi

Đã chạy lại đổi phase/range/ticket cũ/duplicate/cancel, A→B→A late success/error
ở cả ba miền, A→A, async profile cũ, null/false/throw/reentrant eligibility,
exact-request lease, dispose/revoke khi pending và ready, widget xóa số liệu cũ.
Sáu fixture qua bridge → ModuleReviewSource tiếp tục so toàn bộ expected v00,
không thay JSON, mẫu số, PR/volume, metric delta, photo metadata hoặc D3 null.

| Lệnh thực sự chạy | Kết quả | Log trong docs/m4 |
|---|---|---|
| `flutter test --no-pub test/features/progress_review/review_session_phase_bridge_test.dart --reporter expanded` | 32 PASS: 31 unit + 1 widget | M4_SESSION_PHASE_REVIEW_DIRECT_20261211.log |
| `flutter test --no-pub test/features/progress_review --reporter expanded` sau sửa style | 161 PASS: 145 unit + 16 widget | M4_SESSION_PHASE_REVIEW_FOCUSED_FINAL_20261211.log |
| `dart format --set-exit-if-changed .` | 235 files / 0 changed | M4_SESSION_PHASE_REVIEW_FORMAT_20261211.log |
| `flutter analyze --no-pub` sau sửa style | No issues | M4_SESSION_PHASE_REVIEW_ANALYZE_20261211.log |
| `flutter test --no-pub --concurrency=2 --reporter expanded` | 1042 PASS / 19 SKIP, 0 FAIL | M4_SESSION_PHASE_REVIEW_FULL_20261211.log |
| `flutter build web --no-pub` | Built build/web; Wasm dry run pass | M4_SESSION_PHASE_REVIEW_WEB_20261211.log |

Analyze lần đầu có một lint thiếu ngoặc khối trong unit test mới; log được giữ
tại `M4_SESSION_PHASE_REVIEW_ANALYZE_INITIAL_20261211.log`. Đã sửa đúng ngoặc
trong test, không đổi hành vi/code bridge. Full suite chạy trước sửa style này;
focused/analyze được chạy lại sau sửa. Không xóa/skip test để lấy PASS. Web
build chạy sau analyze và đạt; còn cảnh báo font CupertinoIcons đã có từ
checkpoint trước. Không sửa dependency. Web entrypoint chưa mount Review,
không phải kiểm visual/native hay dữ liệu thật.

19 SKIP giữ nguyên: hai live runtime opt-in bị disabled trong process test,
17 ca cần SQL fixture không bật. Không Auth/DEV/SQL/Storage hoặc dữ liệu thật,
không tài khoản/emulator/app thật; full suite chỉ của checkout M4.

Kiểm hash: 10/10 source pin v00 và 8/8 owning-source M1/M2 khớp manifest cũ,
chi tiết `M4_SESSION_PHASE_REVIEW_SOURCE_CHECK_20261211.log`. Fixture JSON giữ
SHA-256 `5ffe52cd0f3bffa0b2b6ee390fef5e49ab6bc553f777063ca61f2520aafcf30e`.
629 file Git-visible ngoài ba vùng M4 (`lib/features/progress_review`,
`test/features/progress_review`, `docs/m4`) khớp hash trước/sau lượt review,
không thêm/xóa file trong vùng được bảo vệ. Các docs chung dirty và bản sao
Progress M3 đã có đều giữ nguyên. Không có thao tác ghi tại checkout M3.
