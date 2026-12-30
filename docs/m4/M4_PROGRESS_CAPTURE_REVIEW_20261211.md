# M4 — rà soát bridge snapshot/projection M3, 11/12/2026

Đã sửa và kiểm local trong workspace M4. Không sửa M3/M1/M2 hoặc docs điều
hành chung; không nối route/provider/entrypoint, không SDK/DEV/Auth/SQL/Storage,
tài khoản/emulator, reset/stash/commit/push. Không thay contract v03 hoặc công
thức: D1/D2/D4/D5 giữ nguyên, D3 tiếp tục null/tạm chưa tính adherence.
Đây là tự rà soát trong cùng chat, không phải reviewer độc lập hay nghiệm thu M4.

Workspace `C:/Users/naru miner/.codex/worktrees/noura-m4-review-20261210/noura`,
branch `feat/m4-review-20261210`, HEAD `baa327057527ba9c3648e0a270e02e3f05b132f7`.
Code M4 vẫn dirty/untracked, HEAD không chứa đủ code. Giữ nguyên nguồn trước
đó; không chép đè cây lib khi tích hợp. Receipt tạo bridge 37/198/1079 và hash
trước sửa giữ nguyên ở
[M4_PROGRESS_CAPTURE_HANDOFF_20261211.md](M4_PROGRESS_CAPTURE_HANDOFF_20261211.md).

## Finding và sửa lỗi

| Finding | Trước sửa | Bản sửa và kiểm lại |
|---|---|---|
| PC-01 — kiểm current lồng nhau có thể bỏ qua thu hồi | Callback receipt/projection/parent gọi lại isCurrent. Lượt trong phát hiện scope hết hiệu lực và thu hồi live; callback khôi phục flag rồi lượt ngoài vẫn return true. Không có chặn kiểm tra đệ quy. | Chặn validation reentry, thu hồi capture ngay; kết quả ngoài phải trả live còn hiệu lực, không ghi đè thu hồi bằng true. Guard được nhả trong finally. Bốn test trước sửa FAIL: ba actual true thay vì false và một callback gọi lặp bốn lần thay vì một. |
| PC-02 — readProjection gọi lồng chính nó | Source read có thể gọi lại capture.readProjection; đường cũ đọc nhiều lần rồi trả wire. Không có guard trong thời gian raw projection.read đang chạy. | Guard riêng cho read: chặn trước raw read thứ hai, thu hồi live và throw; outer read cũng loại wire kể cả callback xử lý lỗi lồng. finally nhả guard, nhưng capture bị thu hồi không hồi sinh. Test tái hiện FAIL trước sửa, PASS sau sửa; chỉ một raw read được gọi. |

Giữ riêng log trước sửa:

- `M4_PROGRESS_CAPTURE_REVIEW_REPRO_20261211.log`: 0 PASS / 4 FAIL (PC-01).
- `M4_PROGRESS_CAPTURE_REVIEW_READ_REPRO_20261211.log`: 0 PASS / 1 FAIL (PC-02,
  sau khi đã sửa PC-01). Dữ liệu in trong failure là fixture synthetic.

Không nâng claim của source: generic tags không xác thực receipt hoặc SDK,
không có TTL/time rule mới, không thêm transport hoặc copy controller M3.

## File thay đổi, gói source hiện hành

- Sửa `lib/features/progress_review/data/progress_review_capture.dart`: guard
  kiểm current/read lồng nhau và giữ thu hồi không đảo ngược. Public API giữ nguyên.
- Sửa `test/features/progress_review/progress_review_capture_test.dart`: thêm
  7 unit test; hiện 44 unit. Có ca ModuleReviewSource không gọi raw projection
  read sau thu hồi, Progress unavailable/null, siblings Nutrition/Workout ready.
- Thêm tài liệu này; cập nhật pointer trong `M4_PROGRESS_CAPTURE_HANDOFF_20261211.md`
  và `M4_INTEGRATION_HANDOFF_20261211.md`. Log mới có prefix
  `M4_PROGRESS_CAPTURE_REVIEW_`; giữ receipt/hash lịch sử cũ.
