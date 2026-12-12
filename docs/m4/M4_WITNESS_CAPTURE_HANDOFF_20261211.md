# M4 — capture witness tại read boundary M3, 11/12/2026

Receipt tạo capture giữ làm lịch sử. Review mới sửa freeze map cấp ngoài;
mã/hash/kết quả hiện hành ở
[M4_WITNESS_CAPTURE_REVIEW_20261211.md](M4_WITNESS_CAPTURE_REVIEW_20261211.md).
Các số 51/348/1229 và hash dưới đây thuộc checkpoint trước review; recipe vẫn
áp dụng, API không đổi.

Lát chuẩn bị local bằng fixture/mock trong workspace M4, không phải tích hợp
hoặc nghiệm thu M4. Không sửa M3/M1/M2, docs điều hành chung, route/provider/
entrypoint/dependency. Không gọi DEV/Auth/SQL/Storage hoặc dùng tài khoản/emulator;
không reset/stash/commit/push. Contract v03 và D1/D2/D4/D5 giữ nguyên, D3 vẫn null.

Workspace `C:/Users/naru miner/.codex/worktrees/noura-m4-review-20261210/noura`,
branch `feat/m4-review-20261210`, HEAD `baa327057527ba9c3648e0a270e02e3f05b132f7`.
Nguồn M4 còn dirty/untracked; không dựng gói chỉ từ HEAD hoặc copy đè cây lib.
Đây là lát chuẩn bị trong cùng chat, chưa có review độc lập.

## File thay đổi

- Thêm `lib/features/progress_review/data/progress_review_witness_capture.dart`:
  `captureReviewProgressReadBoundary<Scope,Result>` và frame
  `ReviewProgressWitnessCapture<Scope,Result>` chỉ tạo qua capture thành công.
- Thêm `test/features/progress_review/progress_review_witness_capture_test.dart`:
  51 unit, gồm R01–R06 đi xuyên capture → completeness adapter → receipt producer
  → projection factory → ModuleReviewSource → ReviewController.
- Thêm tài liệu này và log prefix `M4_WITNESS_CAPTURE_`; cập nhật pointer/recipe
  trong `M4_INTEGRATION_HANDOFF_20261211.md`. Receipt lịch sử giữ nguyên.

Không sửa adapter/producer/projection/consumer/UI có trước hoặc công thức. Hai
file mới dùng lại domain và `requireCompleteRead` hiện có, không thêm SDK client,
read, clock hoặc callback subscription trong capture.

## Contract capture

| Phần | Hành vi local |
|---|---|
| Đầu vào | Envelope read v1 đã qua SDK transport/size/nonce validation, expected nonce thật của request, exact scope/range, callbacks quan sát current scope/owner/SDK/read lease và decoder M3 hiện có. Không lấy nonce từ response để tự chứng minh response. |
| Source snapshot | Kiểm đúng keys envelope/body/snapshot, protocol/action/owner/nonce/from/to; freeze bản sao snapshot trước decode. Không giữ raw envelope/context/token. |
| Count | phaseCount/metricCount/photoCount từ từng array của source snapshot frozen, trước decode. Shared validator so với typed snapshot, không chỉ so tổng; thiếu/thừa hoặc phân bổ sai đều fail. |
| Decode và identity | Gọi decoder được truyền vào đúng một lần; owner/range/revision phải khớp wire. Chính frame.snapshot phải được đặt vào Result, cùng exact Scope; không tạo snapshot tương đương lần hai. |
| Coverage | Chỉ dùng với contract full-read v1 thành công đã được xác minh/pin: all owner phases và toàn bộ range hoặc lỗi khi vượt budget. Không suy completeness từ UI ready hoặc số lượng typed list. Capture không tự xác minh server/deployment. |
| Bind | bindResult(result) một lần, sau khi context/cleanup/final SDK checks thành công. Adapter hiện có kiểm lại witness trước khi phát. Bind sai làm frame hết hiệu lực; gọi bind lần hai bị từ chối, không phá witness đúng đã phát. |
| Lease/session | Kiểm SDK trước/sau read-lease callback và exact current scope; false/throw/reentry latch thu hồi, phục hồi flag không hồi sinh. Host gọi abort ngay khi raw session/source/read generation đổi, kể cả đã bind hoặc không có lookup giữa A→B→A. |
| Thời điểm đọc | Capture không stamp. Producer ghi observation sau delegate read + completeness validation; refresh/lookup không read hoặc stamp lại. abort làm receipt cũ mất current. Không phải server time hoặc bằng chứng DB chưa đổi. |

Các callback chỉ quan sát generation/lease thật, không I/O hoặc gọi lồng capture/
evidence. Read lease thuộc generation M3; parent Review request chỉ bổ sung ở
projection/bridge phía sau. Không dùng parent Review lease để chặn M3 load phase.

