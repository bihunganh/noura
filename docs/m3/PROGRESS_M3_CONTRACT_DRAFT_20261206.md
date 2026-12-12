# M3 Progress — hợp đồng nháp v0.1, 06/12/2026

Trạng thái: **DRAFT_FOR_OWNER_REVIEW**. Đợt này chuẩn bị tài liệu và fixture tổng hợp;
chưa triển khai app, schema, RPC, Storage hay mở write gate. Baseline:
`baa327057527ba9c3648e0a270e02e3f05b132f7`, `feat/ai-workflow-v2`.
Nguồn điều hành: [handoff](../handoff/NOURA_M3_HANDOFF_20261206.txt),
[AC](../ACCEPTANCE_CRITERIA.md), [scope](../THESIS_SCOPE_V2.md).

## 1. Quyết định đã duyệt và phạm vi đã giữ

| ID | Trạng thái | Nội dung |
|---|---|---|
| Q5-M3-A | OWNER_APPROVED | Một tài khoản không có hai phase chồng ngày, tính cả hai biên. Kết thúc 12/12 và bắt đầu 12/12 là xung đột; bắt đầu 13/12 là liền kề hợp lệ. A/B độc lập. |
| Q5-M3-B | OWNER_APPROVED | Một metrics record cho mỗi owner/ngày; cân nặng và/hoặc số đo, ít nhất một giá trị. Sửa cập nhật bản ghi ngày đó. Không tạo reading thứ hai. |
| SCOPE-M3 | EXISTING_SCOPE | Goal phase, cân nặng kg + ít nhất một số đo, ảnh riêng tư, so sánh hai mốc có ngày; sửa/xóa và quyền xem/xuất/xóa thuộc scope đã công bố. |

Vòng eo cm là số đo được **đề xuất** cụ thể cho bản đầu; không biến quyết định
cardinality thành phê duyệt mọi ngưỡng/precision/storage. M2 giữ nghiệm thu
`ACCEPTED_BOUNDED_ANDROID_DEV` theo hồ sơ06/12, gồm ngoại lệ phục hồi4003.

## 2. Các đề xuất cần chốt trước implementation

Tất cả hàng P dưới đây là **PROPOSED**, chưa được owner duyệt. Duyệt hợp đồng
không đồng nghĩa cấp quyền apply DB/bucket hay cài thiết bị. Có thể duyệt từng hàng.

