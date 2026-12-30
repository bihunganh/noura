# M4 — adapter evidence completeness M3, 11/12/2026

Receipt tạo adapter giữ làm lịch sử. Review mới giữ nguyên production code,
bổ sung test biên; test/hash/kết quả hiện hành ở
[M4_COMPLETENESS_ADAPTER_REVIEW_20261211.md](M4_COMPLETENESS_ADAPTER_REVIEW_20261211.md).
Các số 39/290/1171 và hash test bên dưới là checkpoint trước review.

Hoàn tất adapter local bằng fixture/mock, chưa tích hợp hoặc nghiệm thu M4.
Không sửa M3/M1/M2, route/provider/entrypoint/dependency hoặc docs điều hành
chung; không SDK/DEV/Auth/SQL/Storage, tài khoản/emulator, reset/stash/commit/push.
Contract v03 và D1/D2/D4/D5 giữ nguyên; D3 vẫn null/tạm chưa tính adherence.

Workspace `C:/Users/naru miner/.codex/worktrees/noura-m4-review-20261210/noura`,
branch `feat/m4-review-20261210`, HEAD `baa327057527ba9c3648e0a270e02e3f05b132f7`.
Giữ dirty/untracked có trước; HEAD chưa chứa đủ mã M4. Không chép đè thư mục
lib giữa checkout hoặc coi HEAD là gói nguồn đầy đủ.

Checkpoint producer trước refactor giữ tại
[M4_RECEIPT_PRODUCER_REVIEW_20261211.md](M4_RECEIPT_PRODUCER_REVIEW_20261211.md).

## File thay đổi

- Thêm `lib/features/progress_review/data/progress_review_completeness_adapter.dart`:
  `ReviewProgressCompletenessWitness<Scope,Result>` và
  `adaptReviewProgressCompleteness<Scope,Result>`.
- Sửa `lib/features/progress_review/data/progress_review_receipt_producer.dart`:
  tách đúng kiểm tra count/coverage/identity hiện có thành
  `ReviewProgressReadCompleteness.requireCompleteRead(result,snapshot)`; producer
  và adapter cùng gọi hàm này. Không đổi ý nghĩa validation, clock, generation
  hoặc public constructor/read API của producer; không thêm công thức nghiệp vụ.
- Thêm `test/features/progress_review/progress_review_completeness_adapter_test.dart`:
  39 unit; toàn bộ expected sáu fixture qua adapter → producer → projection → Review.
- Thêm tài liệu này, cập nhật pointer/recipe trong `M4_INTEGRATION_HANDOFF_20261211.md`
  và pointer lịch sử trong `M4_RECEIPT_PRODUCER_REVIEW_20261211.md`.
  Log mới dùng `M4_COMPLETENESS_ADAPTER_*_20261211.log`; receipt cũ giữ nguyên.
  Không sửa test/consumer/controller/UI/bridge phiên/phase cũ.

## Input và output của adapter

Adapter chỉ chuyển witness tại read boundary đã xác minh sang
`ReviewProgressReadCompleteness<Result>` mà producer đang dùng. Nó không đọc
nguồn, stamp thời gian, tạo SDK, tính lại metric hay quan sát state UI.

Witness là **record của M4**, không phải field/RPC/schema mới đã có ở backend
M3. Host phải cung cấp bằng chứng thực của cùng validated read: exact result,
typed snapshot và SDK scope object; owner/range/revision nguồn; count phase/
metric/photo, coverage all-owner-phases/whole-range và read-lease current.

- Result/snapshot/scope phải identical, không chỉ cùng giá trị hoặc owner string.
- Owner/range/revision của witness phải khớp typed snapshot, owner của scope phải
  khớp witness; source getter phải trả scope/snapshot thực của result.
- Count phải không âm và khớp toàn bộ typed list; cả hai coverage flags true.
  Phase count bao gồm phase owner nằm ngoài range metric/photo; không lọc lại
  phases theo khoảng đang xem. Complete-empty count 0 vẫn hợp lệ nếu source đủ.
