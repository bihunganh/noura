# M4 — receipt producer cho lượt đọc M3, 11/12/2026

Receipt tạo producer giữ làm lịch sử. Review mới sửa recheck SDK scope sau
evidence; mã/hash/kết quả hiện hành ở
[M4_RECEIPT_PRODUCER_REVIEW_20261211.md](M4_RECEIPT_PRODUCER_REVIEW_20261211.md).
Các số 42/247/1128 và hash bên dưới là checkpoint trước review.

Lát local/mock trong workspace M4; không phải ghép dữ liệu thật hay nghiệm thu
M4. Không sửa M3/M1/M2, route/provider/entrypoint/dependency hoặc docs điều hành
chung; không SDK/DEV/Auth/SQL/Storage, tài khoản/emulator, reset/stash/commit/push.
Contract v03 và D1/D2/D4/D5 không đổi; D3 vẫn null/tạm chưa tính adherence.

Workspace `C:/Users/naru miner/.codex/worktrees/noura-m4-review-20261210/noura`,
branch `feat/m4-review-20261210`, HEAD `baa327057527ba9c3648e0a270e02e3f05b132f7`.
Code M4 còn untracked, HEAD không chứa toàn bộ nguồn. Giữ dirty/untracked có
trước; không chép đè cả lib hoặc dựng lại nguồn từ HEAD khi tích hợp.

Checkpoint snapshot/projection giữ nguyên tại
[M4_PROGRESS_CAPTURE_REVIEW_20261211.md](M4_PROGRESS_CAPTURE_REVIEW_20261211.md).

## File và API mới

- `lib/features/progress_review/data/progress_review_receipt_producer.dart`:
  `ReviewProgressReceiptProducer<Scope,Result>` và
  `ReviewProgressReadCompleteness<Result>`.
- `test/features/progress_review/progress_review_receipt_producer_test.dart`:
  42 unit; cả sáu fixture đi xuyên producer → projection factory → module adapter
  và so toàn bộ expected v00, không sửa JSON.
- Tài liệu này; pointer/recipe trong `M4_INTEGRATION_HANDOFF_20261211.md`.
  Không sửa bridge/controller/consumer/UI trước đó. Log mới dùng
  `M4_RECEIPT_PRODUCER_*_20261211.log`; receipt checkpoint cũ giữ nguyên.

Producer bọc một existing gateway.read bằng callback typed, không tự tạo SDK,
transport hoặc controller M3. `read(scope,range)` gọi delegate đúng một lần,
kiểm result.scope **identical** scope đang được yêu cầu, snapshot owner/range
đúng, rồi trả nguyên **result object** cho controller. Không clone/rebuild từ
JSON. Các getter và proof callbacks là input từ host đã xác minh, không phải
Auth authority do class này tự tạo.

### Completeness

`completenessOf(result)` phải trả bằng chứng của **chính result và snapshot**
đó: `allOwnerPhases`, `rangeComplete`, expected phase/metric/photo counts và
callback current. Cả hai flags phải true; counts không âm và khớp typed lists.
Phase count bao gồm toàn bộ owner phases, kể cả ngoài range metrics/photo.
Count khớp một short payload chưa đủ để kết luận đủ nguồn.

Không lấy flags/count từ UI ready, số dòng hiện thấy hay tự khai báo cho vừa.
Bằng chứng cần tới từ adapter của validated source protocol/read receipt. Nếu
chưa có nguồn chứng minh thì callback phải từ chối; không phát receipt giả.
Complete-empty (các count bằng 0, bằng chứng đầy đủ) vẫn là valid read; không
đồng nghĩa người dùng đã log đủ, không ăn/tập, hoặc đạt adherence.

Producer chỉ tạo `ReviewProgressReadReceipt(complete:true)` sau khi kiểm đầy
đủ evidence identity/count/flags và current. Nó không chứng thực nguồn từ xa
bằng chính lớp dữ liệu do host cấp; bằng chứng từ fixture chỉ có ý nghĩa local.

### Thời điểm đọc

Clock được gọi sau khi delegate trả về và sau kiểm identity/completeness/current,
không gọi lúc bắt đầu read, khi lookup, lúc UI mở hoặc từ calendar.observedAtUtc.
Clock throw hoặc trả thời gian không UTC thì không phát receipt. Loaded-at là
client observation của lượt đọc đã validated, không phải server last-modified,
thời điểm commit, freshness bảo đảm hoặc transaction M1/M2/M3. Không thêm TTL.

