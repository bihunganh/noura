# M4 — rà soát và sửa lát mock, v02 ngày 10/12/2026

Cập nhật sau review: owner đã duyệt D1/D2/D4/D5 và tạm chưa tính D3.
Contract hiện hành: [v03](REVIEW_M4_CONTRACT_V03_20261210.md). Bảng đề xuất,
finding và kết quả dưới đây giữ làm lịch sử trước quyết định này.

Phạm vi: workspace M4 `feat/m4-review-20261210`, HEAD nền
`baa327057527ba9c3648e0a270e02e3f05b132f7`. Chỉ review/sửa local mock.
Không sửa hoặc vận hành checkout M3, không nối app, nguồn thật hay ảnh thật,
không DEV/Auth/SQL/Storage, không emulator/tài khoản, không commit/push.

Tài liệu này bổ sung và cập nhật các chi tiết của
[contract v01](REVIEW_M4_CONTRACT_REVIEW_V01_20261210.md). Các rule đã được
duyệt trong v00 và hợp đồng M1/M2/M3 giữ nguyên; các đề xuất dưới đây chưa tự
trở thành quyết định của owner. Không sửa expected, source pins, handoff v00
hoặc receipt/manifests của lát đầu để làm chúng giống kết quả mới.

## Lỗi tìm thấy và cách sửa

| ID | Mức | Lỗi trước sửa | Sửa trong M4 | Bằng chứng |
|---|---|---|---|---|
| MR-01 | P2 | Mock báo complete cho cả khoảng rộng hơn/ngoài cửa sổ `from/to` của fixture; các dòng ngoài khoảng R05 có thể bị coi là dữ liệu đầy đủ | Chỉ phục vụ khoảng bằng hoặc nằm trong cửa sổ đã khai báo; miền ngoài phạm vi chuyển unavailable, không tổng hợp thiếu thành rỗng/đủ | Test cửa sổ rộng hơn và cửa sổ tách rời |
| MR-02 | P2 | Adapter mock bỏ qua `phase.deleted`, khiến phase đã xóa thành phase còn hiệu lực | Giữ tombstone khi ánh xạ; selection hiện có từ chối phase đã xóa | Test phase tombstone |
| MR-03 | P2 | Listener xóa/thay selection ngay trong notification nhưng lượt đọc cũ vẫn bắt đầu; chỉ kết quả trả về bị chặn | Kiểm tra lượt hiện hành trước khi gọi mỗi source, giữ kiểm tra sau await | Test listener clear/thay A→B; select sau dispose không phát sinh đọc |
| MR-04 | P2 | Chọn mốc theo thứ tự muộn→sớm làm header ngược chiều delta mà M3 đã chuẩn hóa sớm→muộn; PR thiếu đơn vị tải/số lần | Header dùng thứ tự lịch như `ProgressComparison`; vẫn gắn photo ID với ngày chọn gốc; PR ghi kg và reps, reps-only không suy ra tải | Widget test chọn ngược mốc, delta -0.50 kg, cặp p1/p3 đúng thứ tự và PR có đơn vị |

Log tái hiện trước sửa: `M4_REREVIEW_REGRESSION_BEFORE.log`, 4 FAIL / 7 PASS.
MR-04 gồm lỗi chiều mốc và đơn vị PR trong cùng ca presentation. Các lỗi trên
không làm thay đổi expected của 6 fixture gốc vì fixture không bao phủ những
đường đi này. Không có thay đổi công thức nghiệp vụ hoặc mã nguồn M1/M2/M3.

## Rà contract và sáu fixture

- Dùng lại `FoodNutrition`, `WorkoutSummary`, `ProgressComparison`,
  `progressPhotoPair`; không tính dinh dưỡng từ catalog hiện tại, không nhân
  volume theo bên, không chọn bản ghi/ảnh gần nhất.
- R01/R05: 3000 kcal, 150/300/60 g protein/carb/fat, độ phủ 2/3 ngày,
  trung bình trên 2 ngày có log, 1 buổi/1 working set, volume 100.00 kg·rep,
  delta -0.50 kg/-0.50 cm, p1/p3. R05 giữ hai biên và loại dòng ngoài khoảng.
- R02: Nutrition empty, tổng ghi nhận bằng 0, average null; các miền khác ready.
  R03: Workout empty, 0 buổi/hiệp, volume và PR null; miền khác ready.
- R04: Progress vẫn ready vì còn một mốc, nhưng delta/cặp ảnh thiếu; không biến
  cả miền thành empty và không tự bù mốc. R06: cả ba miền empty cho B.
- Cả sáu expected số liệu khớp phép kiểm độc lập Python Decimal/calendar,
  không import calculator Flutter. Receipt: `M4_REREVIEW_FIXTURE_AUDIT.json`.
  Oracle độc lập này chỉ kiểm sáu fixture một nhóm PR; không thay bộ test
  comparator/tie/group của Workout và không giả lập callback từ JSON.
- Test fixture nay khẳng định chính xác ready/empty từng miền, thay cho chỉ
  kiểm tra “khác unavailable”. Callback của R06 được kiểm bằng Future thực sự.
- Bổ sung late success/error cho từng miền; A đã hiển thị đủ rồi B pending;
  nhiều log cùng ngày vẫn chỉ tăng một ngày coverage; half-up tại đúng nửa
  đơn vị hiển thị; thiếu riêng waist không mất weight; photo ID sai không tự chọn lại.
- `complete`, `rowCount`, `revision` là giao diện adapter cần chứng minh, chưa
  phải bằng chứng đọc đủ DB. Không có atomic snapshot xuyên ba miền. Alias A/B
  không phải Auth ID và lớp này không xác thực user.