- Một short payload có count bằng list.length không chứng minh source đủ. Không
  tạo witness bằng cách nhìn UI ready hoặc đếm typed list rồi gán flags true.
  Count là counter độc lập/protocol evidence từ source đã xác minh. Fixture
  dùng counters tổng hợp độc lập chỉ chứng minh behavior local.
- SDK/currentScope và read lease kiểm trước/sau callback; sai scope, false/throw,
  đổi scope giữa validation hoặc reentry đều từ chối/thu hồi. Evidence đã quan
  sát revoked không hồi sinh khi flag/tham chiếu A quay lại; cần read witness
  mới đúng generation. Không dùng lại witness cũ để tạo binding runtime mới.
- Generic tag/data class không xác thực source hoặc account. Nguồn và adapter
  capture witness thật vẫn thuộc host được phép tích hợp.

Adapter không thay thế validation SDK/protocol. Các model/logic nguồn và phép
tính Review hiện có vẫn giữ; strict projection consumer và parent request lease
vẫn bắt buộc. Không đặt TTL, thời hạn freshness hoặc dùng goal hiện tại cho lịch sử.

## Trình tự ghép và phần còn chờ

1. **Capture source witness thật — còn chờ.** Tại validated read response/SDK
   lease boundary, giữ chính result/snapshot/scope và metadata nguồn đã chứng
   minh đủ phases owner, metric/photo range, không silently truncate. M3 public
   ProgressReadResult hiện vẫn chỉ scope/snapshot/calendar; chưa expose witness
   riêng. Cần hook/metadata adapter của source ở checkout tích hợp được phép,
   không tự đặt thêm RPC field hoặc gán flags/count cho vừa payload. Thiếu
   witness hợp lệ thì giữ Progress unavailable. Lát này không sửa M3 để expose.
2. **Dùng adapter làm completenessOf của producer.** Getter/predicate map tới
   actual M3 types; source lease và SDK generation thật. Mẫu API chưa ghép app:

   ```dart
   completenessOf: (result) => adaptReviewProgressCompleteness<ProgressSessionScope, ProgressReadResult>(
     result: result,
     witness: verifiedWitnessForResult(result), // Capture từ read boundary, chưa nối thật.
     currentScope: currentM3Scope,
     scopeOf: (r) => r.scope,
     snapshotOf: (r) => r.snapshot,
     ownerOf: (s) => s.ownerId,
     scopeIsCurrent: (s) => s.isCurrent(),
   ),
   ```

   Không dựng witness từ state.snapshot lúc mở Review. Metadata callback không
   gọi thêm read/query; provenance phải thuộc chính result vừa được delegate
   trả về. Hàm không tự suy completeness nếu witness thiếu, khác hoặc hết hiệu lực.
3. **Forwarding gateway/receipt.** Bọc existing verified gateway bằng producer
   đã bàn giao, một delegate read duy nhất, trả nguyên result cho M3 controller.
   Giữ media/provenance tracking hiện có. Producer tạo observation UTC sau
   adapter + current validation; lookup/Review refresh không stamp lại.
   Producer thuộc M3 read generation, không bind parent Review request chưa có.
4. **Consumer state/scope và lifecycle.** Sau M3 phase/comparison xác nhận đúng
   scope/state/snapshot, lookup receipt rồi cấp cho projection factory. Parent
   request lease từ bridge phiên/phase, SDK/source callbacks thật vẫn bắt buộc.
   Raw session/source invalidation tới producer và bridge ngay để clear UI đã
   render; getters/current chỉ quan sát nguồn, không I/O hoặc gọi lồng evidence.
   Dispose/quản lý read về muộn theo host. Adapter không tự subscribe/poll UI.
