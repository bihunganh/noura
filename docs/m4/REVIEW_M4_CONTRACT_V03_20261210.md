# M4 Progress Review — contract local v03, 10/12/2026

Trạng thái: OWNER_APPROVED_D1_D2_D4_D5_D3_DEFERRED, LOCAL_MOCK_ONLY.
Mã contract: `noura-review-local-v03` (`progressReviewContractVersion`).

Owner đã chốt trong chat ngày 10/12/2026:
“Chốt D1, D2, D4, D5 theo đề xuất. D3 tạm giữ chưa tính adherence, không tự đặt
công thức.” Owner yêu cầu cập nhật contract/UI/test trong workspace M4, tiếp tục
không sửa M3, không nối app hay dữ liệu thật.

Đây là quyết định hành vi của lát local, không phải M4 acceptance hoặc quyền
runtime/integration. Không DEV/Auth/SQL/Storage, không tài khoản/emulator M3,
không commit/push. Các source pins, fixture v00 và receipt cũ giữ nguyên.

Contract này thay phần “đề xuất/chờ owner” tương ứng D1–D5 trong
[v01](REVIEW_M4_CONTRACT_REVIEW_V01_20261210.md) và
[review v02](M4_REVIEW_FIXES_V02_20261210.md). Những tài liệu đó ghi lịch sử
trước quyết định; các finding đã sửa và số test thời điểm đó không bị đổi lại.

## D1 — ngày và lựa chọn: đã duyệt

- Một owner và cùng phase/khoảng ngày cho Nutrition, Workout, Progress.
- Dùng ngày logic đã lưu của mỗi miền; khoảng gồm cả hai ngày biên. Không đổi
  ngày lịch sử theo timezone/UTC hoặc timezone máy hiện tại.
- Phase xác định chính xác khoảng ngày, owner và version. Từ chối phase khác
  owner, đã xóa, stale version, khoảng không khớp; custom range không có phase.
- Custom range có thể chỉ một ngày: tổng và coverage vẫn có; không tính delta
  hai mốc/cặp ảnh từ cùng ngày. Không cho khoảng ngày đảo ngược.
- Hai mốc so sánh chính xác phải nằm trong khoảng. Chuẩn hóa sớm→muộn như
  `ProgressComparison`; delta = mốc muộn trừ mốc sớm. Không chọn mốc gần nhất.
  Photo ID vẫn gắn với đúng ngày chọn ban đầu, chỉ ready, không tự thay ảnh.
- Quy tắc M3 đã duyệt (phase không chồng ngày biên, một metric record/ngày/
  owner) được kế thừa, không cần duyệt lại và không thay mã nguồn M3.

## D2 — Nutrition và mẫu số: đã duyệt

- Tổng cộng từ saved nutrient totals bằng `FoodNutrition`/`FoodAmount` chính
  xác 4 chữ số thập phân; không tính lại bằng catalog hôm nay.
- Coverage = số ngày có ít nhất một log / số ngày lịch được chọn, gồm hai biên.
  Nhiều log cùng một ngày chỉ tăng một ngày coverage. Có log không có nghĩa
  đã ghi đủ thực phẩm/ngày hoặc đạt mục tiêu.
- Trung bình = tổng đã lưu / số ngày có log. Giữ nguyên numerator và denominator.
  Không có ngày có log thì average null, không hiển thị 0 thay cho thiếu average.
- Complete-empty có tổng ghi nhận bằng 0, nhưng không kết luận không ăn/tập.
  Response chưa đủ hoặc không nhất quán phải unavailable, không tổng hợp thiếu.

## D3 — adherence: tạm chưa tính theo quyết định owner

- `ReviewNutrition.adherence` tiếp tục null. Khi Nutrition đọc được, UI ghi
  “Adherence: tạm chưa tính”. Không phát sinh score, tỷ lệ hoặc công thức/ngưỡng.
- Không dùng mục tiêu hiện tại cho ngày lịch sử và không coi thiếu log là không
  đạt mục tiêu. Không tự dựng nguồn goal snapshot.
- Tạm hoãn phép tính không xóa AC-R2. Nguồn goal lịch sử, điều kiện đủ dữ liệu,
  công thức có nguồn và fixture mới vẫn cần được chốt trước khi triển khai hoặc
  tuyên bố hỗ trợ nhánh adherence. Không nghiệm thu nhánh đó từ fixture hiện tại.

## D4 — trạng thái từng miền: đã duyệt

- loading, ready, empty, unavailable riêng từng miền. Miền ready của cùng lượt
  chọn tiếp tục hiển thị khi miền khác đang tải/lỗi; miền lỗi không có partial total.
- Mỗi miền có revision và loaded-at riêng. Không mô tả ba lượt đọc thành snapshot
  transaction liên miền. Chưa đặt tuổi cache/TTL số giây cho dữ liệu thật.
- Mỗi select/refresh tạo request identity mới, xóa giá trị lượt trước ngay lập tức.
  Kiểm request trước khi bắt đầu đọc và sau await; loại late success/error.
