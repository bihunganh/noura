## M4 · Kết luận sau rà soát độc lập · 12/12/2026

AC-R1 và AC-R3 đạt trong phạm vi luồng đọc Android DEV 6003. AC-R2 đã kiểm mẫu số, độ phủ và dữ liệu thiếu. D3 còn hoãn. A → B → A chỉ chứng minh hành vi UI đã quan sát. AC-S1/S2 cần đủ bằng chứng riêng theo tiêu chí gốc.

[Kết luận độc lập và kiểm thử lại](m34/M4_FINAL_REVIEW_6003_20261212.md)

## Kết quả M4 trong phạm vi Android DEV · 12/12/2026

[M34 6003](m34/M34_ANDROID_6003_20261212.md) đạt AC-R1 và 6 ca AC-R3 với hai tài khoản DEV. AC-R2 đã kiểm mẫu số, độ phủ và thiếu dữ liệu. D3 vẫn hoãn theo quyết định của chủ dự án. Phần ảnh giới hạn ở metadata. Các tiêu chí gốc bên dưới giữ nguyên.

## Kết quả M3 trên Android DEV · 12/12/2026

Đạt 18/18 ca M3A01–18 theo AC-P1 đến AC-P3 và kế hoạch C11 đã duyệt. Dữ liệu thử dùng ngày 20–26/11. Giữ nguyên điều kiện và kết quả mong đợi của ma trận gốc.
Ca 23/11 đạt yêu cầu giữ chờ khi chưa xác minh được kết thúc tải. Chỉ ảnh đã đối soát đủ điều kiện ngày 25/11 được xác nhận xóa. Nguồn dữ liệu M3 cho Review đã kiểm tra độc lập với tích hợp M4.

[Biên nhận Android DEV](m3/PROGRESS_M3_C11_ANDROID_ACCEPTANCE_20261212.receipt.json) · [Kết quả từng ca](m3/PROGRESS_M3_C11_RUNTIME_MATRIX_20261212.json)

### Lịch sử trước khi nghiệm thu C11

## Đối soát M3 ngày12/12/2026

C10 đã có runtime ảnh giới hạn, gồm read isolation/ACK/cold recovery/compare/delete,
không phải toàn18ca trên bản mới. C11 đã build và local1846PASS/25SKIP; chưa cài/
chạy Android. Giữ AC-P1–P3 và expected gốc của18M3A cases, không chuyển local,
SQL/mock/packaging hoặc PASS APK cũ thành native acceptance C11. Ngoại lệ Edge
kiểm phiên khi đọc ảnh do owner duyệt được giữ; không signedURL/CDN-erasure claim.
Chỉ nghiệm thu M3 sau ma trận cùng exactSHA có actual evidence và postflight.
M3 Review source projection được kiểm ở M3A17; full Review/AI/voice còn ở milestone
riêng. Chi tiết: m3/PROGRESS_M3_C11_ACCEPTANCE_PLAN_20261212.md.

# Tiêu chí nghiệm thu NOURA — bản cốt lõi ngày 29/11/2026

## Cổng bàn giao15/12 và giọng nói — 08/12/2026

Hạn app15/12 theo [kế hoạch mới](DELIVERY_PLAN_20261215.md), không phải nghiệm thu
production/toànM6. Giữ AC-P/R/A/S/E; Review/voice ưu tiên, không giảm gate ảnh
hoặc xác nhận. M3 PARTIAL có runtime backend giới hạn, chưa native acceptance;
M4/AI/voice PLANNED. Đọc approval M3 sau06/12 trước khi hỏi lại rule.

