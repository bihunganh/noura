# Kế hoạch triển khai NOURA — bản cốt lõi ngày 29/11/2026

## Quyền điều hành và trạng thái kế hoạch

Theo [phạm vi hiện hành](THESIS_SCOPE_V2.md), giữ đủ **Nutrition, Workout,
Progress và AI**, với Progress Review tích hợp bắt buộc. Chi tiết nghiệm thu
ở [ACCEPTANCE_CRITERIA.md](ACCEPTANCE_CRITERIA.md). Đây là roadmap/tiêu chí
được cập nhật bằng tài liệu; không phải nghiệm thu tính năng hay quyền tự động
chạy DB/thiết bị/import/deploy. Các mốc cũ sau ranh giới lịch sử không còn active.

Baseline đợt chốt scope: `cd3d1d0a98e88d2257e62b73ef036f1a9605cb90`, Git sạch
trước đợt đó; khi làm adapter đã có thay đổi kế hoạch/UI chưa commit và được giữ. Đã có workflow/dashboard với bằng chứng riêng, nền auth/onboarding,
pilot offline và reader REVIEWED. M0/M1 Androidcore/dev6 đã nghiệm thu;
Workout có implementation/dev runtime giới hạn, M2 accepted boundedAndroidDEV; Progress/Review/AI
sản phẩm chưa triển khai. Xem [STATUS.md](STATUS.md).
**Workstream tiếp theo là M3Progress trong chat mới**; M0/M1 đã đóng ở scope Android/dev6,
M2 đã nghiệm thu boundedAndroidDEV06/12; M3–M6 chưa triển khai.

## Tiến độ thực hiện sau khi chốt scope

M0/M1 runtime đã được kiểm chứng trên Pixel_7/4003 và noura-dev/dev6:
search→preview-confirm→log→Today/Diary, A→B→A, app restart/cold boot/update,
exact snapshots4decimals, RLS/anonymous-denied và replay/stale/private-source
probe hoàn tác đều PASS. 416tests/format/analyze/Web/Androidbuild/source review
PASS; verdict độc lập PASS_CORE_DEV_ANDROID đã đóng M0/M1. [Ma trận và giới hạn](M0_M1_NUTRITION_RUNTIME_20261130.md).
M0/M1 ACCEPTED_CORE_DEV_ANDROID; M2 accepted boundedAndroidDEV với D1/D2/D3 evidence giới hạn;
M3–M6 chưa triển khai. Q3/Q4 và Q5Workout W1–W5 đã chốt.
Hai ca bổ sung do phản biện yêu cầu đã PASS backend: alias dương tính có quyền,
snapshot cũ giữ nguyên sau đổi nguồn/explicit edit mới resnapshot. V3 và
postflight hoàn tác sạch, không đổi dev6; đã được phản biện cuối chấp nhận.

## Phụ thuộc và đường găng

```mermaid
flowchart LR
  M0["M0 Android/backend và hợp đồng"] --> M1["M1 Nutrition app chính"]
  M1 --> M2["M2 Workout cốt lõi"]
  M1 --> M3["M3 Progress cốt lõi"]
  M2 --> M4["M4 Progress Review"]
  M3 --> M4
  M4 --> M5["M5 AI READ–ANALYZE–ACT"]
  M5 --> M6["M6 Đánh giá và hồ sơ"]
```

Trước M2/M3 phải ổn định nền owner/session/date và luồng Nutrition đầu tiên
trong app chính; không cần đợi đủ 100 món. Mũi tên M1 → M2/M3 là điều kiện bàn
giao nền đó, không bắt các module độc lập chờ đủ độ phủ catalog. Nếu còn riêng
gate dữ liệu món, sau khi nền/quyền liên quan đã xác minh có thể làm Workout/
Progress trên nguồn được phép; M1 vẫn PARTIAL cho tới khi đủ AC-N1–AC-N3,
M4/M6 không được miễn kiểm chứng Nutrition tích hợp. M2/M3 có thể chuẩn bị
thiết kế/fixture song song; một người không được tính hai lần giờ code/integration. Review
backend chạy trên miền đã đủ dữ liệu; AI ANALYZE phụ thuộc bản tổng hợp nghiệp vụ.
An toàn/kiểm thử/hồ sơ bắt đầu mỗi mốc, không dồn toàn bộ đến M6.

## Các milestone hiện hành

### M0 — Xác minh Android/backend và chốt hợp đồng còn mở

- **Trạng thái:** ACCEPTED_CORE_DEV_ANDROID; nền cho đường Nutrition được duyệt.
  Metadata/RPC/ngày/snapshot/dev6/Androidprovenance và các ca quyền đã kiểm chứng;
  không coi đây là nghiệm thu mọi miền hoặc mọi migration lịch sử.
- **Mục tiêu:** đích kiểm thử, quyền truy cập và hợp đồng đủ rõ để tích hợp an toàn.
- **Phạm vi:** đối chiếu đúng Supabase project/schema/RLS/RPC; Android package,
  entrypoint/build/APK; kế hoạch bảo toàn dữ liệu; Q3 snapshot/ngày/timezone,
  Q4 nguồn món/môi trường được phép; không tự áp dụng migration/import.
- **Đầu ra:** biên bản metadata có thời điểm/đích, decision hợp đồng, kế hoạch update
  app không mất dữ liệu, ma trận phần đã biết/chưa biết và task M1 có scope.