- Host tương lai phải clear ngay khi logout/thay phiên, kể cả A→A, và quản lý
  vòng đời controller/lease. Lát này chưa có host Auth/provider/route của app.
- Adapter tương lai phải chứng minh complete paging/count/dedup/revisions;
  trường complete/rowCount tự khai báo không phải bằng chứng DB/runtime.

## D5 — hiển thị: đã duyệt

- Tổng và trung bình kcal/protein/carb/fat hiển thị đúng 2 chữ số thập phân,
  half-up ở lớp text. Tính và lưu tiếp tục chính xác 4 chữ số; không dùng double.
- Trung bình UI làm tròn một lần từ numerator/denominator chính xác. Không
  lấy trung bình đã làm tròn 4 chữ số rồi làm tròn tiếp xuống 2 chữ số.
  Ví dụ 1.0099 / 2 = 0.50495 → UI 0.50; qua 0.5050 rồi ra 0.51 là sai D5.
- `ReviewNutritionFormatting.totalText/averageText` là lớp trình bày. Giá trị
  null vẫn null; `ReviewNutrition.averageDisplay` 4 chữ số được giữ như diagnostic
  cho đối chiếu fixture cũ, không còn dùng để dựng Nutrition UI.
- kg/cm vẫn 2 chữ số theo logic Progress hiện có; PR có kg/reps, reps-only không
  suy ra tải. Không đổi WorkoutSummary, ProgressComparison hoặc nguồn M1/M2/M3.

## Fixture, implementation và ranh giới còn lại

Source fixture và revision `mock-v00-*` vẫn là dữ liệu v00, khác với version
contract hành vi v03. Sáu expected gốc không sửa, tiếp tục đối chiếu số chính xác
4 chữ số và null; widget test kiểm text 2 chữ số riêng.

Files trong lát này:

- Sửa `lib/features/progress_review/domain/progress_review.dart`: version và
  chú thích quyết định; không đổi phép tổng/trung bình, volume, PR hoặc delta.
- Thêm `lib/features/progress_review/presentation/review_nutrition_format.dart`:
  format BigInt chính xác, không mutate số liệu.
- Sửa `lib/features/progress_review/presentation/progress_review_page.dart`:
  dùng text 2 chữ số và nhãn D3 tạm chưa tính.
- Sửa hai widget/regression test file cũ cho text mới; thêm
  `test/features/progress_review/review_approved_contract_test.dart` kiểm half-up,
  carry, tránh double-round, null, số lưu không đổi và D4 ở cả ba miền.
- Cập nhật STATUS/DECISIONS/PLAN chỉ trong checkout M4, thêm manifest/log mới.
  Các tài liệu/receipt cũ giữ số liệu và ý nghĩa lịch sử, thêm dẫn chiếu v03 khi cần.

Chưa có M1/M2 range adapter thật, M3 lease/session adapter, main route/provider,
calendar/phase picker sản phẩm, renderer ảnh riêng tư hoặc runtime Android.
Các gate trên vẫn đóng; D1/D2/D4/D5 được duyệt không tự hoàn thành những tích hợp đó.

## Kiểm tra lát v03

Log dùng tiền tố `M4_APPROVED_V03_`, giữ nguyên bằng chứng các lát trước.

| Lệnh | Kết quả cuối (exit 0) | Log local |
|---|---|---|
| `dart format --set-exit-if-changed .` | 227 file, 0 thay đổi | M4_APPROVED_V03_FORMAT.log |
| `flutter analyze --no-pub` | Không issue | M4_APPROVED_V03_ANALYZE.log |
| `flutter test --no-pub test/features/progress_review --reporter expanded` | 44 PASS: 31 unit + 13 widget | M4_APPROVED_V03_FOCUSED.log |
| `flutter test --no-pub --reporter expanded` | 925 PASS / 19 SKIP | M4_APPROVED_V03_FULL_TEST.log |
| `flutter build web --no-pub` | Build thành công; Wasm dry run pass | M4_APPROVED_V03_WEB_BUILD.log |

Hai live runtime opt-in bị đặt disabled trong process test; 17 ca cần SQL fixture
vẫn skip. Các test Auth/API khác dùng double local, không phải nguồn thật. Không
xóa test để làm pass. Web còn cảnh báo font CupertinoIcons từ app hiện có, không
đổi dependency ngoài phạm vi. Build entrypoint chính không chứng minh Review đã
mount/tích hợp; widget test mới là bằng chứng thực thi UI local trong lát này.

Manifest `M4_APPROVED_V03_SOURCE_CHECK_20261210.json` lưu version, quyết định,
hash 10 file code/test M4 và contract, đối chiếu 10 bản sao nguồn với pins v00.
Không sửa các manifest cũ. Các kết quả trên không nghiệm thu M3/M4/Android hoặc
nhánh tính adherence; không mở quyền chạy bước tích hợp tiếp theo.