- ModuleReviewSource, ReviewController, UI, bridge phiên/phase/Workout và tất
  cả file owning module không đổi trong lượt review.

| File | SHA-256 hiện hành |
|---|---|
| lib/features/progress_review/data/progress_review_capture.dart | bb631646e728ededae165462d0f43108ab445a045853907e1e472c64d1c2a5e7 |
| test/features/progress_review/progress_review_capture_test.dart | b1b12299c2c8c6831837ff1b95aaea59fe0cb8c74482df86fdd3d5011c77568c |

Đây là delta trên gói M4 đã bàn giao, không phải hai file độc lập có thể ghép
với HEAD thiếu các dependency. Giữ domain/calc/ports/controller và seam phiên/
phase đã review; không tự copy runtime/provider M3 vào checkout M4.

## Contract được kiểm lại

- Capture cùng state object, scope object và typed snapshot object; không chỉ
  cùng owner/range/revision. Thay state/scope trong capture hoặc read bị loại.
- Receipt phải gắn chính scope và snapshot đó; complete phải có bằng chứng nguồn,
  observation là UTC của read đã ghi nhận, không phải DateTime.now lúc mở UI.
  Snapshot copy, scope khác, unreadable/null state, sai owner/range, incomplete
  hoặc local timestamp đều bị từ chối trước capture projection.
- Parent request/session lease và scope/receipt/projection current phải cùng
  còn hiệu lực. False/throw hoặc nested validation/read thu hồi capture; khôi
  phục flag hay trả lại tham chiếu A không hồi sinh capture đã bị phát hiện.
  Parent bridge phiên/phase vẫn loại A→B→A kể cả M3 trả lại cùng object cũ.
- Read vẫn chuyển tiếp projection M3, consumer vẫn strict compare schema với
  typed snapshot + selection. Không tự tính lại projection/metric/photo pair;
  không chấp nhận extra private URL hoặc lệch revision/phase/comparison.
- Sáu fixture R01–R06 vẫn đối chiếu toàn bộ expected: mẫu số, totals/average,
  PR/volume, delta/photo metadata, adherence null. Không sửa JSON hoặc expected.

## Phần người tích hợp còn phải nối

1. **Receipt producer:** tại lượt read gateway đã xác minh, giữ chính scope và
   snapshot trả về, ghi UTC observation sau validation và chứng minh completeness
   nguồn (gồm đủ phase owner, metric/photo range, không silently truncate).
   Public ProgressReadResult chưa cung cấp receipt này. Tracking provenance
   snapshot→scope hiện có ở M3 có thể dùng lại; calendar time/ready UI không thay
   read receipt. Thiếu receipt thì Progress unavailable. Không thêm producer
   vào gateway/provider hoặc gọi SDK trong lát này.
2. **Projection binding:** sau M3 chọn phase và compareDates đúng ngày/photo IDs,
   dùng factory với getter state/scope thực và wrapper read/isCurrent của chính
   ProgressReviewProjection.capture. Recipe API giữ nguyên tại bàn giao trước.
   Không cache getter luôn trả object cũ hoặc tự dựng snapshot từ projection JSON.
3. **Callback contract:** getter/current predicates chỉ quan sát binding nguồn
   hiện hành; không gọi lại cùng capture.isCurrent/readProjection trong callback.
   Nếu observer vẫn gây reentry, bridge thu hồi và báo unavailable thay vì chạy
   đệ quy. Callback bắt lỗi không được biến capture đã thu hồi thành current.
   Không đặt nguồn giả `() => true` vào runtime.