- **Hoàn thành:** các điều kiện liên quan AC-S1/AC-S2/AC-E1 được chứng minh cho
  nền tích hợp; không còn mâu thuẫn chặn đường đọc/ghi đang chọn. Thiếu quyền
  hoặc contract thì gate tương ứng vẫn PENDING, không coi HTTP200 là đủ.
- **Phụ thuộc:** chủ dự án cung cấp truy cập quản trị/đích và quyết định Q3/Q4;
  mọi thao tác thực tế có phạm vi/phê duyệt phù hợp, tách khỏi đợt sửa tài liệu này.
- **Rủi ro:** tài liệu applied-state mâu thuẫn, catalog chưa published, app cũ chưa
  gắn SHA, dữ liệu không được xóa để test; chậm >3 ngày làm việc thì lập lại lịch.
- **Minh chứng:** metadata đã che bí mật, nguồn/phiên bản, biên bản bảo toàn và
  kết quả quyền thực tế đúng scope; không raw token/ảnh/nhật ký cá nhân.

### M1 — Nutrition cốt lõi trong app chính

- **Trạng thái:** ACCEPTED_CORE_DEV_ANDROID cho dev6; Web write còn chặn, không là production.
- **Mục tiêu:** tìm món → nhập lượng → lưu → xem ngày/bữa trong phiên thật.
- **Phạm vi:** adapter/provider/UI Today/Diary, search tập được phép, gram/serving
  có sẵn, snapshot/calories/macros, lỗi/retry/session; đọc trước rồi ghi sau gate.
  Không recipe nhiều nguyên liệu hay mở rộng catalog chỉ để đủ con số.
- **Đầu ra:** luồng app chính dùng chung tổng ngày; giữ pilot offline độc lập;
  test deterministic, widget/integration và demo native có nhãn dữ liệu.
- **Hoàn thành:** AC-N1–AC-N3 và các gate an toàn liên quan đạt trên phiên bản/
  môi trường được phép, có persist/restart. Reader REVIEWED chỉ là nền; không
  đủ nguồn món authenticated hợp lệ thì M1 vẫn PARTIAL, không đổi nhãn fixture.
- **Phụ thuộc:** M0; đường ghi cần Q3, nguồn món cần Q4. Tập nhỏ được phép là đủ;
  số lượng 100 không phải điều kiện tiến sang thiết kế module khác.
- **Rủi ro:** snapshot/source-refresh lệch, ngày/owner leak, row caps, catalog gate
  chưa qua; không bypass bằng gán owner offline hay xuất bản dữ liệu chưa duyệt.
- **Minh chứng:** fixture expected/actual, build SHA/APK, quyền A/B, retry/restart,
  manifest/version/môi trường và giới hạn demo, report/review gắn đúng nguồn.

### M2 — Workout cốt lõi

- **Trạng thái:** ACCEPTED_BOUNDED_ANDROID_DEV — owner chốt06/12.
  [Nghiệm thu](m2/WORKOUT_M2_OWNER_ACCEPTANCE_20261206.json) giữ exact APK/scope/
  giới hạn và ngoại lệ lịch sử. Không production/Web/normal4003 activation.
- **Mục tiêu:** tạo buổi, ghi kg/reps/sets và đọc lịch sử/PR cơ bản.
- **Phạm vi:** buổi/bài/working-warm-up, lịch sử, PR và volume/working sets cho
  Progress Review; không giáo án tự động, lịch/template nâng cao hay rest timer.
- **Đầu ra:** luồng lưu/đọc buổi tập, hợp đồng PR có version, bộ fixture và quyền.
- **Hoàn thành:** AC-W1–AC-W3, AC-S1/S2 liên quan đạt; dữ liệu lưu lại sau mở app,
  phép tính đúng cả warm-up/border/date/rename, không dựa vào LLM.
- **Phụ thuộc:** nền M0/M1, Q5 định nghĩa PR/đơn vị/ngưỡng; thiết kế/fixture có thể
  chuẩn bị khi chờ review M1, nhưng chưa tính đó là hoàn thành runtime.
- **Rủi ro:** PR không rõ nghĩa, gộp nhầm bài, số set/volume sai, schema/quyền mới
  cần review/apply riêng; không thay bảo mật để rút ngắn thời gian.
- **Minh chứng:** hợp đồng/ERD/API, dataset expected như 1865 kg ở AC-W3, owner
  isolation, video hoặc checklist native và receipt phiên bản đã kiểm thử.

### M3 — Progress cốt lõi

- **Trạng thái:** PLANNED — chuyển chat mới theo owner, chưa code/DB.
  Hai Q5 đã chốt: không chồng phase inclusive, một metrics record/ngày.
  [Handoff](handoff/NOURA_M3_HANDOFF_20261206.txt) là điểm bắt đầu.
- **Mục tiêu:** goal phase, cân nặng/một số đo, ảnh riêng tư và so sánh hai mốc.
- **Phạm vi:** phase theo ngày, cân nặng/vòng eo đề xuất, sửa/xóa, upload/chọn hai
  ảnh có ngày và quyền owner; không phân tích cơ/mỡ, căn khung nâng cao/timelapse.
- **Đầu ra:** luồng progress liên kết date/phase và private storage có quyền/hạn URL.
- **Hoàn thành:** AC-P1–AC-P3 cùng AC-S1/S3 liên quan đạt; thiếu ảnh/một mốc không
  sinh delta giả; denied B/anon và TTL/xóa ảnh được kiểm chứng thực tế.