| ID | Đề xuất cụ thể | Hệ quả/điểm cần chọn |
|---|---|---|
| P-DATE | Ngày là Gregorian `YYYY-MM-DD`; Progress có account timezone IANA + version được chọn rõ ràng. Gợi ý timezone Workout hiện có trong UI, không tự nhận đó là lựa chọn Progress. Server cung cấp today/calendar witness; client clock không có thẩm quyền. | Không tự đổi preference/row của Workout hay Nutrition; không mở refactor timezone chung trong M3. |
| P-WINDOW | Metrics/ngày ảnh từ 1900-01-01 tới today của account; phase từ 1900-01-01 tới 2100-12-31, cho phép future phase. Start≤end, inclusive. Không sliding365day limit. | Đây là giới hạn kỹ thuật đề xuất, chưa là policy đã duyệt. Không áp policy Nutrition/Workout cho M3. |
| P-ZONE-HISTORY | Lưu date đã chọn và timezone snapshot khi tạo metrics/ảnh; đổi preference chỉ đổi mặc định cho bản ghi mới. Khóa date/timezone của bản ghi hiện có trong bản đầu. | Cùng owner/date vẫn một metrics row dù timezone đổi. Sửa nhầm ngày: xóa rõ ràng rồi tạo ngày khác, hai thao tác độc lập, không giả transaction nguyên tử. |
| P-PHASE | Tên trim1–80 ký tự, mục tiêu tự mô tả1–500, ghi chú tùy chọn≤1000; không tự thay nutrition targets hoặc workout. Sửa phase phải preview ảnh hưởng khoảng lọc và kiểm overlap lại; xóa tombstone có version. | Metrics/ảnh không có FK bắt buộc tới phase: nằm theo date. Sửa/xóa phase không di chuyển/xóa/rewrite underlying records; selection cũ stale thì yêu cầu tải lại. |
| P-METRIC | Chọn waist cm. Kg/cm dùng decimal tối đa2chữ số thập phân, lưu fixed hundredths, wire decimal string; `0 < value ≤ 1000.00`. Không tự làm tròn input3decimals. | Đây là cap kỹ thuật rộng, không phải khoảng sinh lý hay lời khuyên sức khỏe; không tự lấy cap onboarding làm hợp đồng M3. |
| P-WARN | Cảnh báo xác nhận lại khi kg<30 hoặc>350, cm<30 hoặc>250; vẫn trong cap kỹ thuật. Bản đầu không tự phát hiện tốc độ tăng/giảm. | Ngưỡng chống nhập nhầm đề xuất; không chẩn đoán. Mốc đúng30/350kg và30/250cm không cảnh báo; server tính và pin warning set trong preview. |
| P-WRITE | Patch trường được chỉ định: omitted giữ giá trị cũ, explicit null xóa riêng trường; kết quả còn≥1giá trị. Create cần expected_version=0; update/delete/restore cần exact version. | Không blind upsert ghi đè. Tombstone giữ khóa owner/date và ID, restore cùng record/version mới. Expected0 gặp row đã xóa trả conflict, không âm thầm hồi sinh. |
| P-COMMAND | Preview→edit/confirm/cancel→execute→receipt cho mutation. Khóa idempotency theo owner+command UUID, exact canonical payload + expected version + confirmation. Pending durable trước dispatch, lookup khi ambiguous. | Cùng key khác payload bị từ chối; đúng replay trả receipt cũ sau auth check, không ghi thêm; stale preview không được confirm. Không tự retry mutation. |
| P-COMPARE | Chọn đúng hai ngày khác nhau, xếp ngày cũ→mới, delta=end−start từng trường nếu cả hai có giá trị. Cùng giá trị cho delta0 thật; missing cho null + lý do. | Không nội suy/điền0, không chọn mốc gần nhất khác ngày người dùng chọn. Ảnh không tạo ra metric và ngược lại; hai ảnh cùng ngày không thành hai mốc. |
| P-PHOTO | JPEG/PNG được decode kiểm nội dung,≤10MiB input,≤20megapixel decoded; normalize orientation, re-encode JPEG≤2048px cạnh dài,≤5MiB stored, strip EXIF/GPS/XMP/IPTC và tên gốc. Tối đa3ảnh ready+reserved cho owner/ngày; không bắt buộc góc chụp. | Chính sách đề xuất; HEIC/animated/invalid bị từ chối bản đầu. Server kiểm lại bytes, MIME/đuôi file không đủ. Reservation có hạn15phút, cleanup lỗi không âm thầm vượt quota. |
| P-ACCESS | Ưu tiên authenticated media gateway: auth/session/profile+owner+ready state kiểm mỗi lần đọc; response no-store, app không lưu ảnh bền. Không cấp direct Storage SELECT/sign/download cho client nếu có thể đi vòng gateway. | Đáp ứng gate TTL rõ hơn bearer URL trực tiếp. Có thể dùng capability opaque≤60s nhưng vẫn cần session mỗi request; đó không phải native Storage signed URL. Cần chốt thiết kế gateway trước code. |
| P-SIGNED-ALT | Nếu chọn native signed URL thay gateway: TTL đề xuất60s, private bucket, cache tối thiểu; phải đo cold/warm/cache/expiry/delete trên đích thật. | Đây là phương án thay thế chưa được khuyến nghị để mặc nhiên PASS strict TTL. Nếu cache vẫn phục vụ sau expiry phải đổi thiết kế hoặc xin quyết định AC cụ thể; không hạ AC âm thầm. |
| P-DELETE | Xóa ảnh: tombstone và chặn cấp quyền mới ngay; worker Storage API remove; chỉ báo deleted sau xác minh object không còn truy cập theo thiết kế, còn lỗi là delete_pending/retry. Path không tái sử dụng. | Không hứa thu hồi bytes đã tải/chụp lại. Kiểm bucket versioning OFF trước provisioning; nếu ON cần thiết kế xóa mọi version riêng, không coi delete marker là xóa bytes. |
| P-EXPORT | Export M3 theo snapshot version: JSON decimal strings + manifest ảnh và owner-authorized download; không export token/signedURL/EXIF. UI công bố chỉ M3. | AC-S3 xuyên module vẫn còn cho M6; chưa phải xóa toàn tài khoản. Tombstone/receipt tối thiểu giữ30ngày phục vụ reconcile, không giữ ảnh sau xóa; thời hạn này cần owner duyệt trước triển khai. |

## 3. Mô hình hành vi dự kiến