5. **App/data acceptance.** Người tích hợp duy nhất nối route/provider/ports/
   source witness hook thật. M1 receipt còn thiếu; M2 và ảnh private giữ path
   SDK session M3 đã bàn giao. Sau đó so R01–R06 cùng APK với màn nguồn, đổi
   phase/A→B→A và revoke pending/ready, ghi build/source pins/actual. Không dùng
   PASS fixture/mock hoặc web build chưa mount Review làm nghiệm thu M4.

Không có quyết định nghiệp vụ mới cần owner chốt; D3 vẫn hoãn. Không test
M3 SDK/controller thật, không gọi dữ liệu thật hoặc claim completeness của DB.

## Kiểm thử và hash nguồn local

39 unit test: mapping không read/stamp; result/snapshot/scope identity; owner/
range/revision; coverage thiếu; count thiếu/thừa/âm của cả ba list; SDK/read
lease false/throw; observed revoke A→B→A; expiry giữa validation; đổi scope/
reentry; phase ngoài range vẫn trong all-owner count; invalid evidence không
stamp receipt và chỉ Progress unavailable; toàn bộ expected sáu fixture.

| File | SHA-256 |
|---|---|
| lib/features/progress_review/data/progress_review_completeness_adapter.dart | 4937f66ac9d7b0318f415d56b0a1cc908df2856112d31293df8a43b4124cfa8c |
| lib/features/progress_review/data/progress_review_receipt_producer.dart | 92d26a8d8ec214e84f55bf00f083ff39b92575f4813f5ce433dfc65c33614bcd |
| test/features/progress_review/progress_review_completeness_adapter_test.dart | d807a52ba7407e38f5fc9db1bb62618d20540fe316292497bc294ee2cc42d1bb |

| Lệnh thực sự chạy | Kết quả | Log trong docs/m4 |
|---|---|---|
| `flutter test --no-pub test/features/progress_review/progress_review_completeness_adapter_test.dart --reporter expanded` | 39 PASS, unit | M4_COMPLETENESS_ADAPTER_DIRECT_20261211.log |
| `flutter test --no-pub test/features/progress_review --reporter expanded` | 290 PASS: 274 unit + 16 widget | M4_COMPLETENESS_ADAPTER_FOCUSED_20261211.log |
| `dart format --set-exit-if-changed .` | 241 files / 0 changed | M4_COMPLETENESS_ADAPTER_FORMAT_20261211.log |
| `flutter analyze --no-pub` | No issues | M4_COMPLETENESS_ADAPTER_ANALYZE_20261211.log |
| `flutter test --no-pub --concurrency=2 --reporter expanded` | 1171 PASS / 19 SKIP, 0 FAIL | M4_COMPLETENESS_ADAPTER_FULL_20261211.log |
| `flutter build web --no-pub` | Built build/web; Wasm dry run pass | M4_COMPLETENESS_ADAPTER_WEB_20261211.log |

19 SKIP giữ nguyên: hai live opt-in disabled
trong process full-test, 17 ca cần SQL fixture không bật. Không query/service
hoặc skip thêm test để lấy PASS; full suite chỉ của checkout M4.
Đây là tự kiểm local trong cùng chat, không phải review độc lập hoặc nghiệm thu.
Web còn cảnh báo font CupertinoIcons cũ, không sửa dependency. Entrypoint chưa
mount Review; không dùng build này làm bằng chứng native UI hoặc dữ liệu thật.

10/10 source pin v00 và 8/8 owning-source M1/M2 khớp, chi tiết
`M4_COMPLETENESS_ADAPTER_SOURCE_CHECK_20261211.log`. Fixture JSON giữ SHA-256
`5ffe52cd0f3bffa0b2b6ee390fef5e49ab6bc553f777063ca61f2520aafcf30e`.
629 file Git-visible ngoài feature/test/docs/m4 khớp hash trước/sau, không thêm/
xóa file trong vùng bảo vệ. Common dirty docs và domain/module copies giữ nguyên;
M3 active chỉ được đọc shape ProgressReadResult, không ghi hoặc chạy tại đó.