4. **Phiên/phase/lifecycle:** Ports.capture chuyển tới bridge phiên/phase.capture.
   Raw session/phase/range/photo/source-revoke events phải clear ngay qua bridge,
   kể cả khi dữ liệu đã render và không còn reads. Factory M3 không poll/subscribe
   hoặc tự clear UI. Dispose bridge trước controller; quản lý nguồn/acquisition
   về muộn theo lifecycle. SDK invalid cần fresh verified session binding theo
   review phiên/phase; callback true trở lại không đủ.
5. **Ghép app và nghiệm thu:** người tích hợp duy nhất nối route/provider/ports
   thật. M1 receipt còn thiếu, M2 seam giữ nguyên; ảnh private theo SDK session
   path M3 bàn giao, M4 không tải ảnh. Sau ghép đủ nguồn thật, kiểm cùng APK/phiên
   với màn nguồn trong R01–R06, đổi phase/A→B→A và revoke khi pending/ready;
   ghi build/source pins/actual rồi mới đề nghị owner nghiệm thu M4.

Không có quyết định nghiệp vụ mới cần owner chốt; D3 vẫn hoãn như đã duyệt.
Test local và web build entrypoint chưa mount Review không phải nghiệm thu
native UI, M3 SDK thực hoặc dữ liệu thật.

## Xác minh

| Lệnh thực sự chạy | Kết quả | Log trong docs/m4 |
|---|---|---|
| `flutter test --no-pub test/features/progress_review/progress_review_capture_test.dart --reporter expanded` | 44 PASS, unit | M4_PROGRESS_CAPTURE_REVIEW_DIRECT_20261211.log |
| `flutter test --no-pub test/features/progress_review --reporter expanded` | 205 PASS: 189 unit + 16 widget | M4_PROGRESS_CAPTURE_REVIEW_FOCUSED_20261211.log |
| `dart format --set-exit-if-changed .` | 237 files / 0 changed | M4_PROGRESS_CAPTURE_REVIEW_FORMAT_20261211.log |
| `flutter analyze --no-pub` | No issues | M4_PROGRESS_CAPTURE_REVIEW_ANALYZE_20261211.log |
| `flutter test --no-pub --concurrency=2 --reporter expanded` | 1086 PASS / 19 SKIP, 0 FAIL | M4_PROGRESS_CAPTURE_REVIEW_FULL_20261211.log |
| `flutter build web --no-pub` | Built build/web; Wasm dry run pass | M4_PROGRESS_CAPTURE_REVIEW_WEB_20261211.log |

19 SKIP giữ nguyên: hai live opt-in bị disabled trong process full-test,
17 ca cần SQL fixture không bật. Không bật
service/query; không sửa, xóa hoặc skip thêm test để lấy PASS. Full suite chỉ
của checkout M4, không chạy M3 SDK/controller hoặc emulator thật.
Web còn cảnh báo font CupertinoIcons cũ, không sửa dependency. Entrypoint
chưa mount Review; không dùng build này làm bằng chứng native/data acceptance.

10/10 source pin v00 và 8/8 owning-source M1/M2 khớp, chi tiết
`M4_PROGRESS_CAPTURE_REVIEW_SOURCE_CHECK_20261211.log`. Fixture JSON giữ SHA-256
`5ffe52cd0f3bffa0b2b6ee390fef5e49ab6bc553f777063ca61f2520aafcf30e`.
629 file Git-visible ngoài feature/test/docs/m4 khớp hash trước/sau, không thêm/
xóa file trong vùng bảo vệ. Common dirty docs và Progress M3 copy giữ nguyên.

Đọc lại API M3 active, không ghi hoặc chạy test/build tại đó:
ProgressReadResult vẫn chỉ có scope/snapshot/calendar, projection vẫn kiểm
state/scope identity; hai file giữ hash đã đối chiếu trong bàn giao trước
(controller `cddf6bebd64f7a3ebfbbd733d0386d5281654a9f2fff9f5721d68eca78f637b5`,
projection `cac4d47bf3f33151bf4cc7b084a6125eade987b89552f741fa1ca9d6c96a299a`).
Không có thao tác ghi tại checkout M3 hoặc thay owning module.
