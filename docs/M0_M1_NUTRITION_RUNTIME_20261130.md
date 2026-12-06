# M0/M1 — Nutrition Android cốt lõi, ngày 30/11/2026

## Kết luận và phạm vi

**ACCEPTED_CORE_DEV_ANDROID — M0/M1 đã đóng trong phạm vi được duyệt.** Đã kiểm
luồng chính và các phép thử runtime mô tả dưới đây trên **Pixel_7 API36, APK4003**, backend
**noura-dev** và sáu món gram-only được owner duyệt. Phân biệt nguồn/môi trường:
không phải production, toàn bộ đồ án hoặc verdict ACCEPTED của workflow CLI.
[Quyết định nghiệm thu](ai/evidence/m0-m1-runtime-20261130.acceptance.json) ghi
verdict độc lập **PASS_CORE_DEV_ANDROID**, không còn finding chặn mốc. Receipt
runtime/candidate bên dưới giữ nguyên snapshot trước verdict, không viết lại
pending flags của các lượt trước để làm lịch sử trông nhất quán.
[Receipt cuối](ai/evidence/m0-m1-runtime-20261130.final.json) chứa source/build/
checks và các quan sát mới. [Receipt giữa lượt](ai/evidence/m0-m1-runtime-20261130.json)
vẫn giữ nguyên trạng thái A đã kiểm tra/B còn chờ tại thời điểm ghi.

Baseline HEAD `cd3d1d0a98e88d2257e62b73ef036f1a9605cb90`; working tree có thay đổi
chưa commit được giữ. APK ràng buộc nguồn bẩn bằng SHA256 từng file, không chỉ
Git SHA. APK đã kéo từ máy ảo có hash trùng chính xác với bản build đã kiểm tra:
`c831bc407f0bff3e89203935a7445655c564a9f88998482ec5e1610d535b095b`.

## Phần đã triển khai và sửa lỗi

- Today/Diary đọc Supabase, chung bộ lọc ngày và cộng persisted snapshots bằng
  fixed decimal; không đọc catalog để tính lại lịch sử. Exact count, giới hạn
  tải và kiểm đầy đủ response ngăn tổng thiếu; stale/session/date guard giữ
  kết quả của phiên cũ khỏi giao diện.
- Add tìm món qua `search_foods`, hiển thị nguồn/chế biến/phiên bản/attribution,
  nhập gram và ngày/bữa, xem preview rồi xác nhận ghi qua `log_food_entry`.
  Catalog gram ban đầu trống, không suy ra khẩu phần. Client không gửi owner
  hoặc quyết định nutrition facts; backend tính và chụp snapshot.
- Pending write Android dùng SQLite riêng, lưu key/payload trước gửi. Kết quả
  chưa rõ giữ nguyên command, khóa sửa và chỉ retry chủ động cùng key. Không tự
  retry mutation; request pin bearer để draft A không chạy bằng token B.
- Auth stream dùng chung tránh replay login cũ cho controller gắn muộn, từng
  khiến Today/Add kẹt chờ profile. Regression SDK thật tái hiện before-fix fail,
  after-fix pass; có bootstrap lại/chuyển user/refresh.
- Hai bảng món riêng/catalog có thể trùng UUID; provenance chỉ gắn theo đúng
  `source_kind`. Model và regression SDK chặn gắn nguồn USDA cho món riêng.

## Hợp đồng và tập dữ liệu

Q3 đã chốt app chính theo Supabase: local hôm nay tới365ngày trước, serverUTC
envelope bảo vệ; history dùng snapshot, sửa món/lượng tương lai tạo snapshot
mới từ nguồn đang chọn. Pilot SQLite giữ hợp đồng riêng.

Q4 duyệt riêng dev6 gram-only trên noura-dev; import/postflight đúng6bản ghi,
alias0/portion0. [Chính sách](FOOD_CATALOG_M1_GRAM_ONLY_V1.md) và
[receipt import](ai/evidence/m1-dev-catalog-6/postflight.json). Canonical40 giữ
40reviewed/0published, nguyên hash; không suy ra quyền publish cả40/production.
Ngày lấy nguồn chỉ có độ chính xác ngày, không tuyên bố giờ truy xuất chính xác.

Metadata11bảng/RLS và sáu foodRPCbody đã đối chiếu. Nguồn LF và remoteCRLF có
digest byte khác nhau; chuẩn hóa LF cho kết quả khớp. Năm RPC trong probe v2
được pin bằng đúng rawCRLF digest đã tái tạo độc lập từ nguồn, không bỏ guard.
Không tuyên bố mọi migration lịch sử hoặc mọi miền backend đã đồng nhất.

## Ma trận nghiệm thu theo cấp kiểm thử