- **Phụ thuộc:** nền M0/M1 và Q5 số đo/phase/timezone; có thể song song chuẩn bị
  thiết kế/fixture với M2, tích hợp storage sau review/phạm vi thao tác thích hợp.
- **Rủi ro:** lộ ảnh/URL, ngày/phase lệch, dữ liệu cũ bị thay; ảnh là dữ liệu riêng
  tư nên không cắt gate quyền/xóa để giữ lịch.
- **Minh chứng:** expected delta, metadata ảnh tổng hợp, quyền owner/anon/TTL/xóa,
  native compare hai mốc và danh mục dữ liệu/retention công bố; không lưu ảnh thật
  vào repo/log để làm chứng cứ.

### M4 — Progress Review xuyên Nutrition/Workout/Progress

- **Trạng thái:** PLANNED, không phải dashboard workflow AI đã có.
- **Mục tiêu:** một bộ lọc cho bản tổng hợp đa chiều có thể tái hiện.
- **Phạm vi:** tổng/coverage nutrition, workout/PR/volume, đầu-cuối metrics và
  ảnh đúng phase/date range, dữ liệu thiếu và giới hạn diễn giải; backend xác định.
- **Đầu ra:** read model/API và màn Review thống nhất, fixture đủ/thiếu dữ liệu
  có đáp án, bảng truy vết từng con số về nguồn và denominator.
- **Hoàn thành:** AC-R1–AC-R3 và AC-S1/S2 liên quan đạt; cả 6 kịch bản xuyên miền
  khớp expected. Không cần AI chạy hay timelapse để chứng minh bản tổng hợp này.
- **Phụ thuộc:** M1, M2, M3 đủ hợp đồng/dữ liệu và Q5 ranh giới ngày/phase.
- **Rủi ro:** trộn owner/ngày, trung bình có mẫu số sai, coi missing là zero hoặc
  suy ra nhân quả; giải quyết trong nghiệp vụ, không nhờ prompt LLM che sai số.
- **Minh chứng:** dataset/version, query/filter/expected/actual, ảnh tổng hợp đúng
  khoảng, test missing/cross-user và đối chiếu Review với từng màn module.

### M5 — AI READ–ANALYZE–ACT tích hợp

- **Trạng thái:** PLANNED; workflow developer/reviewer không phải AI sản phẩm.
- **Mục tiêu:** hỏi dữ liệu thật, hiểu Review và thực hiện một số thao tác có xác nhận.
- **Phạm vi:** công cụ đọc owner-scoped; giải thích M4; ba ACT đề xuất ở AC-A3,
  preview/chỉnh/xác nhận/hủy, backend validation/idempotency/receipt và fallback.
- **Đầu ra:** allowlist/tool schemas, luồng UI xác nhận, benchmark/log đã che dữ
  liệu nhạy cảm, ma trận kết quả/an toàn theo loại ACT.
- **Hoàn thành:** AC-A1–AC-A3 và AC-S1/S2 liên quan đạt trên bộ benchmark công bố;
  0 mutation trước confirm/cancel, đúng 1 khi confirm hợp lệ, không ghi trùng.
  LLM không tính/kiểm quyền/lưu, ghi tay vẫn hoạt động khi AI lỗi/quota.
- **Phụ thuộc:** M4 và đường ghi đã xác minh ở M1–M3, Q5 tập ACT/Q6 protocol,
  endpoint LLM server-side và ngân sách/truy cập được chốt cho tác vụ tương lai.
- **Rủi ro:** thiếu quota/API, hallucination, stale preview, timeout không rõ kết
  quả; giới hạn tool, hỏi lại/từ chối an toàn, không tự mua credits hoặc đổi quyền.
- **Minh chứng:** model/prompt/tool version, input→tool output→answer đã che dữ
  liệu, benchmark READ/ANALYZE, ledger/receipt và ca edit/cancel/duplicate/denied.

### M6 — Kiểm thử, đánh giá và hoàn thiện hồ sơ

- **Trạng thái:** PLANNED; hồ sơ được viết dần từ M0, chưa có kết quả đánh giá mới.
- **Mục tiêu:** chứng minh đúng/tách quyền/dùng được và bảo vệ đóng góp xuyên miền.
- **Phạm vi:** regression, native end-to-end/restart, permission/storage/AI safety,
  performance/usability, sửa lỗi, báo cáo/hướng dẫn/demo/slide và giới hạn rõ.
- **Đầu ra:** release candidate có provenance, ma trận AC→test→bằng chứng,
  báo cáo đo thực tế, tài liệu triển khai/người dùng và hồ sơ bảo vệ.
- **Hoàn thành:** AC-S1–AC-S3 và AC-E1–AC-E3 đạt theo scope/version đã chốt;
  lỗi chưa đạt có quyết định xử lý, không sửa lịch sử test để gắn PASS.
- **Phụ thuộc:** M1–M5 đủ luồng, Q1 deadline/capacity, Q2 độ bao phủ học thuật,
  Q6 người đánh giá; release/apply thật là thao tác riêng, không do roadmap cấp quyền.
- **Rủi ro:** tuyển người muộn, thiếu thời gian sửa lỗi, lời hứa hoàn thành giả;
  dành ít nhất 2 tuần validation/hồ sơ cộng buffer, viết/test theo từng milestone.
- **Minh chứng:** version/build/environment, test reports, measured p50/p95/SUS,
  consent/ẩn danh người thử, danh sách giới hạn và demo 3 miền+Review+AI xác nhận.

## Khung thời gian dự kiến và năng lực

