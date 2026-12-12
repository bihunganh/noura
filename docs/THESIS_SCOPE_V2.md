# Phạm vi đồ án NOURA — bản cốt lõi ngày 29/11/2026

## Quyết định mới nhất — 08/12/2026

Owner chốt app cốt lõi **15/12/2026**, bảo vệ bắt đầu tháng01/2027 theo owner,
chưa có ngày cụ thể. Ưu tiên **Progress Review theo cùng giai đoạn + giọng nói
có xác nhận**; giữ Nutrition/Workout/Progress/AI, ảnh riêng tư và gate đã duyệt.
[DELIVERY_PLAN_20261215.md](DELIVERY_PLAN_20261215.md) thay lịch13tuần/tháng02.
Voice đầu: một food log từ tập được phép; ảnh món ăn không phải cam kết mới.
Khác biệt đề cương vẫn cần xác nhận học thuật; không coi GVHD đã duyệt mọi chi tiết.
Quyết định kế hoạch không cấp quyền DEV/SQL/Storage/device hay nghiệm thu.

## Thẩm quyền và nguồn đã đọc

Quyết định trực tiếp mới nhất của chủ dự án ngày 29/11/2026 chốt **đủ bốn phần
Nutrition, Workout, Progress và AI**, với Progress Review là chức năng tích hợp
bắt buộc. Tối ưu độ sâu trong từng phần; không đưa ba phần sau ra ngoài sản phẩm.
Đây là phạm vi triển khai đã được chủ dự án chốt, không phải bằng chứng mọi
điều chỉnh chi tiết đã được GVHD phê duyệt lại.

Đã đọc bản `NOURA_De_cuong_DATN_hoan_chinh.docx` do chủ dự án cung cấp tại
`C:/Users/naru miner/OneDrive/Documents/`, SHA256
`9719cc640be297edba10216748f1a5114a88c19ba51032983e0360c6ed05b8c2`.
Đề cương được chủ dự án xác nhận đã duyệt; không sửa file gốc. Đối chiếu các mục
“Các mục tiêu chính”, F01–F16, tiêu chí nghiệm thu, kết quả và 14 tuần tương đối.

| Tài liệu đang điều hành | Vai trò |
|---|---|
| Chỉ dẫn trực tiếp mới nhất + đề cương gốc đã duyệt | Mục tiêu, ưu tiên và những khác biệt cần xác nhận học thuật |
| [THESIS_SCOPE_V2.md](THESIS_SCOPE_V2.md) | Phạm vi hiện tại, ánh xạ F01–F16, giới hạn và quyết định còn mở |
| [PRODUCT_SPEC.md](PRODUCT_SPEC.md) | Hành vi sản phẩm cốt lõi, ranh giới AI/nghiệp vụ và dữ liệu |
| [PLAN.md](PLAN.md) | M0–M6, phụ thuộc, rủi ro, thời gian giả định và minh chứng |
| [ACCEPTANCE_CRITERIA.md](ACCEPTANCE_CRITERIA.md) | Tiêu chí đo được; tiêu chí tương lai không phải kết quả đã đạt |
| [STATUS.md](STATUS.md), [ai/CURRENT_STATE.md](ai/CURRENT_STATE.md) | Sự thật có nguồn, đang làm, kế hoạch và chưa kiểm chứng |
| [DECISIONS.md](DECISIONS.md) | Nhật ký quyết định; thêm quyết định mới, không viết lại lịch sử |
| [AI_PROJECT_BOARD.json](AI_PROJECT_BOARD.json) | Bản tóm tắt milestone cho dashboard; không phải bằng chứng thực thi |
| [SECURITY.md](SECURITY.md), hợp đồng food/calculator/catalog hiện có | Giữ nguyên an toàn, RLS, nguồn dữ liệu, snapshot, xác nhận và gate |

Phần nằm sau `NOURA_HISTORY_START` trong các tài liệu hỗn hợp được giữ nguyên
để truy vết. Các heading cũ “current/active”, November deadline, English-only,
nutrition-only hay milestone nhận diện ảnh không thay thế phần hiện hành ở đầu.

## Mục tiêu tổng quát

Xây dựng và đánh giá ứng dụng di động NOURA liên kết dữ liệu dinh dưỡng, tập
luyện kháng lực và tiến trình cơ thể theo cùng người dùng, khoảng thời gian
và goal phase. Progress Review tổng hợp đa chiều và chỉ ra dữ liệu thiếu;
AI giúp truy xuất, giải thích và đề xuất một số thao tác có kiểm soát qua
READ–ANALYZE–ACT. Người dùng xác nhận trước khi backend thực thi.