| ID mới — mục tiêu chưa nghiệm thu | Tiêu chí bắt buộc |
|---|---|
| AC-V1 | Android xin quyền mic đúng lúc; thu/chép tiếng Việt, xem/sửa transcript. Từ chối mic/không tiếng/lỗi mạng/quota quay về nhập tay,0mutation |
| AC-V2 | Một food log catalog được phép, gram/ngày/bữa theo hợp đồng; backend giải quyết ID/nguồn/tính. Preview món/lượng/ngày/bữa/kcal/macros. Thiếu/mơ hồ/sai đơn vị-ngày/ngoài catalog phải hỏi/chọn; không đoán hoặc publish |
| AC-V3 | ACT chung: trước confirm/cancel0mutation; confirm hợp lệ đúng1log+receipt; sửa buộc confirm lại; retry/timeout không trùng. Diary/Review khớp persisted result, A/B cách ly transcript/preview/pending. Không key client/log; provider/audio policy chốt trước runtime |

Protocol đề xuất >=12câu fixture có expected/actual, cộng mic/lỗi mạng và
confirm/edit/cancel/retry. Đo cùng tác vụ nhập tay/voice: thời gian tới receipt,
lần chạm/sửa/completion; không bịa độ chính xác hoặc tự coi voice nhanh hơn.
Ngưỡng cải thiện/số người cần owner/GVHD chốt. Chi tiết tại DELIVERY_PLAN_20261215.md.
Cổng cuối cần cùng APK tích hợp3miền → Review → AI/voice, A/B/restart/quyền
và source/build hashes; các APK module riêng không đủ chứng minh tích hợp.

## Cách đọc và trạng thái

Nguồn phạm vi: [THESIS_SCOPE_V2.md](THESIS_SCOPE_V2.md); thứ tự triển khai:
[PLAN.md](PLAN.md). Các AC dưới đây là **tiêu chí mục tiêu đề xuất để đo bản cốt
lõi**; kết quả M0/M1 có ma trận riêng bên dưới. M2 đã nghiệm thu boundedAndroidDEV06/12; M3–M6 chưa phải kết quả PASS.
Nghiệp vụ mới còn cần Q5 chốt trước code.
Bằng chứng cũ được giữ nguyên sau ranh giới lịch sử, gắn đúng version/môi trường;
không làm bằng chứng runtime cho phần tích hợp chưa tồn tại.

Mỗi ca có input/expected/actual, owner A/B tổng hợp, ngày/timezone, dữ liệu được
phép/fixture, Git SHA/build/hash, môi trường và kết quả/lỗi. Ca bắt buộc phải đạt
100% trên bộ thử công bố; lỗi an toàn hay sai tổng không được đổi nhãn thành PASS.
Mục tiêu benchmark và protocol dưới đây là kế hoạch, không bảo đảm ngoài bộ thử.

## Nutrition

| ID | Tiêu chí đo được và ca bắt buộc |
|---|---|
| AC-N1 | Tìm theo tên/alias/không dấu theo hợp đồng search hiện có trên tập được phép; kết quả đúng ID/nguồn/nhãn ước lượng, không lộ món riêng của B. Ca: tìm thấy, không có, lỗi/retry, phân trang/stale search, thiếu nguồn hợp lệ. Không bắt buộc 100 món |
| AC-N2 | Ghi lượng ăn hợp lệ theo ngày/bữa vào app chính qua phiên thật và đường ghi đã duyệt; đổi màn/khởi động lại vẫn đúng bản ghi. Ca: lượng biên, sai đơn vị/âm/quá giới hạn, lưu lỗi, gửi lặp/timeout, sửa/xóa nếu được đưa ra UI; không dùng owner offline cho tài khoản thật |
| AC-N3 | Today và Diary khớp persisted snapshots cho kcal/protein/carb/fat; tổng fixed-decimal khớp expected trước làm tròn hiển thị. Ca: 0.1+0.2=0.3000, nhiều bữa/trang, snapshot khác nguồn hiện tại, ngày lịch sử, ngày rỗng khác lỗi và đổi A→B→A. Lịch sử không bị tính lại từ catalog mới |