`receiptFor(snapshot,scope)` chỉ trả receipt đã theo dõi cho chính hai object
đó, vẫn current; snapshot copy/cùng owner string không đủ. Lookup không gọi
delegate, không stamp lại thời gian. Review refresh có thể dùng lại receipt
của cùng M3 read nếu source còn current; parent Review request mới vẫn làm
capture cũ hết hiệu lực, không làm receipt M3 tự thay observation.

### Read/session lifecycle

- Một producer cho một M3 host/controller đang sở hữu state. Chỉ giữ latest
  receipt, không tích lũy lịch sử. Không dùng instance chung cho các host đọc
  độc lập cần đồng thời giữ nhiều snapshot.
- Mỗi read mới thu hồi receipt cũ đồng bộ trước await. Đọc chồng nhau dùng
  latest-started-wins; old success/error không stamp/publish hoặc clear receipt
  của read mới hơn. Reload lỗi không phục hồi receipt cũ.
- `invalidate()` là raw session/source revoke event, kể cả replacement A→A.
  SDK scope/currentScope/evidence false hoặc throw thì read/receipt fail closed;
  binding đã phát hiện revoked không hồi sinh khi flag trở về true. Mỗi read
  dùng epoch riêng; A→B→A không phục hồi receipt của A trước đó.
- `dispose()` thu hồi và từ chối read mới; producer không dispose gateway/SDK.
  Timeout là transport budget được cấu hình, không TTL; Future timeout không
  hủy vật lý I/O. Host/delegate vẫn cleanup hoặc loại acquisition về muộn.
- Current predicates chỉ quan sát nguồn, không gọi lồng lại cùng receipt.
  Validation reentry bị thu hồi và không thể đảo ngược latch từ callback ngoài.

Receipt producer không nhận ReviewModuleLease: lượt M3 load/selectPhase xảy
ra trước khi ReviewController tạo ReviewRequest. Dùng SDK M3 scope/generation
ở read boundary; factory snapshot/projection bổ sung parent Review lease khi
tiêu thụ receipt. Ràng buộc parent trước M3 read sẽ khóa sai luồng chọn phase.

## Người tích hợp cần nối

1. **Completeness evidence adapter — còn chờ.** M3 public ProgressReadResult
   hiện chỉ có scope/snapshot/calendar, chưa có metadata proof/count riêng.
   Cần map đúng validated source contract/read evidence vào completenessOf:
   đủ phases owner, đủ range metric/photo, không silently truncate, expected
   counts thuộc cùng read. Không chỉ tính list.length rồi gán hai flags true.
   Nếu owning source chưa chứng minh được, giữ unavailable/chưa nối thật.
   Lát này không sửa API/SQL/gateway M3 để bổ sung metadata.
2. **Bọc gateway thật tại host được giao tích hợp.** Capture delegate cũ rồi
   tạo producer, cung cấp current SDK scope và predicates. Dùng một forwarding
   ProgressReadGateway gọi producer.read, trả nguyên result cho controller.
   Giữ tracking/media provenance hiện có; cả hai wrapper không clone result.
   Không tạo read lần hai chỉ để lấy receipt. Mẫu chưa được nối/chạy tại M4:

   ```dart
   final producer = ReviewProgressReceiptProducer<ProgressSessionScope, ProgressReadResult>(
     delegateRead: existingVerifiedGateway.read,
     currentScope: currentM3Scope,
     ownerOf: (s) => s.ownerId,
     scopeIsCurrent: (s) => s.isCurrent(),
     scopeOf: (r) => r.scope,
     snapshotOf: (r) => r.snapshot,
     completenessOf: verifiedEvidenceForResult, // Adapter thật còn phải cấp.
     observationClock: hostUtcClock,
     timeout: approvedTransportBudget,
   );
   // Forwarding gateway.read(scope, range) => producer.read(scope, range).
   ```

   Đừng bọc callback đọc trở lại chính producer (circular delegate), hoặc tạo
   chứng cứ từ state đã có sẵn. Giữ exact SDK scope object, không derive từ profile
   owner/string. Rebind SDK generation đúng lifecycle, không dùng () => true.
3. **Tiêu thụ sau chọn phase/mốc.** Khi M3 selectPhase/compareDates xác nhận đúng
   scope/state/snapshot, lookup producer.receiptFor(state.snapshot,scope). Null
   thì Progress unavailable. Non-null đi vào captureReviewProgressProjection
   với projection M3 cùng state/scope như recipe checkpoint trước. `ports.capture`
   vẫn chuyển tới bridge phiên/phase.capture để có parent Review lease.