- Tất cả fixture không có target lịch sử. Không fixture nào kiểm nhánh adherence
  tính được. Cần fixture mới sau khi chốt nguồn/công thức; không sửa fixture cũ.
- Review hiện là widget với lựa chọn do host cấp, chưa có calendar/phase picker
  sản phẩm hay renderer ảnh riêng tư. Web build entrypoint chính không chứng minh
  Review đã được mount. Đây vẫn chưa phải AC-R1–R3/runtime/M4 acceptance.

## Quyết định còn cần owner chốt

Các gợi ý này chỉ để quyết định, chưa được áp dụng như policy đã duyệt.

| ID | Cần chốt | Gợi ý và tác động |
|---|---|---|
| D1 | Hợp đồng ngày xuyên ba miền: dùng ngày logic đã lưu, gồm hai biên; phase khóa đúng khoảng, custom có thể một ngày | Duyệt cách v00 đang mock. Một ngày chỉ có tổng/coverage, không có delta/cặp hai mốc. Không đổi lịch sử theo timezone máy hiện tại |
| D2 | Mẫu số Nutrition: coverage = số ngày có ít nhất một log / số ngày chọn; average chia cho ngày có log, zero-day → null | Duyệt rõ mẫu số này; một ngày có log không có nghĩa đã ghi đủ cả ngày. Tổng 0 khi complete-empty chỉ là tổng đã ghi nhận |
| D3 | Adherence: chỉ số nào, nguồn goal snapshot theo ngày, ngày nào đủ điều kiện, công thức/ngưỡng từ nguồn đã duyệt | Chưa tự đặt công thức. Hiện tiếp tục báo chưa đủ dữ liệu/hợp đồng; nhánh tính adherence và fixture có goal phải được chốt riêng trước khi tuyên bố đã hỗ trợ. Không tự bỏ tiêu chí này hoặc dùng goal hiện tại cho quá khứ |
| D4 | Khi một miền đang tải/lỗi, có giữ hiển thị các miền đã đọc thành công của cùng lượt chọn không? | Đề nghị giữ như mock: lỗi riêng từng miền, kèm thời điểm đọc; luôn xóa dữ liệu lượt/user cũ và không gọi đây là một transaction. Chưa đề xuất tuổi cache/TTL số giây khi chưa có nguồn thật |
| D5 | Số chữ số hiển thị Nutrition tổng/trung bình | Mock giữ 4 chữ số để đối chiếu. Đề nghị giao diện sản phẩm dùng 2 chữ số, half-up chỉ ở text; số lưu/tính vẫn chính xác 4 chữ số và numerator/denominator giữ nguyên. kg/cm tiếp tục 2 chữ số theo logic hiện có |

Không cần owner phê duyệt thay cho các kiểm chứng kỹ thuật: team phải tự bảo đảm
paging/count/dedup, source revision, owner/session epoch, lease M3, mapping ngày,
test lỗi và so sánh từng module. Những việc này chưa hoàn thành chỉ vì mock pass.
Quyết định D1–D5 cũng không mở quyền tích hợp hay runtime trong lát hiện tại.

## File thay đổi so với lát đầu

- Sửa `lib/features/progress_review/data/mock_review_source.dart`.
- Sửa `lib/features/progress_review/application/review_controller.dart`.
- Sửa `lib/features/progress_review/presentation/progress_review_page.dart`.
- Sửa assertions trạng thái trong `test/features/progress_review/progress_review_test.dart`.
- Thêm `test/features/progress_review/progress_review_regression_test.dart`.
- Thêm báo cáo/receipt review này và audit fixture; thêm ghi chú STATUS/DECISIONS
  chỉ trong workspace M4. Contract domain và các source snapshot M1/M2/M3 giữ nguyên.

## Kiểm tra cuối

| Lệnh | Kết quả | Log local |
|---|---|---|
| `dart format --set-exit-if-changed .` | 225 file, 0 thay đổi | M4_REREVIEW_FORMAT.log |
| `flutter analyze --no-pub` | Không issue | M4_REREVIEW_ANALYZE.log |
| `flutter test --no-pub test/features/progress_review --reporter expanded` | 39 PASS: 28 unit + 11 widget | M4_REREVIEW_FOCUSED.log |
| `flutter test --no-pub --reporter expanded` | 920 PASS / 19 SKIP | M4_REREVIEW_FULL_TEST.log |
| `flutter build web --no-pub` | Build thành công, Wasm dry run pass | M4_REREVIEW_WEB_BUILD.log |

Full suite kiểm HEAD nền + nguồn đã pin + M4 trong workspace riêng, không kiểm
toàn bộ mã M3 đang active. Hai runtime opt-in bị đặt disabled trong process test;
17 ca cần SQL fixture vẫn skip. Không xóa hoặc vô hiệu hóa test để làm pass.
Web vẫn có cảnh báo font CupertinoIcons của entrypoint hiện có; không đổi
dependency để xử lý cảnh báo ngoài phạm vi này. Không có ảnh tham chiếu để
nghiệm thu visual, không dùng Web build thay nghiệm thu Android/tích hợp.

Log riêng đợt review dùng tiền tố `M4_REREVIEW_`; không ghi đè các log/manifests
của lát đầu. Regression before/after là bằng chứng sửa lỗi local, không phải
review độc lập bởi người khác. Manifest `M4_REREVIEW_SOURCE_CHECK_20261210.json`
ghi hash nguồn M4 hiện tại và kiểm bản sao nguồn v00; receipt của lát đầu giữ nguyên.