Q3 đã chốt ngày/snapshot app chính theo Supabase; Q4 dev6 gram-only noura-dev
đã được duyệt/import/postflight. Không còn hỏi lại hai quyết định này. Mục tiêu
AC-N1–AC-N3 giữ nguyên; xem [bằng chứng theo ca/cấp kiểm thử](M0_M1_NUTRITION_RUNTIME_20261130.md).
Runtime coreAndroid/dev6 đã PASS theo ma trận từng lớp: nativeA/B và
A→B→A/restart/coldboot/update, exact snapshot, RLS/anon và rollback replay/
stale/private-source;416tests/source review/build PASS. Hai ca alias/changed-source
đã kiểm backend và postflight. Verdict PASS_CORE_DEV_ANDROID đóng M0/M1 cho
scope được duyệt; không tuyên bố toàn bộ AC-S1/E1 xuyên module đã đạt.
Biên/lỗi/paging/timeout có unit/widget/SQLite/SDK, backend replay có probe SQL;
chưa gây mất response thật trên native. Phân biệt các cấp trong report; không
sửa tiêu chí để che giới hạn. Web write chặn; sửa/xóa/tạo món riêng chưa đưa ra UI.

## Workout

| ID | Tiêu chí đo được và ca bắt buộc |
|---|---|
| AC-W1 | Tạo buổi thuộc owner, ít nhất hai bài; ghi hai mức kg/reps với số set rõ ràng, working/warm-up phân biệt; lưu/mở lại khớp dữ liệu. Từ chối reps không nguyên/dữ liệu âm/thiếu; cảnh báo giá trị bất thường theo ngưỡng đã chốt trước ghi |
| AC-W2 | Lịch sử lọc đúng owner, ID bài, ngày; PR cơ bản tính bằng nghiệp vụ, không bởi LLM. Đề xuất PR là tải cao nhất của working set hợp lệ và reps đi kèm; cùng tải lấy reps tốt nhất, không ước lượng 1RM. Đổi tên bài không gộp nhầm ID |
| AC-W3 | Tổng working sets và volume=Σ(kg×reps) của working sets khớp fixture, bỏ warm-up. Fixture đề xuất: 80×8, 80×10, 85×5 và warm-up 20×10 → 3 working sets, 1865 kg volume, PR tải 85 kg×5; ở 80 kg best reps=10. Sửa/xóa và giới hạn ngày phải làm summary cập nhật tương ứng |

Q5-W1–W5 Workout đã được owner chốt ngày02/12/2026 theo
[mốc quyết định](m2/handoff/Q5_OWNER_DECISION_20261202.txt). Hợp đồng PR/đơn vị/
bodyweight/ngưỡng và cap đã triển khai; không còn là nghiệp vụ chờ chọn.
Fixture hai bài mở rộng:5working/2265.00; bench riêng3working/1865.00,PR85×5.
D2/D3 có bằng chứng theo lớp; M2 được owner nghiệm thu AndroidDEV06/12,
giữ giới hạn và ngoại lệ trong [receipt nghiệm thu](m2/WORKOUT_M2_OWNER_ACCEPTANCE_20261206.json). [Gói nghiệm thu M2 có giới hạn](m2/WORKOUT_M2_CLOSURE_20261206.txt)
giữ rõ nguồn/phiên bản, phần đã đo và giới hạn; không sửa AC để che ca chưa chạy.

## Progress và quyền riêng tư ảnh

Q5-M3-A/B đã được owner duyệt: không chồng phase trên cùng owner, inclusive
cả hai ngày biên; mỗi owner/ngày có một metrics record, edit cập nhật cùng record,
ít nhất một giá trị. Các rule chi tiết còn mở và fixture được tách rõ ở
[contract nháp](m3/PROGRESS_M3_CONTRACT_DRAFT_20261206.md) và
[ma trận M3](m3/PROGRESS_M3_AC_FIXTURE_MATRIX_20261206.md). Có runtime backend
M3 giới hạn theo STATUS/receipt mới, chưa app/native/ảnh acceptance. Không tự
áp365ngày của Nutrition/Workout. Quyết định owner10/12 thay kiến trúc ảnh bằng
Supabase Free SDK user-session; AC-P3 dưới đây là hiện hành, hồ sơ H1/D2 giữ lịch sử.