4. **Raw events và cleanup.** Session/source revoke phải đến cả producer.invalidate
   lẫn bridge phiên/phase beginSessionChange/invalidate ngay, kể cả đã render và
   không còn read. Bắt đầu phase/read mới clear UI qua bridge như trước; M3
   producer read mới tự thu hồi receipt cũ. Chỉ thay comparison trên cùng read
   thì giữ receipt, capture projection lại sau state mới. Dispose producer,
   bridge và controller theo host lifecycle; không để listener/event cũ ghi lại.
5. **Phần còn lại.** Chưa nối routes/providers/delegate SDK/completeness adapter
   thật hoặc dùng tài khoản/emulator. M1 receipt còn thiếu, M2/ảnh private giữ
   path SDK session M3 đã bàn giao. Người tích hợp duy nhất ghép app; sau đó
   so R01–R06, đổi phase/A→B→A và revoke pending/ready trên cùng APK với màn
   nguồn, ghi build/source pins/actual. Local PASS không phải nghiệm thu M4.

Không có công thức/decision nghiệp vụ mới; D3 vẫn hoãn như đã duyệt. Các source
API M3 chỉ được đọc để đối chiếu shape read/result, không chạy hoặc sửa chúng.

## Kiểm thử và hash

42 unit test gồm exact result/scope/snapshot, lookup unknown/copy; clock sau
validation và không restamp; thiếu/khác proof/flags/counts; null/false/throw;
scope thay khi pending; latest-started-wins success/error; reload lỗi; revoke/
restore, A→B→A; nested current; dispose/timeout và late completion; Review
refresh giữ timestamp nhưng thu hồi parent cũ; tất cả expected sáu fixture.

| File mới | SHA-256 |
|---|---|
| lib/features/progress_review/data/progress_review_receipt_producer.dart | 32369ee2cab6cc2c1a3bbe740e689c613347b6b7099446bb6367e886489b38d2 |
| test/features/progress_review/progress_review_receipt_producer_test.dart | dc84668b91dc6d115419d022ffbc9c05db5e8869f3eb188436f946cb428ec051 |

| Lệnh thực sự chạy | Kết quả | Log trong docs/m4 |
|---|---|---|
| `flutter test --no-pub test/features/progress_review/progress_review_receipt_producer_test.dart --reporter expanded` | 42 PASS, unit | M4_RECEIPT_PRODUCER_DIRECT_20261211.log |
| `flutter test --no-pub test/features/progress_review --reporter expanded` | 247 PASS: 231 unit + 16 widget | M4_RECEIPT_PRODUCER_FOCUSED_20261211.log |
| `dart format --set-exit-if-changed .` | 239 files / 0 changed | M4_RECEIPT_PRODUCER_FORMAT_20261211.log |
| `flutter analyze --no-pub` | No issues | M4_RECEIPT_PRODUCER_ANALYZE_20261211.log |
| `flutter test --no-pub --concurrency=2 --reporter expanded` | 1128 PASS / 19 SKIP, 0 FAIL | M4_RECEIPT_PRODUCER_FULL_20261211.log |
| `flutter build web --no-pub` | Built build/web; Wasm dry run pass | M4_RECEIPT_PRODUCER_WEB_20261211.log |

Analyze lần đầu báo hai lint: initializing formal trong constructor và ngoặc
khối trong test. Đã sửa, giữ log cũ tại `M4_RECEIPT_PRODUCER_ANALYZE_INITIAL_20261211.log`;
direct/focused/format/analyze được chạy lại sau sửa. Constructor dùng callback
`delegateRead`, public method theo dõi vẫn là `read(scope,range)`.

Đây là tự kiểm local trong cùng chat,
không phải review độc lập hoặc test M3 SDK/controller thật. 19 SKIP giữ nguyên:
hai live opt-in disabled trong process full-test, 17 ca cần SQL fixture không
bật. Không gọi query/service hoặc sửa/xóa/skip thêm test để lấy PASS.
Web còn cảnh báo font CupertinoIcons cũ; không sửa dependency. Entrypoint chưa
mount Review, không dùng build này để nghiệm thu native UI hoặc dữ liệu thật.

10/10 source pin v00 và 8/8 owning-source M1/M2 khớp, chi tiết
`M4_RECEIPT_PRODUCER_SOURCE_CHECK_20261211.log`. Fixture JSON giữ SHA-256
`5ffe52cd0f3bffa0b2b6ee390fef5e49ab6bc553f777063ca61f2520aafcf30e`.
629 file Git-visible ngoài feature/test/docs/m4 khớp hash trước/sau, không thêm/
xóa file trong vùng bảo vệ. Common dirty docs, bản sao Progress domain và các
module cũ giữ nguyên; không có thao tác ghi ở checkout M3.
