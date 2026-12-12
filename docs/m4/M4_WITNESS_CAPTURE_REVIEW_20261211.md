# M4 — rà soát capture witness M3, 11/12/2026

Đã tái hiện và sửa một lỗi hợp đồng freeze tại read boundary: map snapshot cấp
ngoài bị copy lại thành mutable trước khi đưa vào decoder. Decoder callback có
thể sửa revision nguồn rồi trả snapshot thay thế cùng revision đó, làm bước đối
chiếu nhận metadata đã bị đổi. Giữ nguyên map frozen ở mọi cấp đã chặn trường
hợp này. Không thay công thức, coverage contract hoặc API capture.

Đây là tự rà soát trong cùng chat bằng fixture/mock, chưa có reviewer độc lập,
chưa tích hợp dữ liệu thật hoặc nghiệm thu M4. Không sửa M3/M1/M2, docs điều
hành chung, route/provider/entrypoint/dependency; không DEV/Auth/SQL/Storage,
tài khoản/emulator, reset/stash/commit/push. D1/D2/D4/D5 giữ nguyên, D3 vẫn null.

Workspace `C:/Users/naru miner/.codex/worktrees/noura-m4-review-20261210/noura`,
branch `feat/m4-review-20261210`, HEAD `baa327057527ba9c3648e0a270e02e3f05b132f7`.
Giữ dirty/untracked trước đó; HEAD chưa chứa đầy đủ nguồn M4. Recipe trước ở
[M4_WITNESS_CAPTURE_HANDOFF_20261211.md](M4_WITNESS_CAPTURE_HANDOFF_20261211.md).

## Lỗi đã sửa và bằng chứng tái hiện

Trước review, `_freeze` trả map unmodifiable nhưng `_map(...)` phía ngoài tạo
`Map.from`, mở lại quyền ghi các keys from/to/revision/arrays. Test mới sửa
wire.revision trong decoder, trả typed snapshot có revision mới và cùng count/
owner/range. Capture cũ trả frame thành công, trái hợp đồng source frozen.

Log `M4_WITNESS_CAPTURE_REVIEW_REPRO_20261211.log`: 58 PASS / 1 FAIL trên source
trước sửa; expected UnsupportedError nhưng actual trả ReviewProgressWitnessCapture.
Sau sửa, validate map trước rồi giữ trực tiếp kết quả `_freeze` với kiểu map;
decoder không ghi được revision hay các keys khác. Test đó và 58 ca còn lại đạt.
Không nới validator hoặc sửa golden fixture để lấy PASS. Lỗi tái hiện dùng
decoder double; không khẳng định decoder M3 thật hiện có hành vi sửa metadata.

## Kiểm count

Giữ count từng array của source snapshot frozen trước decode và dùng chung
requireCompleteRead: thiếu/thừa từng loại, tổng vẫn đúng nhưng chia loại sai
đều fail. Thêm ca complete-empty nhưng source có một phase: không được cấp
witness. Empty thật ở R06 vẫn đọc đủ/empty, không bị đổi thành unavailable.
Coverage true tiếp tục phụ thuộc verified full-read v1 source contract, không
được suy từ list.length hoặc protocol string đơn độc.

## Kiểm snapshot/scope và 6 fixture

- Giữ exact Result/snapshot/scope, owner/range/revision; envelope/body/schema
  lạ, wrong metadata hoặc clone object bị từ chối. Bind sai làm frame hết hiệu
  lực; duplicate bind không làm hỏng witness đúng đã cấp trước đó.
- Thêm test mutation revision ở map cấp ngoài và nested source row; cả hai
  bị chặn. Expected nonce lấy độc lập từ request: response hợp lệ nhưng nonce
  request khác vẫn fail trước decode, không read hoặc stamp thêm.
- Thêm scope thay trong decoder: không phát frame. Hai test accessor scope/
  snapshot thu hồi scope/read lease trong bind: không phát witness, restore
  flag không hồi sinh frame. SDK/callback lỗi vẫn fail theo latch hiện có.
- R01–R06 đi xuyên capture → adapter → producer → projection → Review. Toàn bộ
  expected v00/v03 giữ nguyên, gồm coverage/denominator/average, PR/volume,
  metric delta/photo IDs và D3 null; mỗi fixture read=1/decode=1/clock=1.

## Kiểm lease/session

Giữ ca initial/post-capture SDK/read lease false/throw, exact scope replacement,
expiry trong callback/decoder, bounded reentry, failed-bind terminal, abort
trước/sau bind/receipt, raw A→B→A không lookup ở giữa. Host vẫn phải abort ngay
tại raw event; capture không tự subscribe SDK hoặc phát hiện event bị che.

Thêm ca SDK scope không đổi nhưng read generation bị thu hồi sau khi đã có
receipt: receipt không current và không hồi sinh khi flag lại true. Lượt Review
kế tiếp có Progress unavailable/null, Nutrition và Workout ready; read=1 và
clock=1, không retry đọc/stamp để che thiếu chứng cứ.

## File thay đổi

- Sửa `lib/features/progress_review/data/progress_review_witness_capture.dart`:
  giữ frozen outer map; API và metadata/coverage/lease checks không đổi.
- Sửa `test/features/progress_review/progress_review_witness_capture_test.dart`:
  thêm 8 unit, tổng 59; helper thêm hai accessor double để kiểm revoke khi bind.
