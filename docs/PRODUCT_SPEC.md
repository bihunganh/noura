# Đặc tả sản phẩm NOURA — bản cốt lõi hiện hành

## Ưu tiên app15/12 — quyết định08/12/2026

[Kế hoạch mới](DELIVERY_PLAN_20261215.md) thay giả định tháng02. Điểm nhấn:
Review liên kết ăn uống, thành tích tập, metrics và ảnh cùng phase; AI giải thích
trên dữ liệu thật, báo thiếu. Ưu tiên voice giảm thao tác nhưng phải đo mới được
tuyên bố nhanh hơn. Đây là yêu cầu PLANNED, chưa phải implementation/nghiệm thu.

Voice đầu: thu tiếng Việt → transcript sửa được → trích ý định → backend chọn
một món được phép + gram/ngày/bữa → preview → sửa/xác nhận/hủy → ACT chung/receipt.
Thiếu/mơ hồ/sống-chín/ngoài catalog phải hỏi/chọn; không bịa lượng/nguồn/calories
hoặc publish món. Provider và audio-retention cần chốt trước runtime; không key
client/log hay raw audio trong receipt. Mic/lỗi mạng/quota có fallback nhập tay.
AC-V1–V3 bổ sung, không thay AC-A3/P3. Nhiều món, voice Workout/metrics không là
lát voice đầu; ảnh món ăn không là cam kết15/12, khác ảnh Progress bắt buộc.

## Quyền điều hành và mục tiêu

Phạm vi theo quyết định chủ dự án ngày 29/11/2026 và đối chiếu đề cương tại
[THESIS_SCOPE_V2.md](THESIS_SCOPE_V2.md). **Nutrition, Workout, Progress và AI
đều thuộc sản phẩm đồ án**. Progress Review liên kết chúng theo owner, date range
và goal phase là đóng góp cốt lõi. Phần đặc tả trước đây được lưu nguyên ở cuối,
không còn điều hành các mệnh đề English-only, nutrition-only hay hạn tháng 11.

Người trưởng thành tự theo dõi gym/kháng lực; tiếng Việt, kg/g/kcal (số đo cm),
Android là nền tảng chính, Web hỗ trợ. Bản cốt lõi mô tả điều đã ghi nhận, không
chẩn đoán, kê chương trình, suy ra % mỡ/khối lượng cơ hay cam kết kết quả.

## Hành vi người dùng phải có

| Phần bắt buộc | Hành vi cốt lõi | Tiêu chí |
|---|---|---|
| Nutrition | Tìm món từ tập được phép, nhập gram/serving đã có, lưu nhật ký theo ngày/bữa, xem calories và ba macro; hiển thị nguồn/ước lượng | AC-N1–AC-N3 |
| Workout | Tạo buổi cơ bản, chọn/định danh bài, ghi kg/reps/sets, phân biệt working/warm-up, xem lịch sử và PR cơ bản | AC-W1–AC-W3 |
| Progress | Tạo goal phase; cân nặng và một số đo; ảnh riêng tư và so sánh hai mốc có ngày | AC-P1–AC-P3 |
| Progress Review | Một bộ lọc owner/date range hoặc phase cho dữ liệu Nutrition, Workout, Progress và ảnh; báo độ phủ và dữ liệu còn thiếu | AC-R1–AC-R3 |
| AI | READ dữ liệu thật, ANALYZE bản tổng hợp nghiệp vụ và ACT tiêu biểu qua preview → user confirmation → execute → receipt | AC-A1–AC-A3 |

Các ID trên được định nghĩa duy nhất ở
[ACCEPTANCE_CRITERIA.md](ACCEPTANCE_CRITERIA.md); phụ thuộc và đầu ra ở
[PLAN.md](PLAN.md), trạng thái có chứng cứ ở [STATUS.md](STATUS.md).
Đây là yêu cầu mục tiêu, không khẳng định UI hay backend đã triển khai.

## Ranh giới nghiệp vụ và AI

Backend/nghiệp vụ xác định tính nutrition từ nguồn được phép, snapshot/tổng,
PR/volume, bộ lọc và quyền owner. LLM chỉ dùng công cụ allowlist có đầu vào/
đầu ra kiểm tra được; không nhận service key, không tự quyết phép tính/kiểm quyền
hay lưu trữ. READ chỉ thấy dữ liệu caller được quyền xem. ANALYZE dẫn số liệu từ
Progress Review, nêu khoảng ngày và thiếu dữ liệu, không tự bịa phần thiếu.