## Căn cứ source đọc, chưa chứng minh deployment

Chỉ đọc source trong checkout M3 active
`C:/Users/naru miner/.codex/worktrees/noura-m3-completion-20261207/noura`:

| File M3, tại lúc đọc | SHA-256 |
|---|---|
| lib/features/progress/data/supabase_progress_gateway.dart | c35876e9de3b321dbb601ada5455a12314fb7b8fd6aa67bf4d10b63c9e88f674 |
| lib/features/progress/application/progress_protocol.dart | ddad7a26c43d694e4331d3cabf729a1371030dc6efa03b48eb2353b60c5a3184 |
| supabase/proposals/progress_api_v01.sql | 62ebc58f541030f4630efaad8cc9f37a75f7746233dba91a89812d49345fd264 |

`_rpc` xác minh envelope/nonce và size nhưng chỉ trả body; nonce/envelope đang
private. `.read` decode snapshot, kiểm context và SDK rồi trả ProgressReadResult
với scope/snapshot/calendar; public result chưa có witness/verified raw response.
`decodeProgressSnapshot` là decoder người tích hợp cần truyền vào; không copy
logic row/order/owner/version/date của M3 sang M4.

SQL **proposal source**, hàm snapshot (khoảng dòng 184–210), kiểm count all-owner
phases và range metrics/photos, lỗi nếu vượt 1000/5000/5000; aggregate toàn bộ,
không LIMIT cho read thành công. Revision và response budget cũng do nguồn đó
tạo/kiểm. Đây là căn cứ có điều kiện cho coverage flags, **không phải xác nhận
SQL đã deploy**. Protocol string giống nhau tự nó không đủ; source thay đổi hoặc
backend trả paging/partial thì không dùng capture này để gán complete. Không
thêm count/coverage field RPC hoặc schema backend trong lát M4.

## Phần người tích hợp cần nối

1. **Xác minh/pin contract đang chạy.** Đối chiếu actual deployed full-read với
   source được chấp nhận, không silent truncate, cùng quyền owner/range. Recheck
   source hashes vì M3 đang active. Nếu chưa chứng minh full-read thì không tạo
   witness complete, Progress unavailable; không tự gán true cho source bất kỳ.
2. **Internal hook M3 được owner phân công riêng.** Tại validated read boundary,
   chuyển verified envelope và expected request nonce từ SDK thật sang capture,
   giữ SDK read lease thật. Gọi capture một lần với decodeProgressSnapshot; dùng
   frame.snapshot trong final ProgressReadResult. Không gọi decoder hoặc RPC lần
   hai và không dựng lại envelope từ body/public result/UI.
3. **Hoàn tất trước publish.** Sau context, HTTP/REST cleanup và final SDK checks,
   tạo đúng Result rồi bindResult(Result), chỉ sau đó publish witness gắn với
   exact Result. Nếu lỗi/timeout/cancel/late generation ở bất cứ bước nào, abort
   frame và không publish. Nếu capture nằm trước await cleanup thì phải giữ frame
   để abort trong catch; body/context vẫn do decoder M3 kiểm, capture không kiểm
   calendar hoặc thay SDK authorization. Giữ provenance/media tracking M3.
4. **Nối evidence/producer/gateway.** verifiedWitnessForResult phải lookup exact
   Result, không current-latest fallback. completenessOf gọi adapter hiện có;
   forwarding gateway delegate đúng một lần và trả nguyên Result. Producer
   xử lý latest-started-wins; hook phải giữ witness theo result, không biến toàn
   cục bị late read ghi đè. Giới hạn lifetime/cleanup lookup do host sở hữu.
5. **Nối lifecycle và Review sau đó.** Raw session/source/read-generation events
   abort captures và invalidate producer/bridge đồng bộ trước await; clear ready
   UI. SDK capture A→B→A phải thay generation ngay cả khi trở lại owner cũ. Sau
   selectPhase/compareDates thành công, lookup receipt exact snapshot/scope rồi
   capture same-state projection với parent lease. Không tái dùng witness cũ để
   tạo binding runtime mới hoặc stamp lại khi refresh Review.
6. **App/data acceptance vẫn còn.** Route/provider/ports, M1 receipt và path
   Workout/private media theo gói trước chưa nối. Chỉ người tích hợp được phân
   công mới ghép app và chạy actual backend/native acceptance, so cùng source
   screen/scope và R01–R06, pending/ready revoke/phase/A→B→A. Không dùng PASS local
   này thay nghiệm thu M4. Chưa có quyết định nghiệp vụ mới cần owner chốt.

## Kiểm count

Test thiếu/thừa từng loại, tổng đúng nhưng chia loại sai, complete-empty, raw
source thay đổi sau capture, decoder không được sửa arrays frozen; mọi sai count
đều bị chặn trước bind. Không thay golden JSON để lấy PASS.

