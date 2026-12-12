# NOURA — kế hoạch chốt app cốt lõi ngày 15/12/2026

## Quyền điều hành và cách đọc

Chủ dự án chốt ngày 08/12/2026: hoàn tất app cốt lõi vào **15/12/2026** để
chuyển trọng tâm sang báo cáo quyển; bảo vệ bắt đầu trong **tháng 01/2027**
theo thông tin chủ dự án, chưa có ngày bảo vệ cụ thể. Mốc này thay thế giả định
tháng 02/2027 và lịch 13 tuần trong kế hoạch cũ. Đây là mục tiêu bàn giao,
không phải bảo đảm tiến độ hoặc bằng chứng tính năng đã hoàn thành.

Giữ đủ Nutrition, Workout, Progress, Progress Review và AI READ–ANALYZE–ACT.
Ưu tiên sản phẩm: **Progress Review theo cùng giai đoạn + nhập liệu giọng nói
có kiểm soát**. Không tự bỏ ảnh Progress, quyền riêng tư hoặc các AC đã chốt
để đổi lấy giọng nói. Không triển khai đồng thời nhận diện ảnh món ăn như một
cam kết mới; ảnh món ăn chỉ là hướng sau, khác ảnh riêng tư trong Progress.

Thứ tự nguồn: chỉ dẫn mới nhất của chủ dự án/đề cương được duyệt → tài liệu này
(deadline, ưu tiên, lịch và điều phối) → PRODUCT_SPEC/ACCEPTANCE_CRITERIA
(hành vi/gate) → STATUS và receipt từng lát (kết quả). Những mô tả cũ bị xung đột
không điều hành deadline hay trạng thái hiện tại. Giữ nguyên báo cáo, receipt,
manifest/pins và bằng chứng lịch sử; không sửa chúng cho giống lịch mới.

## Điểm nổi bật và kịch bản demo

NOURA giúp người tập ghi nhật ký nhanh và xem lại một giai đoạn bằng cách đặt
ăn uống, thành tích tập, cân nặng, số đo và ảnh cạnh nhau. AI truy xuất/giải thích
dữ liệu thật, nêu phần thiếu; thao tác ghi phải qua xem trước và xác nhận.
Đây là trọng tâm đồ án, chưa phải tuyên bố độc nhất thị trường.

Demo mục tiêu: chọn goal phase → xem tổng hợp ba miền và hai ảnh đúng khoảng →
hỏi AI về bản tổng hợp → nói một yêu cầu ghi dinh dưỡng → sửa/xác nhận hoặc hủy →
xem nhật ký và Review cập nhật đúng. Ngày thiếu log không có nghĩa không ăn/tập;
không suy ra nhân quả, tăng cơ/giảm mỡ hoặc % mỡ từ dữ liệu/ảnh quan sát.

## Baseline được kiểm tra ngày 08/12 — không nâng trạng thái

- Runtime/dashboard: C:/dev/noura-m2-workout-20261202-151651-verified,
  nhánh feat/ai-workflow-v2, HEAD baa327057527ba9c3648e0a270e02e3f05b132f7,
  có thay đổi M3 chưa commit/untracked cần giữ nguyên.
- Implementation M3: C:/Users/naru miner/.codex/worktrees/noura-m3-completion-20261207/noura,
  nhánh feat/m3-completion-20261207, cùng HEAD, cũng dirty. Chat M3 đang active;
  không mở workspace này bằng agent khác để sửa chồng công việc.
- M0/M1: ACCEPTED_CORE_DEV_ANDROID; M2: ACCEPTED_BOUNDED_ANDROID_DEV.
  Không phải production, Web write hoặc nghiệm thu toàn bộ đồ án; không suy ra
  Nutrition và Workout đã nghiệm thu cùng một APK tích hợp cuối.
- M3: PARTIAL. Nghiệp vụ/SDK/pending và nhiều thành phần đã kiểm thử local;
  DEV foundation/API và kiểm thử JWT/PostgREST có bằng chứng giới hạn. SR2v2
  SDK read-only đạt 8/8 (08/12); W1 recovery có ledger 25 PASS/3 NOT_RUN (07/12).
  Các kết quả này không thay nghiệm thu app/native hoặc ảnh.