Phase `id, owner, start_date, end_date, name, objective, note, version, deleted_at`.
Daily metric `id, owner, date, timezone_snapshot, weight_kg?, waist_cm?, version,
deleted_at`. Photo `id, owner, date, timezone_snapshot, object_key, state, version`
và metadata kỹ thuật đã làm sạch. ID/field wire cụ thể vẫn thuộc API nháp;
không phải schema đã tồn tại.

Đề xuất wire luôn canonical2decimals sau khi validate input tối đa2decimals;
decimal không qua binary float. Ngày/ảnh/metrics không tự cập nhật cân nặng
onboarding, calorie targets hoặc lịch sử Nutrition/Workout. Nếu muốn đồng bộ
profile sau này phải có mutation/xác nhận riêng, không side effect của M3 save.

Overlap xác định bằng `existing.start ≤ candidate.end AND candidate.start ≤ existing.end`
trên phase active cùng owner, loại đúng ID đang sửa. Phải chặn race trong DB;
kiểm UI chỉ để báo lỗi sớm. Delete phase không xóa metrics/ảnh. Khoảng phase
là bộ lọc truy vấn, không phải quyền sở hữu và không tự gán lịch sử sang phase khác.

State snapshot cho so sánh phải chứa owner, hai ngày, selected phase ID/version
nếu có, source row IDs/versions và completeness. Nếu một ngày không có metrics,
hiển thị “Chưa có chỉ số ngày này”; nếu thiếu từng trường, “Chưa đủ dữ liệu so sánh”.
`+1.00 kg / −1.00 cm` là phép trừ số đã ghi, không diễn giải tăng cơ/giảm mỡ.

## 4. Public application API dự kiến — chưa giao UI implementation

Codex sẽ đóng typed Dart API sau khi P được chốt. Hiện chỉ là danh sách ý định:
`loadContext`, `selectRange/Phase`, `editPhase`, `patchDailyMetrics`,
`preview`, `confirm`, `cancel`, `lookupPending`, `requestPhotoUpload`,
`finalizePhoto`, `deletePhoto`, `compareDates`, `exportProgress`.
Không đưa owner/token vào input từ widget. Controller sở hữu validation,
warning/summary label, canonical payload, command IDs và quyền action.

State cần thiết: locked, loading, empty, ready, invalid, preview, saving,
pending/ambiguous, conflict, recoverableError, readOnly; ảnh có reserved,
uploading, processing, ready, failed, deletePending, deleted.
Chỉ ảnh ready được xem/compare; giữ nhãn retry riêng cho upload, finalize,
reconcile và delete, không gộp thành nút resend mù.

Caller sở hữu controller; widget detach listeners khi update/dispose, không
dispose controller caller. Async/dialog result invalid khi đổi controller,
account, session hoặc revision; chỉ remove route do widget tạo. Codex giữ
SDK lease/session/pending, backend authorization và deterministic math.

## 5. Trình tự sau duyệt

1. Chốt từng P cần thiết, ghi decision mới, giữ phiên bản draft này để truy vết.
2. Codex làm domain/controller deterministic trong scope riêng, write gate đóng;
   test boundary và fixture trước khi chốt API presentation.
3. Viết SQL/storage/API proposal exact bytes + preflight/rollback/retention;
   review rồi mới xin scope apply riêng. Không triển khai từ tài liệu nháp này.
4. Codex tạo task.txt có exact allowlist widget/widget-test, API source pins,
   fixtures và states để **owner chuyển thủ công** cho Antigravity. Chưa dispatch.
5. Owner chuyển report/receipt về; Codex kiểm source/diff/hash, rerun và tích hợp.
   Native/backend/storage evidence mới đủ đánh giá AC-P1–P3/S1/S3.

Không gọi agent phụ/reviewer nếu owner chưa yêu cầu. Không đổi route/provider/
theme/dependency trong task UI trừ allowlist rõ ràng. Việt hóa; AppColors,
spacing/radii/NouraTheme hiện có;320/390px, textScale1.0/1.8, touch≥48px,
focus/keyboard/SemanticsAction.tap/double tap. Không claim reference fidelity
khi chưa có ảnh tham chiếu thật.

## 6. Tài liệu đi kèm

- [Backend/Storage proposal](PROGRESS_M3_BACKEND_STORAGE_PROPOSAL_20261206.md).
- [AC fixture/evidence matrix](PROGRESS_M3_AC_FIXTURE_MATRIX_20261206.md).
- [Fixture JSON](fixtures/progress_m3_v01.json); mọi số/ảnh là tổng hợp.
- [Intake receipt](PROGRESS_M3_INTAKE_20261206.json): Git/source/local artifacts
  và metadata read-only; không thay cho runtime M3.