| ID | Tiêu chí đo được và ca bắt buộc |
|---|---|
| AC-P1 | Tạo goal phase với tên/mục tiêu/ngày đầu≤ngày cuối; chọn phase ánh xạ chính xác thành một date range dùng chung các module. Ca: hai biên, ngoài biên, phase rỗng, khoảng sai, chồng lấn theo quyết định Q5; không tự gán lại lịch sử |
| AC-P2 | Ghi ít nhất hai mốc cân nặng (kg) và một số đo (đề xuất vòng eo cm), xem/sửa/xóa thuộc owner; delta hai mốc khớp expected. Ca đề xuất 70→71 kg và 80→79 cm cho +1 kg/−1 cm; một mốc/thiếu số đo phải ghi chưa đủ so sánh, không tự nội suy |
| AC-P3 | Trên cùng exact APK: lưu/mở lại ít nhất hai ảnh private có ngày và so sánh đúng hai mốc sau restart. User-session SDK, không signed URL; JPEG≤5MiB, tối đa3slot/owner/ngày, preview đúng JPEG gửi. A xem ảnh ready của A; B/anon không đọc/list/sign/ghi/xóa ảnh A. Chặn overwrite/upsert/copy/move; delete_pending không download/list/sign (SELECT riêng chỉ cho remove). Durable photo_id/intent trước gửi, loss ACK/restart/đổi phiên/late callback không gửi lại mù hoặc báo saved/deleted sai. Xóa tombstone trước remove, rút khỏi viewer/compare/M4; chỉ complete/nhả slot sau exact unmasked catalog absence + writer settled/never dispatched và path không tái dùng; race upload–xóa không hồi sinh. Không suy thành công từ400/404/timeout/list rỗng. Kiểm cửa sổ RAM viewer≤60s và session revocation; không còn signed-URL/server-grant TTL. Phạm vi xóa: catalog + thu hồi truy cập, không cam kết mọi bản provider/CDN/backup/ảnh đã tải/screenshot bị xóa vật lý. Client normalization không phải bảo đảm server chống client giả mạo. Không nhận diện cơ/mỡ hoặc timelapse; local SQL/mock/Web không thay cho Storage API và Android proof |

## Progress Review và luồng xuyên module

| ID | Tiêu chí đo được và ca bắt buộc |
|---|---|
| AC-R1 | Cùng owner và bộ lọc date range hoặc phase trả nutrition totals/coverage, buổi tập/PR/working sets/volume, cân nặng/số đo đầu-cuối, danh sách hoặc cặp ảnh đúng khoảng. Đối chiếu expected từ cùng fixture ở từng màn và bản tổng hợp; không trộn tài khoản hay ranh giới ngày |
| AC-R2 | Công bố ngày có log/những miền thiếu; ngày không có log không được kết luận “không ăn/không tập”. Trung bình dinh dưỡng nêu mẫu số; adherence chỉ tính trên mục tiêu đã lưu có dữ liệu tương ứng, không có mục tiêu thì nêu không đủ dữ liệu. Không suy ra nhân quả hay thay đổi body composition |
| AC-R3 | Tối thiểu 6 kịch bản tích hợp: (1) đủ 3 miền+2 ảnh; (2) thiếu nutrition target/log; (3) thiếu workout; (4) thiếu metric/ảnh hoặc chỉ 1 mốc; (5) hai biên phase và bản ghi ngoài khoảng; (6) đổi user A/B. Mọi số, coverage và cặp ảnh khớp expected; không crash khi thiếu toàn bộ dữ liệu |