| ID/cấp | Kết quả và minh chứng | Giới hạn |
|---|---|---|
| Format/analyze/build | 141files/0changes, analyze sạch, Web và Android debug build PASS | Web build không thay native |
| Automated | 416tests PASS; 35 mới từ slice381; SDK provenance9tests và auth3regressions | Không gọi fake/loopback là remote |
| Source review | PASS,14Dartfiles và policy gram-only được gắn hash | Review nguồn riêng, không relabel CLI |
| AC-N1 native | A/B tìm `uc ga` ra2món thật; chọn c01sống, nguồn đúng, gram trống. Query không khớp trả0cards và gợi ý tìm lại | Paging/stale/thiếu nguồn/lỗi do unit/widget/SDK kiểm |
| AC-N1 backend | B tìm được món riêng mới tạo trong transaction; A không đọc/tìm/ghi được món đó | SQL authenticated claims, không trích JWT |
| AC-N1 alias | Alias riêng biệt của B có positive match_rank3 trước khi log; A không search/read được alias ấy | Món/alias mới chỉ nằm trong transaction hoàn tác |
| AC-N2 native | A xác nhận123.4567g, B234.5678g/Bữa1/ngày30-11; thông báo lưu, Today/Diary đúng; app restart giữ phiên/1log | Không UI sửa/xóa/tạo món riêng |
| AC-N2 ambiguity | Controller/widget/SQLite và SDK kiểm validate, durable-before-send, restore, không tự resubmit, double-confirm, timeout503/receipt lỗi/retry cùng key | Chưa gây mất response thật trên Android |
| AC-N2 backend | Log mới321.0987g; replay cùng key/payload vẫn1row/cùngID; đổi payload23505; update mới lênv2 rồi stalev1PT409; delete mới/replay đúng | Toàn bộ nằm trong transaction đã ROLLBACK |
| AC-N3 native | A→B→A không lẫn fixture; A138.3kcal/B262.7kcal; ngày29 có bản ghi cũ riêng, về30 khôi phục đúng. A qua cold boot/update4003 giữ phiên/dữ liệu | Không thay đổi nguồn catalog để diễn thử |
| AC-N3 exactDB | Hai chủ khác nhau; ngày/bữa/gram, bốn snapshot và basis nguồn đều khớp numeric round4 | Chỉ hai fixture được ràng buộc; không tuyên bố tổng mọi ngày |
| AC-N3 reader | Tests cộng snapshot/decimal, nhiều bữa/trang, sai owner/ngày, truncation, lịch sử khác nguồn hiện tại và lỗi khác ngày rỗng | Giới hạn tải2000: vượt cap phải báo lỗi |
| AC-N3 đổi nguồn | Source món riêng mới đổi v1→v2/doubledbasis, toàn bộ row log75g cũ vẫn giữ75kcal/15carb/7.5protein/.75fat. Explicit edit log mới mới đổi snapshot thành150/30/15/1.5,v2 | Không sửa món/log hiện hữu; probe v3 đã ROLLBACK |
| AC-S1/S2 phần Nutrition | Native A/B qua SDK thật; SQL role RLS own1/cross0 và profile, catalog6; private source denied; grant ledger/directwrite bị khóa. AnonymousREST thật401/42501 | SQL role test khác targeted JWT REST; chưa là AC-S1 toàn đồ án |
| AC-E1 nền Android | Package/entrypoint/source/build/hash/chữ ký và installedAPK bằng build; app restart/coldboot/update bảo toàn theo phạm vi quan sát | Cross-module/ACT trong AC-E1 chờ M6 |

Actual exact persisted, không chỉ expected:

| Fixture | Gram | kcal | Protein | Carb | Fat |
|---|---:|---:|---:|---:|---:|
| A |123.4567|138.2715|27.7778|0.0000|2.3827|
| B |234.5678|262.7159|52.7778|0.0000|4.5272|

Đây là dữ liệu thử đã được phép, không phải chế độ ăn thực. Ngày29 có sẵn một
mục ức gà nướng100g,165.0kcal/31.0protein/0carb/3.6fat; chỉ đọc, không tạo/sửa/xóa
trong lượt này. Không giả định ngày lịch sử hoặc toàn tài khoản đều trống.

## Probe, lỗi được giữ và hoàn tác

[RLS chỉ đọc](ai/evidence/m0-m1-runtime-20261130/rls-readonly-observed.json) và
[exact snapshots](ai/evidence/m0-m1-runtime-20261130/snapshot-exact-observed.json)
đã chạy trên đúng project; hash input và clipboard editor khớp trước Run.
[Probe replay v2](ai/evidence/m0-m1-runtime-20261130/rollback-capability-v2-observed.json)
chỉ tạo món riêng và log mới, chỉ update/delete log mới, kiểm fixture A/B hiện
hữu và catalog nguyên vẹn rồi ROLLBACK. Postflight trusted-admin READONLY độc lập
cho `synthetic_food_absent=true`, `probe_receipts_absent=true`.