- Thêm tài liệu này và log `M4_WITNESS_CAPTURE_REVIEW_*`; cập nhật pointer trong
  `M4_WITNESS_CAPTURE_HANDOFF_20261211.md` và `M4_INTEGRATION_HANDOFF_20261211.md`.
  Không sửa adapter/producer/projection/consumer/UI có trước; receipt cũ giữ nguyên.

| File | SHA-256 hiện hành |
|---|---|
| lib/features/progress_review/data/progress_review_witness_capture.dart | 63ef535e092ae19a4d5720d3d0238d7f75cacb141b61787e2e9744c688aa9215 |
| test/features/progress_review/progress_review_witness_capture_test.dart | 0a1556f2baab5b9b1537e599d0f0a45425abbd5d363e9ca8e9918453e50cac3e |

Đây là delta trên gói M4 đã có. Giữ domain/adapter/producer/ports/bridge/UI và
source pins khi ghép; không chép đè toàn lib hoặc lấy riêng HEAD thiếu nguồn.

## Phần còn chờ người tích hợp

1. **Full-read contract thực.** Xác minh/pin deployed source đúng contract
   all-owner phases + whole range hoặc lỗi khi vượt budget, không silent truncate.
   Source SQL proposal được đọc ở lát trước chưa chứng minh đã deploy. Hash M3
   của lát trước là lịch sử, cần recheck trước ghép vì M3 đang active. Capture
   không xác thực được caller JSON hoặc contract server chỉ từ protocol string.
2. **Hook read boundary M3.** Public Result chỉ có scope/snapshot/calendar, còn
   verified envelope/expected nonce/SDK lease private. Người tích hợp được phân
   công riêng mở internal hook, truyền actual decoder M3 một lần, dùng chính
   frame.snapshot vào Result. Sau context/cleanup/final SDK checks thành công mới
   bind và publish exact-result witness; lỗi/timeout/late generation thì abort.
   Không dựng envelope hoặc nonce từ UI/body và không RPC/decode lần hai.
3. **Lookup, producer và lifecycle.** Lookup witness theo exact Result; late read
   không ghi đè witness mới, không current-latest fallback. completenessOf qua
   adapter, gateway trả nguyên Result. SDK lease + read-generation token thật;
   raw session/source/read events thu hồi capture/producer/bridge trước await,
   clear ready UI cả A→A/A→B→A. Lookup/refresh Review không tạo read-time mới.
4. **Projection/app/data acceptance.** Sau selectPhase/compareDates đúng scope/
   state, lấy exact receipt và same-state projection với parent Review lease.
   Route/provider/ports, M1 receipt và media path theo bàn giao trước vẫn chưa
   nối. Actual decoder/context/SDK cleanup, deployed data và native acceptance
   còn chờ môi trường được cấp quyền. Fixture dùng row markers/decoder double,
   không phải SDK wire acceptance. Chưa có quyết định nghiệp vụ mới cần owner chốt.

Không có bước ghi/chạy trong checkout M3 ở lượt review này. Chưa nối route/
provider hoặc gọi dữ liệu thật; PASS local không mở các gate tích hợp/acceptance.

## Xác minh

| Lệnh thực sự chạy | Kết quả | Log trong docs/m4 |
|---|---|---|
| `flutter test --no-pub test/features/progress_review/progress_review_witness_capture_test.dart --reporter expanded` | 59 PASS, unit | M4_WITNESS_CAPTURE_REVIEW_DIRECT_20261211.log |
| `flutter test --no-pub test/features/progress_review --reporter expanded` | 356 PASS: 340 unit + 16 widget | M4_WITNESS_CAPTURE_REVIEW_FOCUSED_20261211.log |
| `dart format --set-exit-if-changed .` | 243 files / 0 changed | M4_WITNESS_CAPTURE_REVIEW_FORMAT_20261211.log |
| `flutter analyze --no-pub` | No issues | M4_WITNESS_CAPTURE_REVIEW_ANALYZE_20261211.log |
| `flutter test --no-pub --concurrency=2 --reporter expanded` | 1237 PASS / 19 SKIP, 0 FAIL | M4_WITNESS_CAPTURE_REVIEW_FULL_20261211.log |
| `flutter build web --no-pub` | Built build/web; Wasm dry run pass | M4_WITNESS_CAPTURE_REVIEW_WEB_20261211.log |

Hai live opt-in được đặt NOURA_M2_RUN_D2=disabled và
NOURA_M2_REAL_AUTH_PREFLIGHT=disabled trong process full-test; 17 ca cần SQL
fixture giữ skip, tổng 19 SKIP không đổi. Không query/service hoặc bật fixture
SQL. Web còn cảnh báo CupertinoIcons cũ; không sửa dependency. Entrypoint chưa
mount Review; build không chứng minh native UI/data integration.

10/10 source pins v00 và 8/8 owning-source M1/M2 khớp. Fixture JSON giữ SHA-256
`5ffe52cd0f3bffa0b2b6ee390fef5e49ab6bc553f777063ca61f2520aafcf30e`.
629 file Git-visible ngoài feature/test/docs/m4 khớp hash trước/sau, không thêm/
xóa file vùng bảo vệ. Common dirty docs và domain/module copies giữ nguyên.
Chi tiết `M4_WITNESS_CAPTURE_REVIEW_SOURCE_CHECK_20261211.log`. Existing adapter
và producer giữ hash checkpoint trước; không chạy hoặc ghi trong checkout M3.