ACT đề xuất ba nhóm cốt lõi: thêm food log, thêm working set vào buổi hợp lệ,
thêm cân nặng. Tập cuối cần chốt Q5; không ngầm mở mọi CRUD. Trước ghi phải có
preview đã giải quyết tham chiếu, dữ liệu bắt buộc và đơn vị; người dùng được sửa,
xác nhận hoặc hủy. Sửa preview phải xác nhận lại. Backend kiểm quyền, validation,
stale version và idempotency, chỉ rồi mới thực thi và trả receipt. Thiếu dữ liệu,
timeout/AI lỗi/quota hoặc công cụ không được phép phải cho phục hồi an toàn;
ghi tay vẫn dùng được. Không tự gửi lại thao tác có kết quả chưa rõ.

## Dữ liệu, riêng tư và điều kiện demo

Giữ nguyên deterministic calculations, snapshot/provenance/review, RLS,
storage private mặc định, URL ký có hạn, quyền xem/xuất/xóa theo phạm vi công bố,
xác nhận thao tác và kiểm thử hai tài khoản. Không đưa private key vào client.
Q3 Nutrition đã chốt: app chính theo Supabase, ngày local hôm nay tới 365 ngày trước,
server giữ UTC envelope; lịch sử dùng snapshot, sửa món/lượng tạo snapshot mới
từ nguồn đang chọn. Pilot SQLite giữ hợp đồng riêng. Chức năng sửa/xóa khi đưa
ra UI phải giữ quy tắc đã duyệt; không hạ gate an toàn để rút ngắn scope.
M3 không tự kế thừa cửa sổ365ngày. Đọc approval/contract M3 mới nhất;
[draft06/12](m3/PROGRESS_M3_CONTRACT_DRAFT_20261206.md) là checkpoint cũ,
không đưa rule đã duyệt sau đó về trạng thái chưa chốt.

Không đặt mốc 100 món làm điều kiện phát triển/demo module khác. Canonical40
reviewed/unpublished giữ nguyên. Owner đã duyệt riêng sáu món gram-only trên
noura-dev; import và postflight đúng tập đã xong, không alias/portion mới,
ô gram trống. [Chính sách có phiên bản](FOOD_CATALOG_M1_GRAM_ONLY_V1.md) và
[báo cáo hiện hành](M0_M1_NUTRITION_RUNTIME_20261130.md) tách dữ liệu được phép
khỏi fixture tổng hợp. Không suy ra quyền publish cả40 hoặc production.

Android đã có luồng Add/search/preview-confirm/log và Today/Diary thật. Web đọc
được nhưng tạm chặn ghi vì chưa có durable pending store; đây là giới hạn triển
khai, không phải thay đổi mục tiêu hay bỏ kiểm thử quyền/native của M1.
M0/M1 coreAndroid/dev6 đã được nghiệm thu ngày30/11 bằng verdict độc lập;
[quyết định và scope](ai/evidence/m0-m1-runtime-20261130.acceptance.json).
Không suy ra các module hoặc quyền xuyên miền chưa có đã hoàn thành.

## Hướng sau đồ án và đối chiếu còn mở

Wearable, Apple Health/Health Connect, barcode, tích hợp nhà hàng, giáo án tự động,
huấn luyện cá nhân, phân tích ảnh nâng cao và timelapse video không là gate chính.
Recipe nhiều nguyên liệu, lịch/template đầy đủ, RPE/RIR/rest timer nâng cao,
nhận diện ảnh bữa ăn và social/achievements không chặn bản cốt lõi. Các khác biệt
F03/F05/F06/F09/F12 cần GVHD xác nhận như bảng scope; không tuyên bố đã sửa đề
cương được duyệt. Không chuyển Workout, Progress hoặc AI thành hướng mở rộng.

## Điều kiện thành công

Luồng tích hợp có đủ ba miền dữ liệu và ảnh đúng phase, số liệu tái hiện được,
AI giải thích cùng số liệu và thao tác chỉ xảy ra sau xác nhận; bộ ca an toàn
không có truy cập chéo/ghi trước xác nhận. Android cần nghiệm thu bản cụ thể
có provenance build. Usability/hiệu năng phải đo và báo cả hạn chế; hạn app
15/12/2026, sau đó tập trung quyển; ngày bảo vệ cụ thể chưa rõ. Không coi build Web hay số lượng test là hoàn
thành sản phẩm. Cập nhật phạm vi này chỉ sửa tài liệu, không cấp thêm quyền
runtime, database, catalog, dependency hay phát hành.