**Giả định chưa được xác nhận:** bắt đầu tuần 30/11/2026, một người phụ trách
có 18–22 giờ tập trung/tuần, AI hỗ trợ nhưng review và tích hợp vẫn tốn thời gian;
truy cập và Q3/Q4 giải quyết trong tuần M0, không phải xây lại auth/DB từ đầu.
Tới30/11, Q3/Q4 và tập dev6 đã được giải quyết; phần quyền hai tài khoản và
ma trận runtime còn đang đóng, không tự chuyển thời gian tiết kiệm thành cam kết.
Lịch học/ngày nghỉ và thời lượng thực chưa đo. Khung 13 tuần (~234–286 giờ,
gồm buffer) là ước lượng, không phải lịch nộp chắc chắn hay cam kết hoàn thành.
Đây là dự báo phần còn lại từ baseline đã có, không sửa lịch 14 tuần tương đối
trong đề cương gốc hay tuyên bố các tuần học thuật trước đó đã hoàn thành.

| Mốc | Cửa sổ giả định | Ghi chú năng lực/phụ thuộc |
|---|---|---|
| M0 | 30/11–06/12/2026 | Xác minh/chốt gate; thiết kế/fixture/hồ sơ có thể làm lúc chờ truy cập |
| M1 | 07–20/12/2026 | Nutrition app chính, đọc rồi ghi theo gate |
| M2 | 21/12/2026–03/01/2027 | Workout cơ bản trên nền M1 |
| M3 | 28/12/2026–17/01/2027 | Tuần đầu chỉ thiết kế/fixture song song M2 trong cùng quỹ giờ; runtime chính 04–17/01 |
| M4 | 18–24/01/2027 | Review sau đủ dữ liệu/hợp đồng M1–M3 |
| M5 | 25/01–07/02/2027 | AI tích hợp và ca an toàn trên Review/đường ghi đã có |
| M6 | 08–21/02/2027 | 2 tuần đo/kiểm thử/sửa lỗi/hồ sơ; tài liệu/permission tests đã làm dần trước đó |
| Buffer | 22–28/02/2027 | 1 tuần cho gate trễ, lỗi tích hợp, bảo vệ; không gán feature mới vào buffer |

Khung này chỉ phù hợp nếu hạn thật ở **cuối tháng 2**. Nếu hạn trước 21/02,
hoặc trước khi buffer kết thúc, không coi khung hiện tại là khả thi mặc định:
chốt ngày ngay với GVHD, tính ngược ≥2 tuần đánh giá và buffer, đo lại capacity,
giảm độ sâu/tập ACT/số chỉ số theo Q2/Q5; **không tự bỏ Nutrition, Workout,
Progress, AI hay Progress Review**. Không hứa ngày xong khi thiếu đầu vào.

Đường găng là truy cập/hợp đồng M0 → M1 → phần dài hơn của M2/M3 → M4 → M5 → M6.
Song song an toàn: thiết kế ERD/tool schema/fixture không phụ thuộc dữ liệu thật,
viết báo cáo/test case, review dữ liệu theo gate và tuyển người thử sớm. Không
coi thêm phiên AI là thêm một lập trình viên độc lập với giờ tích hợp miễn phí.

## Blocker và cách cập nhật tiến độ

- NativeA/B/exactsnapshots/RLS/replay/alias/changed-source đã qua phản biện đóng
  M0/M1core. M6 vẫn cần resilience native thật, ảnh/xuất-xóa và đo hiệu năng.
- Q3 đã chốt hợp đồng SQL/SQLite riêng; metadata/food RPC body đã đối chiếu.
  Mâu thuẫn applied-state cũ không chứng minh mọi migration đã đồng nhất.
- Q4 dev6 đã duyệt/import/postflight; canonical40 giữ nguyên, không suy ra quyền
  dữ liệu khác/production. Không chờ catalog lớn để chuẩn bị module khác.
- Lượt audit CLI cuối được ghi BLOCKED do role/quota; trạng thái quota hiện tại
  chưa kiểm tra trong tác vụ tài liệu. Có phản biện riêng REVIEWED cho reader,
  không đổi verdict cũ hay mở lại hardening controller không liên quan.
- Q1/Q2/Q5/Q6 chưa chốt; tuần nào không đạt gate phải ghi actual/remaining/risk
  và reforecast, không đánh dấu feature tương lai như đã hoàn thành.

Mỗi mốc lưu source/version, scope dữ liệu, check/reviewer và giới hạn riêng;
dashboard chỉ phản ánh các trạng thái đó. Đợt đối chiếu phạm vi trước chỉ sửa tài liệu: không
code, SQL/migration, data/catalog, runtime config, thiết bị, controller/dependency,
remote state; không commit/push/PR/merge.

<!-- NOURA_HISTORY_START: docs/PLAN.md -->
<details>
<summary>Bản trước đối chiếu phạm vi ngày 29/11/2026 — lưu nguyên văn để truy vết, không điều hành kế hoạch hiện tại</summary>

# Implementation Plan

## Completed: read-only workflow dashboard (requested 2026-11-28, accepted 2026-11-29)

Owner requested the proposed live dashboard. Add a separate local, read-only
observer with project milestones, task/round details, check outcomes and review
feedback from existing records. No runner/protocol change, action endpoint,
dependency installation or cloud publication. Project facts are explicitly
curated and dated in docs/AI_PROJECT_BOARD.json; task execution comes from logs.
Use a dedicated NOURA run directory for future managed tasks so fixture/other
project runs cannot be confused with product progress. Then resume the Android
and backend workstream below. Unchanged controller acceptance remains valid.