- D1v2 dừng ở preflight, không apply media; guard v04 được review OFFLINE,
  chỉ nhận diện declaration candidate, chưa chứng minh quyền thực thi DDL.
  Trong quan sát được ghi ở SR2/D1, chưa có bucket/ảnh. Gate Progress thông
  thường/config/media chưa mở. Tác vụ chat M3 mới hơn phải được đọc lại khi tiếp quản.
- M4 Progress Review, M5 AI sản phẩm và giọng nói: PLANNED, chưa có nghiệm thu.
  1.405 Flutter PASS/25 SKIP là kết quả đợt kiểm tra trước, không phải test của
  đợt cập nhật kế hoạch này hoặc chứng minh toàn app hoàn thành.

Bằng chứng: [STATUS](STATUS.md),
[M0/M1](M0_M1_NUTRITION_RUNTIME_20261130.md),
[M2 owner acceptance](m2/WORKOUT_M2_OWNER_ACCEPTANCE_20261206.json),
[SR2v2](m3/PROGRESS_M3_SR2_V2_RESULT_20261208.txt),
[W1 recovery](m3/PROGRESS_M3_W1_RECOVERY_RESULT_20261207.txt),
[guard v04](m3/CODEX_PROGRESS_M3_D1_POLICY_GUARD_V04_OFFLINE_REVIEW_20261208.txt).

## Lịch ưu tiên theo đầu ra — kế hoạch, chưa phải kết quả

| Cửa sổ | Mục tiêu và đầu ra | Tiêu chí hoàn thành / bằng chứng | Phụ thuộc, rủi ro và xử lý |
|---|---|---|---|
| 08–10/12 · M3 | Chốt đường triển khai hợp lệ; nối goal phase, metrics, ảnh riêng tư/so sánh cơ bản vào app | AC-P1–P3 và gate quyền liên quan đạt trên bản Android cụ thể; input/expected/actual, A/B/anon, ảnh/TTL/xóa, restart và source/APK hashes | Giải quyết D1 theo gói mới được review/cho phép; native pending/writer/media còn phải kiểm. Không bypass owner/RLS, không tự mở gate. Cuối 10/12 chưa có luồng core thì báo ngay owner/GVHD và reforecast, không chờ 15/12 |
| 11/12 · M4 | Progress Review dùng chung owner/date range/phase; thể hiện nutrition coverage, workout/PR/volume, metrics delta, cặp ảnh | AC-R1–R3: 6 kịch bản đủ/thiếu dữ liệu, biên ngày, A/B; expected khớp từng module, không nội suy thiếu. Lưu fixture, unit/widget và runtime report | Có thể chuẩn bị contract/fixture/UI giả lập từ 08/12 trong workspace riêng; nghiệm thu tích hợp phụ thuộc M3 và adapter M1/M2 thật |
| 12–13/12 · M5 + voice | READ/ANALYZE trên Review thật; ACT có preview/confirm/cancel/receipt. Ưu tiên voice → food log đơn món | AC-A1–A3 giữ nguyên; thêm AC-V1–V3 dưới đây. Demo có sửa, hủy, thiếu lượng, món mơ hồ, lỗi AI và gửi lặp; 0 ghi trước confirm | Provider/secret/microphone và endpoint an toàn cần xác minh. Voice dựa trên cùng đường ACT, không xây writer riêng. Chưa đạt phải báo thiếu và xin quyết định phạm vi; không tự đổi thành optional hoặc gắn PASS |
| 14/12 · cổng tích hợp M6-app | Chạy Android end-to-end, sửa lỗi chặn, đo ban đầu, chuẩn bị demo | Cùng APK thực hiện Nutrition → Workout → Progress → Review → AI/voice; kiểm A/B, permissions, cancel/confirm, thiếu dữ liệu, lỗi/restart; hồi quy M0/M1/M2 phù hợp | Dành ngày này cho lỗi tích hợp, không feature mới. Native/build/backend scope vẫn phải hợp lệ; kiểm thử local không thay runtime |
| 15/12 · chốt app | Chốt bản app cốt lõi, APK, demo script, known limitations và ma trận AC → evidence | Build/source provenance đầy đủ; các AC bắt buộc đạt, lỗi chặn/an toàn chưa giải quyết phải ghi chưa đạt. Không dùng video dựng thay luồng thật | Không tự kết luận đạt chỉ vì đến hạn. Owner xác nhận kết quả cụ thể; scope còn thiếu phải có quyết định rõ, không đổi roadmap thành thành tích |
| Từ 08/12 song song, sau 15/12 tập trung · M6-hồ sơ | Viết báo cáo quyển, use case/ERD/API, nguồn/công thức, đánh giá người dùng/hiệu năng, hướng dẫn/slide | AC-E1–E3; SUS/CRUD đo thật theo protocol và số mẫu công bố, báo cả không đạt/giới hạn | Tuyển người thử và thống nhất Q6/GVHD ngay. Báo cáo bắt đầu bằng phần đã chứng thực; ngày hoàn tất quyển/bảo vệ chưa chốt. M6 không được coi hoàn thành ngày 15/12 chỉ vì app đóng gói |