Đóng góp trọng tâm là mô hình dữ liệu xuyên miền, Progress Review cùng giai đoạn
và tương tác AI có kiểm soát; không tuyên bố mỗi chức năng tracking là mới.
Người dùng trưởng thành tự theo dõi; giao diện tiếng Việt, kg/g/kcal, Android
chính, Web hỗ trợ phát triển. Không chẩn đoán, kê chế độ/giáo án, suy ra tăng cơ,
giảm mỡ hay quan hệ nhân quả từ số liệu/ảnh quan sát.

## Bản cốt lõi bắt buộc

| Thành phần | Mục tiêu cụ thể và ranh giới | Tiêu chí chuẩn |
|---|---|---|
| Nutrition | Tìm món từ tập được phép, ghi lượng ăn theo ngày/bữa, calories và protein/carb/fat từ snapshot; mục tiêu dinh dưỡng có nguồn/nhãn ước lượng | AC-N1–AC-N3 |
| Workout | Tạo buổi tập cơ bản, bài tập, working/warm-up set, kg/reps/sets; lịch sử, PR cơ bản và tổng working sets/volume để tổng hợp | AC-W1–AC-W3 |
| Progress | Goal phase có ngày đầu/cuối; cân nặng và ít nhất một số đo (đề xuất vòng eo, cm); ảnh riêng tư và so sánh hai mốc | AC-P1–AC-P3 |
| Progress Review | Cùng owner/date range/phase: nutrition, buổi tập/PR/volume, biến đổi cân nặng/số đo và ảnh đúng giai đoạn; nêu độ phủ/dữ liệu thiếu | AC-R1–AC-R3 |
| AI | READ dữ liệu thật; ANALYZE giải thích bản tổng hợp nghiệp vụ; ACT tiêu biểu cho food log, workout set, cân nặng với preview/chỉnh sửa/xác nhận/hủy/receipt | AC-A1–AC-A3 |
| An toàn và đánh giá | Backend tính toán/kiểm quyền/ghi dữ liệu, RLS/storage riêng tư, cảnh báo bất thường, xuất/xóa theo phạm vi công bố, kiểm thử Android và đánh giá người dùng | AC-S1–AC-S3, AC-E1–AC-E3 |

Logic tính toán, truy vấn có quyền và lưu dữ liệu thuộc backend/nghiệp vụ xác
định. LLM chỉ phân tích ý định và diễn giải kết quả công cụ; không tự chọn owner,
tự tính nutrition facts/PR, tự sửa dữ liệu hay được cấp quyền ghi tự do.
ACT: retrieve → validate → preview → edit/confirm/cancel → backend revalidate
→ execute → receipt; thay đổi nội dung sau preview phải xác nhận lại.

Wearable, Apple Health/Health Connect, barcode, nhà hàng, giáo án tự động,
huấn luyện cá nhân, phân tích ảnh nâng cao và timelapse video **không thuộc
tiêu chí nghiệm thu chính**. Nhận diện ảnh bữa ăn, social/achievements, template
và lịch nâng cao, recipe nhiều nguyên liệu, RPE/RIR/rest timer nâng cao cũng
không được dùng để trì hoãn luồng cốt lõi; những khác biệt với đề cương phải
được ghi trong đối chiếu dưới đây, không coi là GVHD đã duyệt bỏ.

## Đối chiếu yêu cầu đề cương F01–F16

| ID gốc | Bao phủ trong bản cốt lõi / phần chưa đưa vào gate chính |
|---|---|
| F01 | Giữ tài khoản/hồ sơ/mục tiêu/đơn vị và thao tác dữ liệu thuộc chủ; AC-S1, AC-S3 |
| F02 | Giữ tìm món/gram/bữa/nhật ký/tổng ngày; AC-N1–AC-N3 |
| F03 | Recipe nhiều nguyên liệu và UX món cá nhân không nằm trong gate chính mới; đề cương vẫn yêu cầu, cần GVHD xác nhận điều chỉnh |
| F04 | Giữ mục tiêu đã lưu, nguồn/ước lượng; không đổi calculator hiện có |
| F05 | Giữ tạo buổi cơ bản; template tái dùng và xếp lịch đầy đủ chưa nằm trong gate chính, cần GVHD xác nhận độ bao phủ |
| F06 | Giữ exercise/kg/reps/sets và phân biệt working/warm-up; RPE/RIR, ghi chú, nghỉ là phần độ sâu giảm, cần xác nhận học thuật |
| F07 | Giữ lịch sử, PR cơ bản, volume/working sets và lọc giai đoạn; không thêm e1RM hay tối ưu chương trình |
| F08 | Giữ cân nặng, ít nhất một số đo, sửa/xóa và so sánh hai mốc; biểu đồ nhiều chỉ số không là điều kiện chặn |
| F09 | Giữ ảnh riêng tư, ngày chụp và so sánh hai mốc; căn khung/ba góc/timeline nâng cao/timelapse không là gate chính; GVHD cần xác nhận giảm độ sâu |
| F10 | Giữ READ xuyên Nutrition/Workout/Progress; AC-A1 |
| F11 | Giữ ANALYZE có nguồn, dữ liệu thiếu và giới hạn diễn giải; AC-A2 |
| F12 | Giữ ACT tiêu biểu có xác nhận, không yêu cầu ACT lịch tập/timelapse; AC-A3; cần chốt tập thao tác trình diễn |
| F13 | Giữ cảnh báo đầu vào bất thường trước ghi; ngưỡng còn phải chốt, không giao LLM quyết định |
| F14 | Giữ xem/xuất/xóa dữ liệu cá nhân trong phạm vi triển khai đã công bố, gồm ảnh; không âm thầm bỏ quyền riêng tư |
| F15 | Giữ goal phase với ngày đầu/cuối, mục tiêu/ghi chú và liên kết theo thời gian; AC-P1 |
| F16 | Giữ Progress Review cả ba miền và ảnh theo cùng giai đoạn, báo thiếu dữ liệu; AC-R1–AC-R3 |