<!-- NOURA_HISTORY_START: docs/PRODUCT_SPEC.md -->
<details>
<summary>Bản trước đối chiếu phạm vi ngày 29/11/2026 — lưu nguyên văn để truy vết, không điều hành kế hoạch hiện tại</summary>

# Product Specification

## Current authority: approved graduation scope (2026-11-22)

The owner confirmed that the university-approved proposal is the delivery scope,
with submission approximately February 2027. [THESIS_SCOPE_V2.md](THESIS_SCOPE_V2.md)
is the current scope and acceptance map. It supersedes the English-only,
nutrition-only MVP priority and November 2026 deadline below. Those sections
remain historical context; they must not exclude the approved workout, body
progress, goal-phase, Progress Review or cross-module AI work from planning.
The graduation UI targets Vietnamese and kg/g/kcal. International foods remain
valid catalog coverage. Android is the primary delivery platform, using an
emulator for development acceptance; Web supports iteration.

This changes planning, not implementation claims or authorization for database,
security, catalog publication or release operations. Existing food/calculation
contracts remain in force until separately reviewed amendments.

## Vision and users

NOURA is an English-language health and fitness companion for international users who want practical nutrition awareness and understandable progress feedback without clinical or extreme bodybuilding language. Vietnamese food coverage is a product differentiator, not the complete scope of the food database.

The long-term product may include Nutrition, Body Progress, Activity, Strength, Achievements, Progress Media, and AI Insights. These remain separate bounded modules rather than one combined goal model.

## Problems

Food logging is slow; serving sizes are confusing; regional foods are underrepresented; image estimations hide uncertainty; and disconnected weight records make progress difficult to understand.

## MVP features

The current Nutrition MVP begins with nutrition onboarding, a deterministic daily calorie and macro plan, and an email-authentication foundation. Planned MVP increments add account persistence, food logging/search, weight progress, and AI food-image recognition with explicit review and correction.

Nutrition onboarding distinguishes weight-management goals from muscle/body-composition nutrition goals. It may collect resistance-training frequency as context, but it does not prescribe or record workouts.

## Current Nutrition MVP non-goals

Activity/workout tracking, walking/running/cycling records, strength logs, personal records, achievements, progress photos/video, social networking, smartwatch support, GPS tracking, AI fitness coaching, diagnosis or clinical nutrition claims, and a separate admin dashboard are not implemented in the current patch. Some are long-term planned modules, not current runtime scope.

## Milestone 4 food-logging scope

Food logging remains nutrition-first and includes a small international curated
catalog with stronger Vietnamese coverage, accent/alias-aware search, reviewed
portions, private user-created foods, Meal 1-8 plus Snack grouping, immutable
nutrition snapshots, owner-scoped diary history, and deterministic daily totals.

The initial target is approximately 100 foods: about 40 Vietnamese, 30 common
Western, and 30 fitness-oriented staples/basic ingredients. This is a practical
MVP set, not a comprehensive food database. Catalog values require provenance
and review; mixed-dish nutrition and household portions are visibly estimated.

Milestone 4 does not add AI recognition, barcode scanning, recipes, restaurants,
activity-calorie adjustment, workouts, micronutrient recommendations, social
features, or a production food API. The detailed contract is in
`FOOD_LOGGING_SPEC.md` and `FOOD_DATA_STRATEGY.md`.

## Success criteria

- The critical flows are usable end to end with account-isolated online data.
- Manual food logging remains usable whenever AI fails.
- Nutrition calculations have deterministic automated tests.
- AI evaluation reports detection, matching, and correction outcomes on the defined benchmark.
- Web works throughout development and Android is verified before submission.

## AI limitations and privacy

Meal images cannot reliably reveal weight, hidden oil, sugar, sauces, or ingredients. AI output is an editable estimate, not medical advice or verified nutrition. Collect only data required for the feature, explain image processing, enforce per-user authorization, minimize retention, allow deletion, and never expose private service keys to clients.

## Delivery constraints

One developer must deliver by November 2026. Development is web-first for fast iteration; Android is the final primary platform and is deferred until its planned milestone.

</details>