## Active next workstream: Android/backend evidence and main-app read slice

Update 2026-11-29: diary read foundation is REVIEWED (five host checks plus an
independent in-chat review), not controller ACCEPTED: final CLI audits remain
BLOCKED on role binding/usage quota. See NUTRITION_DIARY_READ_FOUNDATION_20261129.md.
Owner-selected Pixel_7 API36 is online; existing APK/data preserved, source
provenance unverified. Supabase admin login is needed for live read-only schema
and ACL verification. Next: main-app adapter/provider/Today/Diary UI after the
relevant contract checks, then fresh Android acceptance. Do not redo unchanged
reader/workflow/dashboard work to conceal blocked automation.

Workflow v2 and its first real project document task are ACCEPTED. Follow
[the source-based preflight](ANDROID_BACKEND_PREFLIGHT_20261128.md); the actual
read-only inventory is in docs/ai/evidence/environment-readonly-20261128.json.
The configured remote Auth endpoint responds; live schema/permission evidence
and preservation/provenance for a subsequent Android app update remain unverified. Resolve those relevant
prerequisites, then implement a bounded Today/Diary read slice under the owner's
current project direction. Keep quantity-edit source/snapshot and date-policy
decisions separate from reading existing diary entries. No schema/data mutation,
catalog publication, dependency upgrade or remote delivery is included.
Reopen workflow hardening only on a concrete regression or controller change.
Older completed/historical milestone headings below are not active tasks.

## Completed: AI workflow v2 and thesis reconciliation (2026-11-28)

Owner accepted the takeover audit and authorized starting work. Implement a
bounded developer/reviewer workflow and align plans with the approved
[graduation scope](THESIS_SCOPE_V2.md), approximately February 2027. Preserve the
existing app, calculation/catalog contracts, backend and emulator data. Use a
separate task branch from pilot checkpoint `0f19d0b`.

Deliver strict machine-readable task/report binding, mode/approval/base/scope
checks, separate sessions, deterministic check outcomes, bounded fix rounds,
exclusive writer locking and external checkpoints. Validate negative paths and
exercise a real read-only two-session task. No automatic backlog progression,
merge/push, migrations/import/publication or AVD mutation in this task.

The local catalog pilot below is implemented at `0f19d0b`; its manual Android
acceptance remains pending. Older headings below record previous work, not
additional active tasks. `docs/ai/CURRENT_TASK.json` governs runner execution;
the owner's latest direct scope decision remains the source of authorization.

Workflow acceptance is recorded in docs/ai/QA_WORKFLOW_V2_20261128.md.
Next bounded workstream: verify the existing emulator target and live/backend
contract evidence before nutrition integration in the main app. No migration,
reset, catalog import/publication or remote delivery is implied.

## Current task: local catalog pilot v1 (2026-11-07)

Owner approved the versioned [local debug contract](FOOD_CATALOG_LOCAL_PILOT_V1.md)
for exactly c01-c40 / `4d3c-reviewed-v1`. Connect only the Android debug SQLite
host; preserve the six-fixture A prototype and saved diary snapshots. Keep
manifest/evidence/lifecycle unchanged. C-import and E remain separate approvals;
no SQL, Supabase, migration execution, publication or production integration.
Earlier pending local-pilot statements below are historical, not this scope.
Owner additionally authorized catalog failure/retry hardening, fresh validation
and one local commit on `feat/local-catalog-pilot-v1`; no remote delivery.
Manual Android pilot acceptance remains a separate gate on a safe target.

## Current correction: checkout-verification v2.1 (2026-11-06)

Owner approved a versioned checkout compatibility contract after PR #28 at
`3cf0c7947bf939b7cebd6fdbf3ce5c27f7746771`. Branch:
`fix/food-baseline-checkout-v2-1`. Keep baseline v2/raw pins and all data intact;
explicitly select v2.1 using a reference-bound sidecar, compare exact LF/CRLF
representations, and retain binary exact-only behavior. Add production CLI
regressions and raw before/after observations; preserve legacy v2 default.
Implementation and validation are recorded in STATUS; independent audit must
precede any delivery. No push/PR/merge, import, Supabase or Android actions.
The Android date correction below is retained as historical milestone context.

## Current correction: Android B date picker (2026-10-29)

Fix independent audit blocker from `e59e30f` without changing the approved
creation/move window or snapshot/storage contract. Explain an invalid historical
new-log date, require user confirmation of a valid date, preserve historical
edits, and cover the 365-day boundaries. See [correction report](FOOD_LOGGING_ANDROID_B_DATE_CORRECTION.md).
A new independent audit is required before B acceptance. No Android app data
may be cleared/replaced to run validation; C/E remain separate unauthorized gates.

## Current acceptance target: Android food logging B (2026-10-29)

Owner now requires Android for vertical slice B. Web remains a development and
regression tool and cannot establish B acceptance. Preserve prototype A at
`d774f6d`; do not redo A or expand dataset research. See the concise
[Android inventory/approval plan](FOOD_LOGGING_ANDROID_B_PLAN.md).

Owner approved the exact SQLite stack (including sqlite3 3.5.2 compatibility
pin) and one fixed offline development profile. Implementation isolates the
SQLite adapter from domain/catalog; schema/snapshot v1 preserve historical basis.
Actual Pixel_7 API36 UI create/restart/edit/restart evidence exists in the
[B report](FOOD_LOGGING_ANDROID_B_REPORT.md). Existing tools sufficed; no Android
tooling installation/upgrade/license acceptance or machine change authorized.