## Giọng nói: lát ưu tiên và tiêu chí nghiệm thu mới

Mức đầu tiên: một yêu cầu ngắn bằng tiếng Việt, **một food log từ danh mục được
phép**; ví dụ cơm gạo trắng đã được duyệt, 150 gram, bữa trưa, hôm nay.
Không tự tạo khẩu phần/alias/món hoặc mở publication. Chưa có đơn vị quy đổi đã
duyệt thì yêu cầu gram; thiếu lượng, sống/chín mơ hồ hoặc không khớp catalog thì
hỏi/chọn lại. Nhiều món và voice Workout/metrics là lát sau, không mở rộng cam kết
voice ban đầu; các ACT đã nằm trong AC-A3 vẫn có tiêu chí riêng, không bị thay thế.

- **AC-V1 — thu âm và xem lại:** xin quyền microphone đúng lúc; người dùng thấy
  bản chép lời và sửa được. Từ chối quyền, không có mic, im lặng/không nhận được
  tiếng, lỗi mạng/quota vẫn quay về nhập tay, không tự ghi. Chứng minh Android thật.
- **AC-V2 — phân giải có nguồn:** server/AI chỉ trích ý định; backend giải quyết
  food ID/gram/ngày/bữa theo hợp đồng hiện có. Preview hiển thị món, lượng, ngày,
  bữa, kcal/macros từ nguồn được phép. Thiếu/mơ hồ/không có món không tự bịa;
  không tin ID/owner/nutrition facts do LLM tự sinh.
- **AC-V3 — ghi có xác nhận và đánh giá:** dùng đường ACT chung; trước confirm và
  cancel có 0 mutation, confirm hợp lệ đúng 1 log+receipt, sửa buộc xác nhận lại,
  timeout/gửi lặp không tạo trùng. Nhật ký/Review phản ánh đúng kết quả; đổi A/B
  không giữ nhầm transcript/preview/pending. Không có key trong app/log hoặc raw
  audio trong receipt. Hợp đồng lưu/giữ audio và provider phải được chốt trước runtime.

Fixture đánh giá đề xuất: tối thiểu 12 câu được chuẩn bị trước, bao phủ đủ trường,
thiếu lượng, tên mơ hồ/sống-chín, món ngoài danh mục, ngày/đơn vị sai và lời không
phân tích được; cộng các ca quyền mic/lỗi mạng và nhánh confirm/edit/cancel/retry.
Mỗi ca có transcript, expected/actual, số lần sửa và kết quả ghi (dùng dữ liệu thử
được phép). Đo cùng tác vụ bằng nhập tay/voice: thời gian đến receipt, số lần chạm,
tỷ lệ hoàn thành, lỗi phân giải, điều kiện máy/mạng. Không mặc định voice nhanh
hơn hoặc đặt kết quả mong muốn thành số đo. Ngưỡng cải thiện và protocol người
dùng cần owner/GVHD chốt; các invariant quyền/confirm/tính đúng bắt buộc đạt.

