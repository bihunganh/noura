# M4 — rà soát receipt producer M3, 11/12/2026

Checkpoint trước lát completeness adapter. Producer đã được refactor kiểm tra
structural dùng chung; mã/hash hiện hành ở
[M4_COMPLETENESS_ADAPTER_HANDOFF_20261211.md](M4_COMPLETENESS_ADAPTER_HANDOFF_20261211.md).
Các số 46/251/1132 và hash bên dưới giữ làm lịch sử của lượt review này.

Đã sửa và kiểm local trong workspace M4, không phải review độc lập hay nghiệm
thu M4. Không sửa M3/M1/M2 hoặc docs điều hành chung, không nối route/provider/
entrypoint/dependency, không SDK/DEV/Auth/SQL/Storage, tài khoản/emulator,
reset/stash/commit/push. Contract v03 và công thức giữ nguyên; D3 vẫn hoãn.

Workspace `C:/Users/naru miner/.codex/worktrees/noura-m4-review-20261210/noura`,
branch `feat/m4-review-20261210`, HEAD `baa327057527ba9c3648e0a270e02e3f05b132f7`.
Giữ dirty/untracked trước đó; HEAD chưa có đủ mã M4. Không chép đè cây lib khi
ghép. Receipt tạo producer 42/247/1128 và hash trước sửa giữ nguyên tại
[M4_RECEIPT_PRODUCER_HANDOFF_20261211.md](M4_RECEIPT_PRODUCER_HANDOFF_20261211.md).

## Finding RP-01 — scope hết hiệu lực trong lúc kiểm completeness

Trước sửa, current() chỉ kiểm SDK scope trước callback evidence. Callback hoàn
tất với evidence còn đúng nhưng SDK scope đã hết hiệu lực thì đường cuối chỉ
kiểm epoch và identity, không kiểm SDK eligibility lại. Có ba hậu quả tái hiện:

- Hết phiên trong evidence check trước clock: read cuối cùng vẫn lỗi, nhưng
  clock đã bị gọi một lần thay vì 0 (stamp trước khi lượt read hợp lệ hoàn toàn).
- Hết phiên trong evidence check sau clock: read vẫn trả result thành công,
  producer có thể phát receipt khi SDK scope đã hết hiệu lực.
- Hết phiên trong lookup: receiptFor trả receipt thêm một lần trước khi lần
  kiểm kế tiếp thấy scope false/throw; lookup đó không đáp ứng contract current.

Đã thêm kiểm SDK scope ngay sau proof.isCurrent, trước bound/identity cuối.
Scope false hoặc throw thu hồi latch theo cơ chế hiện có. Không retry Auth,
không refresh dữ liệu, không đặt TTL hoặc quy tắc thời gian/công thức mới.

Log trước sửa giữ riêng: `M4_RECEIPT_PRODUCER_REVIEW_REPRO_20261211.log`,
**0 PASS / 4 FAIL**. Sau sửa cả bốn ca đạt; flag trở lại true không phục hồi
receipt cũ. Timestamp vẫn là client observation sau read/validation, không phải
DB commit time hoặc bảo đảm nguồn chưa thay đổi sau lúc kiểm tra.

## File thay đổi và gói source

- Sửa `lib/features/progress_review/data/progress_review_receipt_producer.dart`:
  recheck SDK eligibility sau evidence, giữ nguyên public API và generation model.
- Sửa `test/features/progress_review/progress_review_receipt_producer_test.dart`:
  thêm 4 regression; hiện 46 unit test. Không sửa/xóa các test cũ hoặc fixture.
- Thêm tài liệu này; cập nhật pointer trong `M4_RECEIPT_PRODUCER_HANDOFF_20261211.md`
  và `M4_INTEGRATION_HANDOFF_20261211.md`. Log mới có prefix
  `M4_RECEIPT_PRODUCER_REVIEW_`, giữ các receipt cũ.
- Consumer/projection factory, bridge phiên/phase, ReviewController/UI, M1/M2/M3
  copies không đổi trong lượt này. Đây là delta trên gói M4 đã bàn giao, không
  phải hai file độc lập ghép với HEAD thiếu dependencies.

| File | SHA-256 hiện hành |
|---|---|
| lib/features/progress_review/data/progress_review_receipt_producer.dart | 758f98f7a9ece798cac865bd3640196ec69020da8ba838b29244188f81a69d2a |
| test/features/progress_review/progress_review_receipt_producer_test.dart | 75a703ae5404c758e307e6fe7a265c5d12575929df2e21e205bc1030c30976ac |

## Contract đã kiểm lại

- Exact result/scope/snapshot identity, owner/range; lookup unknown/copy/foreign
  scope không có fallback theo owner string. Return nguyên result cho M3.
- Completeness gắn đúng result/snapshot; all owner phases + whole metric/photo
  range, counts không âm và khớp. Không coi UI ready hoặc list.length đơn độc
  là bằng chứng source đầy đủ. Complete-empty vẫn hợp lệ, không phải adherence.
- Clock sau delegate và completeness/current, UTC; lookup/Review refresh không
  read hoặc stamp lại. Clock lỗi/local/epoch revoke không phát receipt.
- Read mới thu hồi receipt cũ trước await. Old success/error, timeout và late
  completion không publish hoặc xóa receipt mới. Reload lỗi không phục hồi cũ.