A remains the original memory prototype. B is the approved single-profile
Android development slice; real authenticated accounts remain out of scope.
C/catalog import and E/production release require separate approval and gates.
Older Web/storage proposals below are historical, not the current implementation.

## Active task: food logging development A/B (2026-10-29)

Start a separate local branch at strategy-v2 checkpoint `85e1565`; that dataset
milestone is finished and its tools are preserved outside the critical path.
The user now authorizes a development-only food logging prototype and, subject
to storage approval and actual restart verification, a local durable vertical
slice. [Gate audit](FOOD_LOGGING_DEV_GATE_AUDIT.md) precedes UI work.

A uses six historical starter fixture records with explicit raw/cooked identity,
exact per-100-g calculation, meal/date, snapshot diary CRUD, confirmation,
loading/empty/error and injected catalog/diary boundaries. Normal main.dart and
production catalog remain untouched. B is not complete: storage dependency /
privacy decision is pending owner approval, and actual browser interaction was
blocked by unavailable browser access and Chrome app approval timeout. No local
persistence, real account security or restart durability is claimed for A.
See [development report](FOOD_LOGGING_DEV_REPORT.md) for validation and blockers.
C (catalog pilot/import) and production release E remain separately gated;
this task authorizes neither. Historical strategy-v2 entries below remain
checkpoint history, not additional active dataset work.

## Active milestone: food dataset strategy v2 (2026-10-29)

Implement `food-data-v2.0` draft preparation and exception screening under
[FOOD_DATA_POLICY_V2.md](FOOD_DATA_POLICY_V2.md). Preserve 4C5 HEAD `83eee3c`
and its nine unmerged commits above remote master `cd0141b`; this branch is a
new descendant, not evidence that 4C5 merged. Historical 4C1?4C5 entries below
retain their milestone context. Future sequential research of c51?c60 is not
the active milestone.

Propose superseding the six-batch/exact-60 population prerequisite with an
owner-selected useful snapshot; activation remains PENDING owner. Retain
atomic approved snapshots, evidence integrity, ID non-reuse, full-catalog
normalized/semantic audit and independent publication/import gates. Existing
v1 batch validators and accepted records remain unchanged. Draft A/B/C never
approves a manifest item. Gram-only and selectable B require a separately
approved versioned next contract; default-portion policy remains binding.

Deliver policy diff, 23-file immutable baseline, explicit-path offline pipeline,
TEST ONLY and 50-record shadow comparison, c51?c60 shortlist and approximate
100-item priority hypotheses. See [FOOD_DATA_PRIORITY_V2.md](FOOD_DATA_PRIORITY_V2.md).
No population, review promotion, UI, SQL, import, Supabase, push or merge.

Timeline assumes one developer through November 2026. Do not advance until the
active milestone's acceptance criteria and validation pass. Unless explicitly
expanded, validation is `dart format --set-exit-if-changed .`, `flutter analyze`,
`flutter test`, and `flutter build web`.

## 0. Repository and specification foundation

- **Goal:** Establish a safe, reproducible Flutter baseline and authoritative scope.
- **Status:** Completed.

## 1. Design system, reusable components, and app shell

- **Goal:** Implement approved tokens, accessible reusable UI, responsive frame, and shell navigation.
- **Status:** Completed.

## 2. Nutrition MVP onboarding and Daily Plan Calculator v2

- **Goal:** Implement Welcome, two-family nutrition goals, Body, Activity/resistance context, deterministic Daily Plan v2, and presentation-only email auth routes.
- **Boundaries:** Local in-memory state only; no guest completion, Supabase, credential handling, food logging, workout tracking, or future-module runtime placeholders.
- **Status:** Completed on `feat/milestone-2-onboarding` after the Product Model Review Patch.

## 3. Supabase authentication and profile/plan persistence

- **Goal:** Connect Email Sign Up/Sign In, securely persist profile and Daily Plan, and mark onboarding complete only after successful authenticated persistence.
- **3A project provisioning:** Completed outside the app; `noura-dev` exists in Singapore with Email and Confirm Email enabled. No key is stored in Git.
- **3B schema and RLS design:** Implemented on `feat/milestone-3-supabase-schema`. The canonical migration, constraints, triggers, RLS policies, grants, and manual security plan are review artifacts only.
- **3B review/apply/runtime RLS verification:** Completed manually. Trigger creation, 21/21 postflight checks, two-user isolation, and cascade cleanup passed.
- **3C Flutter authentication/persistence integration:** Completed on `feat/milestone-3-auth-persistence`: email/password auth, signup OTP, session routing, gateway abstractions, and transactional RPC client. The initial RPC application passed 9/9 preflight and 12/12 postflight; the hardening migration passed 10/10 preflight, applied successfully, and passed 10/10 postflight. Transaction-based runtime idempotency verification passed and rolled back its test changes. The real development Flutter/Mailtrap signup, OTP, atomic persistence, Today navigation, plan/database match, and session-restoration run passed without a Welcome flash or Flutter exception.
- **Boundaries:** No automated/CLI remote SQL execution, Supabase CLI link, account reset/deletion, password reset, social/magic-link auth, production SMTP/domain claim, or future activity modules in 3C.

## 4. Food logging and nutrition database