## Kiểm snapshot/scope và 6 fixture

Test envelope/nonce/owner/range/schema khác; decoder lỗi hoặc owner/range/revision
khác; Result dùng bản sao snapshot/scope; duplicate bind và failed-bind terminal.
R01–R06 giữ toàn bộ expected v00/v03: coverage/denominator/average, Workout
PR/volume, metric delta/photo IDs, D3 null. Mỗi fixture read=1/decode=1/clock=1;
loadedAt là observation của producer.

Wire fixture dùng row markers với source counts độc lập và decoder double trả
typed fixture, **chưa chạy decoder M3 thật trên wire rows thật**. Context fixture
là placeholder, không phải context wire hợp lệ được SDK chấp nhận. Test chỉ
chứng minh capture/adapters local; integrator vẫn cần test actual decoder +
context + SDK cleanup + deployed contract trong môi trường được cấp quyền.

## Kiểm lease/session

Test SDK/read lease false/throw, scope replacement trước decode và sau capture,
expiry trong decoder/callback, reentry, abort trước/sau bind/receipt; A→B→A không
cần lookup giữa các event nếu host abort đúng lúc. Frame không subscribe SDK;
nếu host không báo raw event và callback che generation đã đổi, wrapper không
thể tự phát hiện lịch sử đó. Test mới không tuyên bố đã nối raw auth events thật.

## Xác minh local

| Lệnh thực sự chạy | Kết quả | Log trong docs/m4 |
|---|---|---|
| `flutter test --no-pub test/features/progress_review/progress_review_witness_capture_test.dart --reporter expanded` | 51 PASS, unit | M4_WITNESS_CAPTURE_DIRECT_20261211.log |
| `flutter test --no-pub test/features/progress_review --reporter expanded` | 348 PASS: 332 unit + 16 widget | M4_WITNESS_CAPTURE_FOCUSED_20261211.log |
| `dart format --set-exit-if-changed .` | 243 files / 0 changed | M4_WITNESS_CAPTURE_FORMAT_20261211.log |
| `flutter analyze --no-pub` | No issues | M4_WITNESS_CAPTURE_ANALYZE_20261211.log |
| `flutter test --no-pub --concurrency=2 --reporter expanded` | 1229 PASS / 19 SKIP, 0 FAIL | M4_WITNESS_CAPTURE_FULL_20261211.log |
| `flutter build web --no-pub` | Built build/web; Wasm dry run pass | M4_WITNESS_CAPTURE_WEB_20261211.log |

Lượt đầu phát hiện lỗi kiểu Map suy luận trong fixture body dư; sửa fixture để
đưa được body sai vào capture, không nới validator. Analyzer phát hiện thiếu
ngoặc khối trong test decoder-failure; đã sửa, kết quả cuối sạch. Không xóa test.

19 SKIP giữ nguyên: 17 cần SQL fixture không bật, 2 live opt-in bị tắt bằng
NOURA_M2_RUN_D2=disabled và NOURA_M2_REAL_AUTH_PREFLIGHT=disabled trong process
full test. Không gọi query/SDK/service hoặc bật fixture SQL. Web còn cảnh báo
CupertinoIcons có trước; chưa sửa dependency. Entrypoint chưa mount Review,
build web không phải native UI/data acceptance.

10/10 source pins v00 và 8/8 owning-source M1/M2 khớp; fixture JSON giữ SHA-256
`5ffe52cd0f3bffa0b2b6ee390fef5e49ab6bc553f777063ca61f2520aafcf30e`.
629 file Git-visible ngoài feature/test/docs/m4 khớp hash trước/sau, không thêm/
xóa file vùng đó. Common dirty docs và domain/module copies giữ nguyên. Chi tiết
ở `M4_WITNESS_CAPTURE_SOURCE_CHECK_20261211.log`. Chỉ đọc source M3; tất cả
test/analyze/build chạy ở M4, không chạy công cụ hoặc ghi trong checkout M3.

| File code/test mới, SHA-256 sau kiểm tra | Hash |
|---|---|
| lib/features/progress_review/data/progress_review_witness_capture.dart | 6ce7757380cfd19fbd00971e91d41c208aa99d0fd9894a4e0ba8f5fae26db67a |
| test/features/progress_review/progress_review_witness_capture_test.dart | 26cf23aced9156b719e81150355be05d058d37c5ecbd94cc775c23479ce2b481 |

Adapter/producer và adapter-test cũ vẫn đúng hash checkpoint trước. Giữ toàn bộ
dependencies/contract/pins của gói M4 khi tích hợp; hai file mới riêng lẻ không
phải app hoàn chỉnh và không chứa thay đổi dirty/untracked từ M3 đang active.