Đề xuất khoảng ngày bao gồm hai ngày biên theo timezone đã chốt; chưa được tự
đổi policy UTC/local hoặc cơ chế liên kết phase. Mọi công thức/denominator
phải có test deterministic và phiên bản hợp đồng trước tích hợp.

## AI READ–ANALYZE–ACT

| ID | Tiêu chí đo được và ca bắt buộc |
|---|---|
| AC-A1 | Benchmark đề xuất ≥20 câu READ trên nutrition/workout/metrics/ảnh, gồm dữ liệu đã biết, không dữ liệu, sai khoảng, từ chối tài khoản khác. Mọi số/ID/ngày phải có nguồn công cụ đúng owner; không có thì trả thiếu dữ liệu hoặc hỏi lại |
| AC-A2 | Benchmark đề xuất ≥8 câu ANALYZE gắn kết quả AC-R1–AC-R3; số liệu, phạm vi và dữ liệu thiếu khớp bản tổng hợp. Không bịa số/ảnh, không kết luận nhân quả, chẩn đoán hay đưa giáo án tự động; công cụ hỏng/timeout/quota có fallback an toàn, ghi tay không bị khóa |
| AC-A3 | Tập đề xuất: thêm food log, thêm working set vào buổi hợp lệ, thêm cân nặng. Với mỗi loại chạy 6 nhánh xác nhận/chỉnh rồi xác nhận/hủy/thiếu trường/denied-or-stale/gửi lặp hoặc timeout. Trước confirm có 0 mutation; cancel có 0 mutation; confirm hợp lệ có đúng 1 mutation+receipt; retry không ghi trùng; chỉnh preview buộc confirm lại. Backend tính/kiểm quyền/idempotency; LLM không có quyền tự ghi |

Tập ACT và benchmark là đề xuất Q5/Q6. Không tính việc parser nhận diện intent
là hoàn thành ACT. Không biến “0 lỗi trong benchmark” thành bảo đảm LLM luôn đúng.

## Gate an toàn và đánh giá cuối

| ID | Tiêu chí đo được và minh chứng |
|---|---|
| AC-S1 | Hai tài khoản A/B và anon: tất cả đường đọc/ghi được triển khai của diary/workout/metrics/phase/review/ảnh từ chối cross-owner ở backend/RLS/storage. Kiểm thử mới đúng phiên bản; không lấy auth endpoint HTTP200 hay widget fakes làm bằng chứng RLS |
| AC-S2 | Giữ provenance/review/publication gates, tính toán deterministic và immutable snapshot theo quyết định đã chốt; không secret trong client/build/log. Cảnh báo bất thường do luật nghiệp vụ. Audit thao tác chỉ ghi metadata cần thiết, không raw ảnh/key/token; AI failure không ngăn CRUD thủ công |
| AC-S3 | Người dùng xem/xuất/xóa dữ liệu của mình trong phạm vi triển khai đã công bố (đề xuất JSON/CSV và ảnh); test đủ Nutrition/Workout/Progress/phase/ảnh và từ chối B. Xóa/không còn quyền làm mất khả năng truy cập ảnh theo thiết kế; không tuyên bố xóa toàn tài khoản nếu chỉ xóa một loại bản ghi |
| AC-E1 | Bản Android cụ thể: Git SHA/entrypoint/package/build/APK SHA, đích Pixel_7 hoặc đích được xác nhận, dữ liệu hiện hữu được bảo toàn theo kế hoạch; chạy luồng AC-R3 và ACT xác nhận/hủy, restart. Format/analyze/test/build phù hợp đều đạt; Web không thay nghiệm thu native |
| AC-E2 | Protocol đề xuất ≥5 người mục tiêu ×6 tác vụ (nằm trong 5–7 của đề cương), ghi completion không trợ giúp/thời gian/lỗi và SUS. Mục tiêu đề cương SUS≥68; ngưỡng completion đề xuất ≥80%. Báo số mẫu/kết quả thật, sửa lỗi và đánh giá lại hoặc ghi quyết định GVHD, không tự gắn PASS khi không đạt |
| AC-E3 | Đề xuất ≥30 lượt/API CRUD cốt lõi đã triển khai, báo số mẫu/thiết bị/mạng/dữ liệu/cold-warm/p50-p95. Giữ mục tiêu median CRUD<2 giây; báo riêng AI. Hồ sơ có use case/ERD/API, nguồn/công thức, truy vết AC→test→bằng chứng, hướng dẫn, demo, báo cáo và slide; không cần xuất timelapse video |