- **Goal:** Add verified/curated food search, servings, user-created foods, diary CRUD, and deterministic summaries.
- **Dependencies:** Milestone 3 ownership/security and approved data sources.
- **4A product and data design:** Completed on
  `feat/milestone-4-food-logging`. Defines meal/date policy, separate catalog and
  private-food domains, immutable snapshots, search/logging flows, provenance,
  security/write boundaries, draft contracts, and 4B-4D acceptance gates. The
  product review finalizes the 365-day/timezone envelope, `consumed_time`,
  Vietnamese-source licensing, pre-4C manifest, and confirmation-only delete
  policies. No runtime, migration, dependency, or catalog import is included.
- **4B1 schema foundation:** Implemented on
  `feat/milestone-4b-food-schema` as one forward-only, applied and verified
  migration with
  eight empty tables, constraints, indexes, normalization/updated-at triggers,
  SELECT-only grants/RLS, a server-only idempotency ledger, and static tests. No
  client mutation path, catalog seed, remote apply, or runtime claim is included.
- **4B2a search and custom-food lifecycle:** Implemented on
  `feat/milestone-4b-food-rpcs` as an applied and verified migration with
  authenticated
  bounded search, owner-only custom-food save/archive, optimistic versions,
  semantic no-ops, pre-lock normalized-text validation, source-neutral ranking,
  and receipt-backed replay. Its corrective stale-conflict migration, sequential
  and concurrency runtime scopes, and cleanup were separately verified.
- **4B2b food-log mutations and runtime security:** Completed, applied, and
  verified. The trusted create/update/delete RPCs enforce authoritative snapshots,
  date/meal validation, owner isolation, idempotency, and optimistic versions.
  Sequential and concurrency runtime scopes passed and cleanup was verified.
- **4C curated catalog and search:** Local curation is in progress. The
  versioned Git manifest is the authoritative curation/audit record and now
  contains 40 reviewed but unpublished starter items in
  `4d3c-reviewed-v1`; catalog status remains `curation`. It is structurally
  valid but not approved, import-ready, or release-ready. The broader
  approximate 100-item 40/30/30 targets, reviewed aliases and portions, import
  tooling, and deterministic search fixtures remain future work. Each
  source/review outcome is an import gate; NIN/FAO remain cross-check candidates
  unless explicit reuse permission is confirmed. Only a future release-ready
  manifest may reach a separately reviewed renderer.
- **4C1 coverage taxonomy and evidence contract:** Implemented locally on
  `feat/milestone-4c1-coverage-contract`. It prospectively defines objective
  coverage semantics, preserves the current 40 assignments, and freezes a
  six-batch `c41`-`c100` research allocation of 7 fitness/basic, 23 Western,
  and 30 Vietnamese candidates. Closed candidate, source-selection, recipe,
  and manufacturer-label schemas define future evidence without selecting any
  food, source record, nutrient, alias, portion, recipe instance, or product.
  Further evidence population, the final global collision audit, atomic manifest population,
  owner review, aliases, portions, approval/publication, renderer/SQL, Supabase,
  and Flutter remain separately gated.
- **4C2a expansion candidate batch 01:** The owner accepted ten candidate
  identities and discovery groups for research progression only: `c41`-`c47`
  fitness/basic and `c48`-`c50` Western. The candidate-only ledger records
  full-current-catalog name and semantic review and separate cultural evidence
  for cheddar, butter croissant, and plain commercial shortbread. At that
  candidate-only stage, source selection, nutrient curation, aliases, portions,
  recipes/products, manifest population, publication, import, and release
  remained later gates.
- **4C2b source-selection evidence contract:** Version the historical v1
  source schema as a preserved contract and require v2 for future expansion
  selections. V2 makes candidate/key bindings, rejected alternatives,
  nutrient-identifier presence without amounts, preparation/edible-basis
  dispositions, risks, and separate source/batch reviews executable. This
  historical contract-only slice selected no real source: batch-01 source
  coverage was 0/10 at that stage;
  nutrient curation and manifest population remain later gates.
- **4C2c expansion source research batch 01:** Ten of ten candidate identities
  are accepted; source research for `c41`-`c50` is complete against the pinned
  Foundation and SR Legacy archives under v2. The ten selected USDA records,
  archive/provenance evidence, 30 rejected alternatives, nutrient-ID presence,
  preparation/edible-basis dispositions, and unresolved risks are recorded.
  All ten source reviews and the batch review were accepted by `project_owner`
  at `2026-10-11T17:40:00Z`: accepted source coverage is 10/10. All ten
  dispositions remain `acceptable_unspecified`; source acceptance does not
  approve nutrient amounts, canonical energy selection (including the `c44`/
  `c45` dual 2047/2048 evidence), aliases, portions, unresolved material or
  formulation details, or manifest population. After merge, the next logical
  stage is separately reviewed nutrient-amount curation for `c41`-`c50`, not
  another source acceptance or manifest population. The 40 reviewed manifest
  items and 23/10/7 coverage are unchanged; `c41`-`c50` are not manifest
  foods and release remains NOT_READY. Publication/import readiness, SQL or
  migrations, database import, deployment, Supabase access, and Flutter food
  implementation remain separately gated.
- **4C3 expansion nutrient-curation contract:** Define a separate closed
  `noura.expansion_nutrient_curation.v1` schema, validator, and explicit-path
  CLI for the complete c41-c50 batch. Bind the 10/10 accepted candidates and
  10/10 accepted source-v2 entries, preserve unresolved source constraints,
  and test exact decimals and the explicitly extended energy/zero policies
  with TEST ONLY amounts. At that contract-only stage, production nutrient
  curation was 0/10 and expansion manifest population was 0. The following
  stage was a separately audited production nutrient batch, not immediate
  manifest population; no import, deployment, or Supabase access was authorized.