Probe đầu dừng trước ghi vớiP0001 vì so rawMD5 với nguồn LF. ExplicitROLLBACK
được gửi; diagnostic chỉ đọc chứng minh CRLF/LF là nguyên nhân. Giữ nguyên
[lỗi v1](ai/evidence/m0-m1-runtime-20261130/rollback-capability-v1-failure.json)
và SQL gốc. V2 đổi đúng5digestpins/header, các guard/transaction/RPC không đổi;
reviewer tái tạo đủ5rawdigests từ nguồn. Không relabel lượt lỗi thành PASS.
Không lưu snippet hoặc token/password/UUIDowner trong bằng chứng.

[Probe bổ sung v3](ai/evidence/m0-m1-runtime-20261130/rollback-capability-v3-observed.json)
đóng hai ca do phản biện yêu cầu: alias dương tính có quyền và snapshot cũ không
đổi sau đổi nguồn. Có kiểm explicit edit resnapshot theo nguồn hiện tại, đúngQ3.
Postflight mới trusted-admin READONLY: food/alias/receipts đều absent=true.

## Giới hạn còn công bố và bàn giao

- Web/nonAndroid chưa có durable pending store nên chặn ghi rõ ràng; read dùng
  được. Android là đích chính; không tuyên bố Web write đã nghiệm thu.
- Nutrition mới dùng tiếng Việt; một số nhãn shell/onboarding/datepicker còn
  tiếng Anh trong bản hiện tại, cần hoàn thiện tính nhất quán trước demo cuối.
  Không coi việc đóng chức năng Nutrition là nghiệm thu toàn bộ ngôn ngữ/UX.
- Chưa có UI sửa/xóa log, tạo món riêng; các probe backend không phải UX đã làm.
- Ca mạng/response mơ hồ trên native chưa được gây lỗi thật; đã kiểm các lớp
  controller/widget/SQLite/SDK và replay backend riêng. M6 cần thêm resilience
  trên release candidate và dữ liệu tích hợp; không gọi các lớp đó là cùng một E2E.
- AC-S3 xuất/xóa dữ liệu, quyền ảnh, AC-E2/E3 usability/performance và AC-S1/E1
  xuyên module chưa đạt. M2Workout/M3Progress/M4Review/M5AI/M6 vẫn là kế hoạch.
- M0/M1 core dev đã qua phản biện đóng mốc; không phải release hoặc hoàn thành
  đồ án. Bước tiếp theo M2Workout cốt lõi, rồi M3Progress; chưa triển khai các mốc
  đó. Q1/Q2/Q5/Q6 còn mở, Q3/Q4 đã chốt.
- Hai ca alias/snapshot do phản biện yêu cầu đã chạy backend và postflight v3
  PASS, đã được phản biện cuối chấp nhận; không dùng unit test thay bằng chứng này.

Build exit0 nhưng vẫn có cảnh báo hiện hữu về font Cupertino trong bản Web,
SDK XML và native access của Gradle; giữ log gốc, không nâng toolchain/dependency
để che cảnh báo. Không có lỗi analyzer hoặc test bị bỏ để vượt kiểm tra.

## Bảo toàn và file liên quan

Ảnh QA/log/build gốc:
`C:/Users/naru miner/AppData/Local/NouraAI/validation/20261130-m0m1-runtime/`.
Repo giữ transcript/probe đã lọc ở `docs/ai/evidence/m0-m1-runtime-20261130/`.
Hash mọi lib/test và phần lịch sử7tài liệu được đối chiếu; canonical40 và DOCX
đề cương giữ nguyên. Source từ lần416tests/build đến runtime không thay đổi.

APK update cùng chữ ký, firstInstallTime vẫn `2026-09-09 00:49:53`; không wipe,
uninstall/reset app data. Cold boot dùng `-no-snapshot-load` vì QuickBoot cũ từng
đưa APKversion1 trở lại. Bản hiện cài4003 và phiênA đã được kiểm lại.

Đã sửa main/router/auth, Nutrition UI/controllers/adapters/pending store và
tests tương ứng; cập nhật8tài liệu điều hành/board, append DECISIONS và report/
evidence mới. Không sửa dependencies, migrations/schema/grants/RLS, canonical40,
workflowcontroller hoặc đề cương. Runtime được phép gồm dev6import, updateAPK,
app/AVDrestart, fixtureA/B và transactionprobe đã hoàn tác. Không stage/commit/
push/PR/merge; trạng thái Git hiện hữu được giữ.