Tối ưu phạm vi không sửa hồi tố hợp đồng/gate. Canonical40 giữ 40 reviewed/
0 published và nguyên hash. Owner đã duyệt riêng dev6 gram-only cho noura-dev;
import/postflight đã xong, không alias/portion mới, không quyền production hoặc
publish cả40. [Chính sách](FOOD_CATALOG_M1_GRAM_ONLY_V1.md) và
[kiểm chứng M0/M1](M0_M1_NUTRITION_RUNTIME_20261130.md) ghi giới hạn cụ thể.
Không cần đủ 100 món để làm module khác; M1 vẫn phải qua AC/quyền/native.

## Quyết định đã chốt và phần còn cần chủ dự án hoặc GVHD chốt

- **Q1 — cập nhật08/12:** hạn app15/12/2026 đã chốt, bảo vệ bắt đầu tháng01/2027
  theo owner. Ngày bảo vệ/quyển cụ thể và capacity giờ/ngày chưa rõ. Lịch13tuần
  tháng02 hết hiệu lực; DELIVERY_PLAN_20261215.md ghi giả định/rủi ro, không hứa chắc.
- **Q2 — GVHD:** ghi nhận bản cốt lõi so với F03/F05/F06/F09/F12 và phần timelapse
  trong kết quả/tiến độ gốc. Chủ dự án đã chốt hướng triển khai; xác nhận học thuật
  cho những khác biệt này còn thiếu, không yêu cầu duyệt lại cả bốn module.
- **Q3 — ĐÃ CHỐT bởi owner:** app chính theo Supabase/FOOD_LOGGING_SPEC: ngày local
  hôm nay tới 365 ngày trước; server giữ UTC envelope bảo vệ. Lịch sử giữ snapshot;
  sửa món/lượng tạo snapshot mới từ nguồn đang chọn. Pilot SQLite giữ hợp đồng riêng.
- **Q4 — ĐÃ DUYỆT VÀ ÁP DỤNG cho dev6:** sáu món được review, gram-only, ô lượng
  trống trên noura-dev; không alias/portion mới, canonical40 không đổi. Không suy
  ra quyền dữ liệu khác/production; receipt import riêng giữ nguyên.
- **Q5 — cập nhật theo quyết định owner:** Workout W1–W5 đã chốt/triển khai và
  nghiệm thu bounded Android DEV; M3 đã chốt không phase overlap inclusive và
  một metrics record/owner/ngày, edit cập nhật cùng record. Rule M3 chi tiết đọc
  approval/contract mới nhất trong docs/m3 và chatM3; draft06/12 là checkpoint cũ,
  không phủ định quyết định đã duyệt sau đó. Phần thực sự chưa duyệt mới cần chốt.
  Tập ba ACT vẫn là đề xuất cho M5; không xem toàn bộ Q5 đã hoàn tất.
- **Q6 — GVHD/chủ dự án:** số người đánh giá và protocol đo. Đề xuất tối thiểu
  5 người × 6 tác vụ; giữ mục tiêu đề cương SUS ≥68 và median CRUD <2 giây.

Mâu thuẫn applied-state giữa README Supabase/BACKEND_SCHEMA là lịch sử cần
đọc cùng bằng chứng mới: metadata 11 bảng và sáu function body food RPC đã đối
chiếu remote. Không khẳng định mọi migration lịch sử đã đồng nhất. Khác biệt
SQL/SQLite đã được Q3 giải quyết cho đường tích hợp; giữ hai hợp đồng riêng.
NativeA/B và các probe quyền/exactsnapshot/replay đã có minh chứng mới;
M0/M1 đã ACCEPTED_CORE_DEV_ANDROID qua phản biện cuối theo đúngscope dev6.
Không coi lựa chọn hợp đồng/import hoặc sốtest riêng lẻ là đủ; report/acceptance
receipt ghi từng cấp kiểm thử và giới hạn, không phải hoàn thành cả đồ án.