- SDK scope/currentScope/evidence và epoch phải còn đúng; false/throw, reentry,
  invalidate/dispose, A→B→A không hồi sinh binding đã thu hồi. Producer thuộc
  M3 read; parent Review request được thêm ở projection consumer sau đó.
- Review refresh có thể giữ cùng M3 receipt/observation trong khi parent capture
  cũ bị loại. Sáu fixture R01–R06 tiếp tục đối chiếu toàn bộ expected v00 qua
  producer → projection → module adapter, D3 vẫn null. Không thay JSON.

## Phần người tích hợp cần nối — chưa thực hiện tại đây

1. **Validated source completeness adapter.** Cấp evidence của chính result/
   snapshot từ nguồn đã xác minh: đủ phases owner/range, không silent truncate,
   expected counts và current callback. Public ProgressReadResult chưa có proof
   riêng; không tự gán flags/count cho vừa payload hoặc suy từ UI state. Thiếu
   evidence hợp lệ thì Progress unavailable. Không sửa API/SQL/gateway M3 ở lát này.
2. **Forwarding gateway tại host.** Giữ existing verified gateway và bọc bằng
   producer.read(scope,range), trả nguyên result cho M3. Dùng current SDK scope,
   scope/result accessors và observation clock UTC; giữ provenance/media tracking
   đã có. Không gọi delegate lần hai để tạo receipt, không bọc callback đọc lại
   chính producer. API recipe giữ nguyên ở bàn giao tạo producer, dùng delegateRead.
3. **Consumer cùng state/scope.** Sau M3 selectPhase/compareDates xác nhận đúng
   phase/version/range/ngày/photo IDs, receiptFor(snapshot,scope) trả non-null mới
   cấp cho captureReviewProgressProjection. State/scope getters thật và parent
   lease qua bridge phiên/phase vẫn bắt buộc. Không tạo receipt mới từ state cũ.
4. **Raw session/source events.** Gửi invalidate tới producer và clear/rebind tới
   bridge phiên/phase ngay, kể cả đã render hoặc không còn read. Recheck SDK khi
   tiêu thụ không thay subscription/lifecycle host. Callback predicates chỉ quan
   sát nguồn, không gọi lồng cùng receipt; phải chịu được nhiều lượt kiểm tra,
   không dựa vào số lần gọi hoặc thực hiện I/O/đổi phiên từ predicate.
5. **Ghép app/acceptance.** Người tích hợp duy nhất nối routes/providers/ports thật;
   M1 receipt còn thiếu, M2 giữ seam hiện có, ảnh private theo M3 SDK session.
   Sau ghép mới đối chiếu cùng APK/phiên với màn nguồn cho R01–R06, đổi phase/
   A→B→A, revoke pending/ready và expiry lúc validation; ghi build/source pins/
   actual rồi mới đề nghị nghiệm thu M4. Không mở scope adherence D3 qua lát này.

Không có quyết định nghiệp vụ mới cần owner chốt. Test local/mock không chứng
minh SDK/backend thật hoặc M4 đã tích hợp.

## Xác minh

| Lệnh thực sự chạy | Kết quả | Log trong docs/m4 |
|---|---|---|
| `flutter test --no-pub test/features/progress_review/progress_review_receipt_producer_test.dart --reporter expanded` | 46 PASS, unit | M4_RECEIPT_PRODUCER_REVIEW_DIRECT_20261211.log |
| `flutter test --no-pub test/features/progress_review --reporter expanded` | 251 PASS: 235 unit + 16 widget | M4_RECEIPT_PRODUCER_REVIEW_FOCUSED_20261211.log |
| `dart format --set-exit-if-changed .` | 239 files / 0 changed | M4_RECEIPT_PRODUCER_REVIEW_FORMAT_20261211.log |
| `flutter analyze --no-pub` | No issues | M4_RECEIPT_PRODUCER_REVIEW_ANALYZE_20261211.log |
| `flutter test --no-pub --concurrency=2 --reporter expanded` | 1132 PASS / 19 SKIP, 0 FAIL | M4_RECEIPT_PRODUCER_REVIEW_FULL_20261211.log |
| `flutter build web --no-pub` | Built build/web; Wasm dry run pass | M4_RECEIPT_PRODUCER_REVIEW_WEB_20261211.log |

19 SKIP giữ nguyên: hai live opt-in bị disabled
trong process full-test, 17 ca cần SQL fixture không bật. Không query/service
hoặc skip thêm test để lấy PASS; full suite chỉ của checkout M4.
Web còn cảnh báo font CupertinoIcons cũ; không sửa dependency. Entrypoint
chưa mount Review, không dùng build này làm nghiệm thu native UI/dữ liệu thật.

10/10 source pin v00 và 8/8 owning-source M1/M2 khớp, chi tiết
`M4_RECEIPT_PRODUCER_REVIEW_SOURCE_CHECK_20261211.log`. Fixture JSON giữ SHA-256
`5ffe52cd0f3bffa0b2b6ee390fef5e49ab6bc553f777063ca61f2520aafcf30e`.
629 file Git-visible ngoài feature/test/docs/m4 khớp hash trước/sau, không thêm/
xóa file trong vùng bảo vệ. Common dirty docs, các module và bản sao domain M3
giữ nguyên. Chỉ đọc lại shape ProgressReadResult M3 active (vẫn scope/snapshot/
calendar), không chạy M3 hoặc ghi checkout đó.
