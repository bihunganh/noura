# M4 — rà soát completeness adapter M3, 11/12/2026

Kết luận local: chưa phát hiện lỗi production mới trong phạm vi đã kiểm. Không
sửa adapter/producer hoặc các công thức để tạo diff; bổ sung 7 test biên và kiểm
lại pipeline hiện có. Đây là tự rà soát trong cùng chat bằng fixture/mock,
không phải reviewer độc lập, tích hợp dữ liệu thật hoặc nghiệm thu M4.

Chỉ sửa test/docs M4. Không sửa M3/M1/M2, route/provider/entrypoint/dependency,
docs điều hành chung, không SDK/DEV/Auth/SQL/Storage, tài khoản/emulator,
reset/stash/commit/push. Contract v03 và D1/D2/D4/D5 giữ nguyên; D3 vẫn hoãn.

Workspace `C:/Users/naru miner/.codex/worktrees/noura-m4-review-20261210/noura`,
branch `feat/m4-review-20261210`, HEAD `baa327057527ba9c3648e0a270e02e3f05b132f7`.
Giữ dirty/untracked trước đó; HEAD chưa chứa đủ nguồn M4. Không chép đè cây lib
hoặc lấy riêng HEAD làm gói code. Receipt tạo adapter 39/290/1171 giữ nguyên tại
[M4_COMPLETENESS_ADAPTER_HANDOFF_20261211.md](M4_COMPLETENESS_ADAPTER_HANDOFF_20261211.md).

## Đối chiếu và test bổ sung

| Phần kiểm | Kết quả local |
|---|---|
| Count và coverage | Hàm requireCompleteRead dùng chung kiểm từng phase/metric/photo count, không chỉ tổng. Thêm ca tổng vẫn bằng 5 nhưng chia loại sai: bị từ chối. Giữ các ca thiếu/thừa/âm, flags thiếu, complete-empty và phase owner ngoài range. |
| Identity/provenance | Giữ exact result/snapshot/scope; owner/range/revision witness khớp. Thêm SDK owner khác dù tags object đúng: bị từ chối trước khi gọi read lease. |
| Accessor drift | Thêm scopeOf/result snapshotOf thay tham chiếu sau khi cấp evidence; isCurrent false và không hồi sinh khi trả lại tham chiếu cũ, kể cả snapshot mới có cùng giá trị. |
| Lease/session | Thêm read lease throw sau khi đã cấp evidence; giữ latch false sau restore. Các ca initial false/throw, SDK expiry lúc witness callback, scope A→B→A và nested current vẫn đạt. |
| Receipt đã phát | Thêm revoke read lease sau khi producer có receipt: Progress unavailable/null, Nutrition/Workout cùng lượt vẫn ready; phục hồi flag không khôi phục receipt, không đọc hoặc stamp thêm. |
| Parent Review lease | Thêm refresh Review với bridge phiên/phase hiện có của M4: parent cũ bị loại, parent mới current nhưng cùng source receipt/observation; read=1, clock=1. Raw session/source invalidate tới producer và host clear giá trị đã render. |
| Sáu fixture | R01–R06 đi xuyên adapter → receipt → projection → Review; toàn bộ expected v00 không đổi, gồm denominator/totals/average, PR/volume, delta/photo metadata và D3 null. |

Không có log FAIL tái hiện lỗi production trong lượt này vì các test mới đều
đạt trên implementation hiện có. Không xóa test, không giảm yêu cầu hoặc sửa
fixture để lấy PASS. Không đặt TTL/time rule hoặc business decision mới.

## File thay đổi và gói source

- Sửa `test/features/progress_review/progress_review_completeness_adapter_test.dart`:
  thêm 7 unit (hiện 46 unit), mở helper ports test để nối parent bridge trong ca
  refresh/session. Không thêm mock framework vào production.
- Thêm tài liệu này; cập nhật pointer trong `M4_COMPLETENESS_ADAPTER_HANDOFF_20261211.md`
  và `M4_INTEGRATION_HANDOFF_20261211.md`. Log dùng prefix
  `M4_COMPLETENESS_ADAPTER_REVIEW_`; receipt cũ giữ nguyên.
- Hai file production dưới đây giữ nguyên byte/hash của gói trước, gồm public
  API và shared structural validation. Không sửa UI/consumer/controller khác.

| File | SHA-256 hiện hành |
|---|---|
| lib/features/progress_review/data/progress_review_completeness_adapter.dart — unchanged | 4937f66ac9d7b0318f415d56b0a1cc908df2856112d31293df8a43b4124cfa8c |
| lib/features/progress_review/data/progress_review_receipt_producer.dart — unchanged | 92d26a8d8ec214e84f55bf00f083ff39b92575f4813f5ce433dfc65c33614bcd |
| test/features/progress_review/progress_review_completeness_adapter_test.dart | 66fcba961dece6917cc6d57d86ecf8a6e2adfe39fa36fdfe9c7c9477a1e76857 |