<!-- NOURA_HISTORY_START: docs/THESIS_SCOPE_V2.md -->
<details>
<summary>Bản trước đối chiếu phạm vi ngày 29/11/2026 — lưu nguyên văn để truy vết, không điều hành kế hoạch hiện tại</summary>

# NOURA graduation scope v2

Confirmed directly by the owner on 2026-11-22: the proposal has supervisor
approval; delivery is approximately February 2027; prioritize that proposal;
use separate AI developer/reviewer sessions. The owner reports Supabase is
running and Android testing uses an emulator. These are owner-reported facts,
not a new remote/schema or native-device verification.

## Product and contribution

Nutrition, resistance-training performance and body progress link by user,
date range and goal phase. Progress Review summarizes these domains together,
states missing data and does not infer causation or muscle/fat measurements.
The assistant retrieves and analyzes real records; proposed writes follow
preview -> edit/confirm/cancel -> server validation -> receipt.
Adults tracking their own progress are the target. Monitoring is in scope;
diagnosis, clinical nutrition, exercise prescription and photo body-fat
estimation are excluded. Vietnamese UI; kg/g/kcal; Android primary, Web useful
for iteration. Running/swimming/boxing, wearables, social features and advanced
program optimization are later product directions, not this delivery's default.

## Approved requirement map

| ID | Required graduation behavior | Verified implementation on takeover |
|---|---|---|
| F01 | Account, profile, goals, units and owner data controls | Auth/onboarding/profile foundation; controls incomplete |
| F02 | Search, quantity/serving, meal diary and daily totals | Separate Android debug diary; main-app integration pending |
| F03 | Reusable personal foods and ingredient recipes | Backend custom-food contracts; complete recipe UX pending |
| F04 | Saved nutrition target with source/estimate disclosure | Calculator v2/onboarding foundation |
| F05 | User-created workout templates and schedule | Pending |
| F06 | Exercise/session/set/rep/load, warm-up vs working set, optional RPE/RIR | Pending |
| F07 | Exercise history, PR, volume load, working sets, period comparisons | Pending |
| F08 | Editable weight/measurements and trends | Pending |
| F09 | Private front/side/back photos, comparison, timeline and timelapse | Pending |
| F10 | AI READ of actual nutrition/workout/progress data | Pending |
| F11 | AI ANALYZE with bounded date range and missing-data handling | Pending |
| F12 | AI ACT with preview, confirmation and idempotent execution | Pending |
| F13 | Unusual-input warning before save | Pending across workout/history |
| F14 | Export/delete personal data in declared implementation scope | Pending |
| F15 | Goal phases with dates and linked records | Pending |
| F16 | Progress Review joining nutrition, training, metrics and photos | Pending |

These labels are not task authorizations or claims of runtime acceptance.
Food-image recognition is a documented product direction; its priority must not
displace the approved F10-F12/F16 cross-domain contribution. Any actual scope
reduction needs an explicit owner/supervisor decision.

## Acceptance and evaluation

- Deterministic expected results for food conversions, totals, PR, volume and
  date/phase filtering; record rounding rules.
- Account and private-photo isolation enforced at database/storage boundaries;
  authorized signed URLs and deletion behavior tested.
- AI READ/ANALYZE use known-data/no-data scenarios. ACT tests cover edit, cancel,
  missing fields, unusual values, retry/duplicate confirmation and denied access.
- Progress Review agrees with a known dataset and identifies missing dimensions.
- Target users perform 5-7 tasks; report completion and SUS (proposal target >=68).
- Measure median core CRUD latency (proposal target <2s) separately from AI/video
  latency, with the tested environment and sample sizes reported.
- Fresh Android emulator acceptance, setup/user guide, demo, report and defense
  material are deliverables. Host/widget tests cannot stand in for device evidence.

## Delivery sequence to refine against the exact submission date

1. Late November: stable checkpoint, bounded two-session workflow, catalog test
   diagnosis and a verified Android test target. Resolve backend contract/apply
   evidence before authorizing backend changes.
2. December: nutrition flow in the main app, then workout templates/logging and
   deterministic performance summaries. Keep small end-to-end slices.
3. January: goal phases, metrics/private photos, basic timelapse and Progress
   Review; then AI READ/ANALYZE/ACT against those working capabilities.
4. Reserve at least the final two weeks before submission for integration,
   permissions/usability/performance evaluation, fixes, report and demo.

This is a planning envelope, not a delivery guarantee. The exact February date
and weekly availability remain scheduling inputs. Do not wait for a perfect or
huge catalog before demonstrating the cross-domain contribution, and do not
waive existing import/publication/provenance gates to accelerate it.

</details>