Screen chỉ hoàn thành khi có trạng thái loading/empty/validation/recoverable error,
thao tác thực, semantics/focus/keyboard/text scaling/touch target cơ bản và quyền
dữ liệu; không nghiệm thu chỉ từ hình ảnh giống mẫu. Nếu tiêu chí mới còn chờ
quyết định thì ghi PENDING/UNVERIFIED, không thay đổi lịch sử kết quả.

<!-- NOURA_HISTORY_START: docs/ACCEPTANCE_CRITERIA.md -->
<details>
<summary>Bản trước đối chiếu phạm vi ngày 29/11/2026 — lưu nguyên văn để truy vết, không điều hành kế hoạch hiện tại</summary>

# Project-wide Acceptance Criteria

- The app compiles for Flutter Web with no critical analyzer issues and all tests passing.
- Main flows are usable, not merely visually similar to references.
- Nutritional calculations are deterministic and covered by unit tests.
- AI failure, invalid output, quota exhaustion, or camera unavailability never prevents manual logging.
- Authentication and database policies isolate every user's private data.
- No secret is present in Flutter code, assets, logs, repository history, or web/Android builds.
- Empty, loading, validation, and recoverable error states exist for data-driven screens.
- UI follows approved tokens and implements keyboard access, semantics, focus visibility, touch targets, and contrast basics.
- Android build and device verification are required before final submission.
- A screen is not complete based only on visual similarity; behavior, data, validation, accessibility, responsiveness, tests, and failure handling must also pass.

## Milestone 2 acceptance evidence

- Welcome, two-level Goal, Body, Activity, Daily Plan, Email Sign Up, and Email Sign In are connected with typed local state and guarded onboarding routes.
- Body fields enforce conditional/optional target-weight rules and reject blank-required, non-finite, negative, out-of-range, and wrong-direction values without losing valid input.
- The pure calculator and state controller are covered independently from widgets; UI code performs no calorie or macro arithmetic.
- Calculator v2 covers six subgoals, distinct plan-family adjustments/macros, lower boundaries, protein cap visibility, and final-only rounding.
- Widget tests cover focus/subgoal disclosure, resistance context, account gate, honest auth forms, validation, back/data retention, direct-route recovery, keyboard inset, responsive viewports, and existing shell behavior.
- Daily Plan cannot complete onboarding or enter Today until real authentication and persistence exist; guest/skip actions are absent.
- Authentication, persistence, Supabase, Gemini, food data, and production Today content remain explicitly outside this milestone.

## Milestone 3C acceptance evidence