- **4C4 expansion nutrient evidence batch 01:** Record all ten c41-c50
  per-100-g nutrient entries from the pinned USDA archives under the merged
  4C3.v1 contract. Candidate identities and source selections remain 10/10
  accepted; all 10 nutrient entries and 42 retained rows are independently
  audited and accepted by `project_owner`. Unresolved source risks and
  `acceptable_unspecified` dispositions carry forward. Expansion manifest
  items remain 0, the original 40-item curation manifest remains NOT_READY,
  and aliases, portions, publication, import, and Supabase deployment remain
  unapproved. Manifest-entry preparation and review remain gated by all six
  accepted expansion evidence batches and a global collision audit.
- **4C5 lean expansion evidence workflow:** Provide an archive-pinned,
  read-only draft and exception report for later accepted source batches.
  Record c51-c60 Western identities, cultural support, preparation/edible
  boundaries and collision judgments in an owner-reviewed candidate-only
  ledger and owner decision matrix. Reverify the generator against the
  accepted c41-c50 batch; c51-c60 nutrient output is blocked until accepted source-v2
  evidence exists. Screen source-v2 leads against the pinned Foundation
  and SR Legacy archives, including competing records, pastry/salt
  uncertainty and recipe ingredient/yield gaps, without accepting a source.
  The owner accepted all ten bilingual identities and preparation/edible
  boundaries for research, renamed c56 without a topping-absence claim,
  required a governed recipe for c55 pastry, and left c58 surface salt
  unspecified. The read-only archive screen records exact identity and
  nutrient/row identifiers for 22 screened records but creates zero
  source-v2 proposals. The narrow v2 amendment now binds the key from
  structured candidate fields without changing the schema or accepted
  c41-c50 evidence. The existing pending recipe representation still
  needs genuine governed recipe identities, hashes and license reviews.
  The batch-02 evidence matrix finds two conditional generic research leads
  (c56 and c58), no exact archive substitute for the eight governed-recipe
  routes, and no production-valid partial source batch under ten-candidate
  closure.
  Obtain accepted ingredient pins and measured batch yields before
  recipe evidence can be finalized. Candidate acceptance does not approve
  any source, nutrient, portion or manifest item.
  Keep the canonical 40-item manifest unchanged, with
  expansion population deferred to a separate atomic 60-item milestone after
  all six accepted batches and global collision clearance.
- **4D Flutter manual logging and diary:** Not started. Implement catalog/custom
  search, portion/grams selection, Meal 1-8/Snack, diary CRUD, snapshot totals,
  failure states, accessibility, responsiveness, and offline-safe retry behavior.
- **4D3a-c USDA evidence and starter-manifest curation:** 4D3a established the
  approved policy and closed local validator; 4D3b captured exact evidence from
  the two pinned USDA archives; 4D3c records 40/40 nutrient entries as
  reviewed/accepted and atomically populated 40 manifest items. The separate 4C
  owner review now marks all 40 items reviewed without publishing them. Coverage
  is 23 fitness/basic, 10 Vietnamese, and 7 Western discovery labels, with all
  three below target. Aliases and household/default portions remain empty;
  direct gram logging is technically supported by the backend contract. The
  manifest has three expected soft-target warnings and
  `releaseReady == false`. Coverage completion, alias and portion review,
  catalog approval, publication/import readiness, renderer/SQL/import work,
  Flutter integration, and Supabase work remain separately gated.
- **Boundaries:** AI image recognition, barcode scanning, recipes, restaurant
  integration, activity-calorie adjustment, and production food API integration
  remain outside Milestone 4.

## 5. AI food recognition

- **Goal:** Add private image upload, server-side Gemini integration, schema validation, food matching, editable review, quotas, and manual fallback.
- **Boundaries:** No client provider key; unconfirmed estimates never enter the diary.
- **Status:** Not started.

## 6. Body progress

- **Goal:** Add weight logging, accessible trends, goal history, and profile recalculation previews.
- **Status:** Not started.

## 7. Activity tracking

- **Goal:** Later add walking/running/cycling records and activity goals as a module separate from nutrition activity level.
- **Status:** Not started; not part of the current MVP patch.

## 8. Strength tracking

- **Goal:** Later add workout logging, training focus, exercise records, personal records, and appropriate progress views.
- **Architecture:** Training focus (general fitness, strength, hypertrophy, muscular endurance) remains distinct from nutrition focus, body-composition subgoal, activity level, and resistance-frequency context.
- **Status:** Not started; not part of the current MVP patch.

## 9. Achievements and progress media

- **Goal:** Later evaluate achievements, progress photos, transformation video, and related privacy/retention requirements.
- **Status:** Not started; no runtime model or storage exists.

## 10. Android tooling, device testing, and release build

- **Goal:** Install/approve Android tooling only at the planned stage, finalize application ID/signing, and validate critical flows on target devices.
- **Status:** Not started; Android tooling intentionally deferred.

## 11. Final QA, accessibility, performance, AI evaluation, and demo

- **Goal:** Complete end-to-end QA, accessibility/performance audits, AI benchmark reporting, privacy review, release notes, and graduation demo preparation.
- **Status:** Not started.

</details>