## Cách làm, giả định và buffer

- Khả năng hoàn tất 7 ngày rủi ro cao, phụ thuộc có thời gian làm tập trung mỗi
  ngày, backend/provider sẵn sàng và không cần viết lại nền M0/M1/M2. Capacity
  giờ/ngày chưa được chủ dự án xác nhận; không dùng lại giả định 18–22h/tuần.
- Codex phụ trách hợp đồng, backend/quyền, tính toán, tích hợp và review/acceptance.
  Antigravity chỉ nhận lát presentation Flutter/widget test ở workspace riêng,
  nhiệm vụ và báo cáo do chủ dự án chuyển khi chưa có kết nối được kiểm chứng.
  Không giả định nhiều AI làm giảm miễn phí thời gian tích hợp.
- Chỉ một bên ghi một lát/file đang active. UI Review/fixture, tài liệu và chuẩn bị
  voice có thể song song trên contract/mock, nhưng không coi mock là đã tích hợp.
- Mỗi lát chạy test tập trung; thay đổi code có ý nghĩa vẫn theo AGENTS.md:
  format/analyze/full Flutter test/Web build. Native, quyền, ACT và resilience
  kiểm ở lát ảnh hưởng và cổng tích hợp; không dồn mọi lỗi tới 14/12.
- Blocker phải có đầu ra cần đạt, việc thử tiếp theo và giới hạn thời gian:
  trong nửa ngày tập trung chưa có hướng khả thi thì báo owner để chọn phương án
  hợp lệ. Đây là ngưỡng báo động, không phải quyền hạ gate hoặc tự bỏ scope.
- Buffer app chỉ còn ngày 14/12 và phần cuối 15/12; không đủ dự phòng như lịch cũ.
  Cần báo ngay khi mốc trễ, không bù bằng đánh dấu chưa kiểm chứng thành đạt.
- Dừng mở rộng workflow/controller, catalog lớn hoặc refactor không chặn demo.
  Không bỏ review dữ liệu/RLS/snapshot/privacy; dùng đúng tập được phép, không chờ
  100 món. Ghi quy trình nguồn → review → publication → snapshot và lỗi đã phát
  hiện vào báo cáo như nội dung kỹ thuật có bằng chứng, không coi “mất nhiều thời
  gian” tự nó là đóng góp nghiên cứu.

## Điều chưa chốt / giới hạn ủy quyền

Deadline app và hướng ưu tiên đã chốt; ngày bảo vệ/báo cáo cụ thể, capacity,
Q2 độ bao phủ đề cương, Q6 protocol/người thử, provider và chính sách audio,
phạm vi ACT cuối nếu còn đề xuất phải được quyết định theo owning contract hiện
hành. Rule M3 mới hơn có owner approval trong chat/artifact giữ giá trị; không
đưa chúng về nháp chỉ vì scope cũ chưa cập nhật. Đọc các quyết định mới trước hỏi.

Việc duyệt kế hoạch **không** cấp quyền mới cho DEV/Auth, SQL/Storage, catalog,
secrets, runtime gate, thiết bị, uninstall, deploy, commit/push hay sửa remote.
Các scope/start đã tiêu thụ vẫn tiêu thụ. Tạo gói mới được review nếu cần thực thi;
không repin, sửa receipt hoặc tái sử dụng run cũ để vượt gate.

## Đồng bộ chat M3

Thông báo ở [prompt chuyển hướng](handoff/NOURA_M3_REPLAN_NOTICE_20261208.txt).
Tài liệu mới được đặt ở cả runtime/dashboard repo và implementation checkout.
Trong lúc chat M3 active, không sửa các file điều hành hiện có của checkout đó.
Chat M3 phải đọc kế hoạch mới, đối chiếu thay đổi doc-only ở runtime repo và hợp
nhất vào docs điều hành của checkout tại ranh giới lát an toàn, không ghi đè công
việc đang chạy. Ghi nhận thông báo mới không đổi các source pins/receipt cũ.