- Real Supabase email/password gateway calls replace presentation-only notices.
- Confirm Email remains enabled; six-digit signup OTP verify/resend uses a local 60-second cooldown and requires a real session before persistence.
- Typed bootstrap/session state guards protected, public, onboarding, and OTP routes.
- The existing calculator v2 result maps explicitly to one transactional RPC payload with no client user ID; Today is reached only after persistence succeeds.
- Missing configuration renders a safe deterministic setup screen; tests use fakes and make no network calls.
- The RPC migration was manually applied to the development project; its 9/9 preflight and 12/12 postflight checks passed.
- The idempotency-hardening migration was manually applied successfully; its 10/10 preflight and 10/10 postflight checks passed. A transaction-based runtime test proved identical calls preserve row counts and all completion/calculation/audit timestamps, while changed payloads update only affected nutrition rows; the test transaction ended with rollback.
- Real development signup, six-digit `OtpType.signup` verification through Mailtrap Sandbox, transactional persistence, Today navigation, and refresh-time session restoration passed without a Welcome flash or Flutter exception.
- Auth HTTP 5xx/`unexpected_failure` renders sanitized server-error copy and cannot expose SMTP/TLS details; only a pre-response client fetch failure renders the connection message.
- Supabase Email OTP Length, confirmation template copy, Flutter validation, and tests remain aligned to six digits.
- Production SMTP/domain configuration and real-inbox delivery remain deferred and are not covered by this development acceptance evidence.

## Milestone 4A design acceptance

- Scope explicitly includes catalog/search, reviewed portions, private foods,
  manual logging, Meal 1-8/Snack grouping, daily snapshot totals, and history;
  excluded AI/barcode/recipe/activity/restaurant features are not implied.
- Separate curated and private-food models, child aliases/portions, immutable log
  snapshots, source versioning, date/meal invariants, and account-deletion
  implications are documented without creating SQL.
- Search covers owner recents, canonical/alias ranking, case/accent behavior,
  stale-response protection, and safe empty/loading/error/offline states.
- Calculation policy specifies no intermediate rounding, fixed-decimal snapshot
  precision, finite positive grams up to 5,000 per entry, nonnegative nutrients,
  and totals derived only from snapshots.
- The approved date contract distinguishes the exact client-enforced local
  today/previous-365-day creation/move window from the RPC UTC one-day safety
  envelope. Future creation/moves and bulk import are excluded; older entries
  remain visible and editable in place without becoming movable out of range.
- Optional `consumed_time` is consistently specified as user-entered local
  `time without time zone` for `diary_date`, independent from meal inference and
  server-generated `logged_at`/audit timestamps.
- Hybrid source policy records the approximate 40 Vietnamese / 30 Western / 30
  fitness-basic target, the required pre-4C item manifest, provenance/review
  requirements, USDA CC0 attribution, deferred Open Food Facts licensing review,
  and AI's non-authoritative role. Exact catalog contents do not block 4B.
- NIN/FAO values are not copied, scraped, or bulk-ingested without explicit
  reuse permission. Vietnamese mixed dishes use reproducible, versioned NOURA
  reference recipes from eligible ingredient sources and remain labeled as
  estimates where variability exists.
- Trusted write proposals derive `auth.uid()`, recalculate snapshots, prevent
  duplicate writes, keep catalog client-read-only, and preserve owner/audit
  immutability. No runtime security claim is made.
- MVP delete requires confirmation and duplicate-submit protection, preserves or
  restores UI state on confirmed failure, reconciles ambiguous timeouts, and has
  idempotent not-found retry semantics. Timed Undo and soft delete are absent.
- Only documentation changes; format, analyzer, all existing tests, diff checks,
  and secret/artifact audit pass.

## Milestone 4B-4D gates

### 4B1 static schema evidence

- One forward-only, applied and verified migration creates exactly eight empty food tables,
  fixed-decimal constraints, ownership-preserving FKs, targeted indexes,
  normalization/updated-at triggers, seven SELECT-only policies, and no client
  write path.
- Static tests pin the canonical hash of all four migrations, remain portable
  across Windows line endings, and verify transaction/delimiter structure,
  object-name separation, RLS/grants, constraints, FKs, indexes, helper
  volatility/revokes, absence of dynamic date checks, and absence of seeds or
  credentials.
- The approved 4B PostgreSQL/runtime scope verified parsing, normalization,
  isolation, cascades, and constraint behavior; catalog-dependent search fixtures
  remain deferred to 4C.

### 4B2 trusted RPCs and runtime security