Đây là delta của gói M4 đã bàn giao. Giữ domain/calc/producer/ports/bridge/UI
dependencies và các source đã pin; không copy đè toàn checkout hoặc dựng lại từ
HEAD thiếu dirty/untracked. API recipe ở bàn giao tạo adapter vẫn áp dụng.

## Phần người tích hợp còn phải nối

1. **Capture witness thật.** Public ProgressReadResult M3 vẫn scope/snapshot/
   calendar, chưa expose witness riêng. Cần capture tại validated read/SDK-lease
   boundary, cùng exact result/snapshot/scope; metadata owner/range/revision,
   counts và coverage phải có căn cứ source, không silent truncate. Không tạo
   witness từ UI ready hoặc list.length của typed snapshot đơn độc. Witness là
   record M4, không phải RPC field/backend schema mới đã có. Thiếu witness hợp
   lệ thì Progress unavailable; đây vẫn là việc chưa nối, không phải PASS DB.
2. **Nối adapter/producer vào forwarding gateway.** Cấp verifiedWitnessForResult
   và actual M3 getters/predicates cho adaptReviewProgressCompleteness trong
   producer.completenessOf. Delegate read duy nhất, trả nguyên result cho M3;
   giữ provenance/media tracking hiện có. Không gọi query/read lần hai hoặc
   bọc callback đọc lại chính producer. Lát review không làm các thay đổi đó.
3. **Projection và parent.** Sau M3 selectPhase/compareDates xác nhận đúng scope/
   state/snapshot, lookup receipt rồi capture projection. Producer/evidence thuộc
   M3 read generation; parent request bổ sung ở bridge Review. Refresh Review
   không phải M3 read mới, không tự stamp lại receipt. Không cache getter luôn
   trả object cũ hoặc dùng witness/lease cũ để tạo binding runtime mới.
4. **Lifecycle/raw events.** SDK scope và read lease phải là generation thật,
   callbacks chỉ quan sát nguồn, không gọi lồng evidence hoặc I/O. Session/source
   invalidation tới producer và bridge ngay, kể cả đã render/không còn reads.
   Dispose/late acquisitions do host quản lý; adapter không subscribe/poll UI.
5. **App/native/data acceptance.** Người tích hợp duy nhất nối route/provider/
   ports/source witness hook thật. M1 receipt còn thiếu, M2 và ảnh private theo
   path SDK session M3 đã bàn giao. Sau ghép mới so R01–R06, phase/A→B→A,
   revoke pending/ready và count mismatch trên cùng APK với màn nguồn; ghi
   build/source pins/actual rồi mới đề nghị nghiệm thu M4. D3 vẫn tạm chưa tính.

Không có quyết định nghiệp vụ mới cần owner chốt. Count khớp và latch đúng
trong mock không tự chứng minh source đầy đủ hoặc authorization/account thật.

## Xác minh

| Lệnh thực sự chạy | Kết quả | Log trong docs/m4 |
|---|---|---|
| `flutter test --no-pub test/features/progress_review/progress_review_completeness_adapter_test.dart --reporter expanded` | 46 PASS, unit | M4_COMPLETENESS_ADAPTER_REVIEW_DIRECT_20261211.log |
| `flutter test --no-pub test/features/progress_review --reporter expanded` | 297 PASS: 281 unit + 16 widget | M4_COMPLETENESS_ADAPTER_REVIEW_FOCUSED_20261211.log |
| `dart format --set-exit-if-changed .` | 241 files / 0 changed | M4_COMPLETENESS_ADAPTER_REVIEW_FORMAT_20261211.log |
| `flutter analyze --no-pub` | No issues | M4_COMPLETENESS_ADAPTER_REVIEW_ANALYZE_20261211.log |
| `flutter test --no-pub --concurrency=2 --reporter expanded` | 1178 PASS / 19 SKIP, 0 FAIL | M4_COMPLETENESS_ADAPTER_REVIEW_FULL_20261211.log |
| `flutter build web --no-pub` | Built build/web; Wasm dry run pass | M4_COMPLETENESS_ADAPTER_REVIEW_WEB_20261211.log |

19 SKIP giữ nguyên: hai live opt-in disabled
trong process full-test, 17 ca cần SQL fixture không bật. Không query/service
hoặc skip thêm test để lấy PASS; full suite chỉ của checkout M4.
Web còn cảnh báo font CupertinoIcons cũ; không sửa dependency. Entrypoint chưa
mount Review, không dùng build này để nghiệm thu native UI hoặc dữ liệu thật.

10/10 source pin v00 và 8/8 owning-source M1/M2 khớp, chi tiết
`M4_COMPLETENESS_ADAPTER_REVIEW_SOURCE_CHECK_20261211.log`. Fixture JSON giữ
SHA-256 `5ffe52cd0f3bffa0b2b6ee390fef5e49ab6bc553f777063ca61f2520aafcf30e`.
629 file Git-visible ngoài feature/test/docs/m4 khớp hash trước/sau, không thêm/
xóa file trong vùng bảo vệ. Common dirty docs và domain/module copies giữ nguyên.
M3 active chỉ được đọc shape ProgressReadResult, không ghi hoặc chạy tại đó.