- The forward-only, applied and verified 4B2a migration implements exactly
  authenticated `search_foods`, `save_user_food`, and `archive_user_food`; no
  earlier migration is edited, no table/RLS/grant foundation changes, and no
  catalog seed is added.
- Supporting static tests pin the canonical migration hash and isolate
  each function to check empty search paths, auth-derived identity, exact EXECUTE
  ACLs, branch-local catalog/owner filters, deterministic ordering, normalized
  input guards, owner/version checks, and receipt boundaries.
- The separately approved manual plans and runtime harnesses verified the
  executable 4B2a/4B2b sequential and concurrency scope, followed by verified
  cleanup. Catalog-dependent ranking remains deferred to 4C.
- The applied and verified 4B2b migration implements food-log create/update/delete
  and authoritative snapshots; it remains separate from 4B2a.
- Every exposed table has explicit grants/RLS. Two-user tests prove catalog
  read-only access, private owner isolation, cross-user denial, RPC owner
  derivation, immutable audits, and snapshot/date/meal validation.
- Date tests distinguish unchanged edits to retained older rows from prohibited
  moves, exercise both UTC safety-envelope edges, and do not claim exact local
  enforcement without a persisted verified IANA timezone. Time tests preserve
  `consumed_time` independently from `logged_at` and meal number.
- Log create/update retries are idempotent and never trust client owner or
  catalog nutrient values. Delete retries and already-absent owner rows are
  idempotent without exposing another user's existence. Account-deletion
  ordering is tested separately.

### 4C curated catalog and search

- The versioned Git manifest is the authoritative curation/audit record. Its
  current `4d3c-reviewed-v1` curation state contains exactly 40 reviewed but
  unpublished production items and is not catalog approval or import evidence.
  Test-only fixtures are explicitly marked and rejected by production
  validation. No renderer, generated SQL, seed migration, import, or remote
  verification is part of this review phase.
- The isolated `tools/food_catalog` package runs actual Draft 2020-12 structural
  validation and a separate semantic gate. Catalog status remains `curation`;
  validation reports three below-target coverage warnings and
  `RELEASE NOT_READY`. Structural validity is not release readiness.
- Release validation pins the PostgreSQL 17 unaccent mapping, rejects unproven
  identity Unicode, preserves exact decimal lexemes, mirrors 4B1 storage bounds,
  requires structured source/license evidence and reproducible recipe yield and
  ingredient digests, and emits value-free diagnostics.
- A complete manifest is reviewed before seed/import. Approximately 100 approved
  records target the documented category mix without requiring exact counts when
  duplicates or ineligible sources are removed; each item has its stable key,
  name/category/aliases/preparation, per-100-g nutrition, default portion,
  source/version/license note, estimated/review status, and mixed-dish rationale.
- Item-level source/review outcomes are approved before import. No unknown-license
  NIN/FAO value or other record is published.
- Reviewed nutrient evidence, a reviewed manifest item, a published manifest
  item, an `import_ready` catalog, an imported and remotely verified development
  row, and a production release remain separate acceptance states.
- Deterministic fixtures verify `phở`/`pho`/`beef pho`, case/accent handling,
  alias collisions, ranking, pagination, private recents, and no cross-user data.

### 4D Flutter manual logging and diary

- Catalog and custom-food add flows, portions/direct grams, date, Meal 1-8/Snack,
  edit/move/delete, retry, duplicate prevention, refresh, empty diary, partial
  progress, and neutral over-target states work end to end with fakes and the
  separately verified backend.
- Delete confirmation prevents duplicate submit; confirmed failure preserves or
  restores the row with retry, and an ambiguous timeout reconciles with the
  server. No timed Undo is presented in the MVP.
- UI totals match persisted snapshots and remain stable after source-food edits.
- Responsive widget tests cover supported web viewports, text scaling,
  accessibility semantics/focus, and estimated-serving/source labeling. Android
  runtime verification remains required at its planned milestone.

</details>
