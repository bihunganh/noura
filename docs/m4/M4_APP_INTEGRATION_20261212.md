# M4 Progress Review trong app NOURA ngày 12/12/2026

> Mốc tiếp theo sau khi owner cho phép kiểm tra DEV được ghi riêng tại
> [Android 6001](M4_ANDROID_6001_20261212.md). Phần dưới là kết quả trước khi chạy DEV.

**Đã nối app trong workspace M4 và kiểm tra local. Chưa nghiệm thu M4 trên Android DEV.**
Owner đã cho phép nối app trong M4 sau C11. Checkout M3 giữ nguyên.
Lát này không dùng tài khoản, thiết bị, emulator, DEV, SQL hoặc Storage thật.

## Cách vào và phạm vi

Trong app thường, sau đăng nhập và hoàn tất hồ sơ, mở **Tiến trình → Xem tổng kết giai đoạn**.
Route được bảo vệ `/progress/review` dùng provider của app. Có thể chọn khoảng ngày,
kể cả một ngày, tải lại hoặc chọn giai đoạn khi có nguồn Progress.
Màn fixture độc lập không được dùng làm nguồn dự phòng.
Bản candidate riêng của M3 giữ giới hạn điều hướng cũ.

- D1/D2/D4/D5 theo [contract v03](REVIEW_M4_CONTRACT_V03_20261210.md).
  Dùng chung khoảng ngày logic gồm hai biên. Độ phủ tính số ngày có log trên số ngày chọn.
  Trung bình chia cho ngày có log, thiếu mẫu số thì để trống. Từng miền có thời điểm đọc
  và trạng thái riêng. Giữ độ chính xác sẵn có trước khi làm tròn hiển thị.
- D3 tiếp tục hoãn. Không tính adherence hay suy ra mục tiêu lịch sử.
- Review dùng metadata ảnh sẵn sàng theo đúng ngày và ID. Có thể chọn hai mốc theo
  thứ tự ngược. Chưa tải hoặc hiển thị nội dung ảnh riêng tư trong Review.

## Nguồn và thay đổi

Nhánh `feat/m4-review-20261210`, HEAD `baa327057527ba9c3648e0a270e02e3f05b132f7`.
Bản làm việc có thay đổi chưa commit. Không thể phục dựng từ HEAD đơn lẻ.

- [67 đầu vào Flutter từ C11](M4_APP_C11_INPUTS_20261212.json) được đối chiếu
  với manifest build C11 `source.json` có SHA-256
  `9c72157a2ca054ec07b5503e4ee02faffa1b67e25a389a3bc82c6b4550a3618e`.
  Có 59 file mới, 7 file trên nền sạch và 1 file domain đã trùng. Không đưa
  entrypoint QA, cấu hình tài khoản hay tài sản riêng tư vào gói.
- [Danh sách thay đổi và SHA-256](M4_APP_CODE_DELTA_20261212.json) ghi 76 file mã,
  test và pubspec so với workspace trước lát này. Trường `before` null chỉ file mới.
  Sáu đầu vào C11 được điều chỉnh trong M4 sau đối chiếu gồm main, router,
  ProgressController, SupabaseProgressGateway, ProgressPage và auth_routing_test.
  `http` và `crypto` dùng phiên bản đã khóa. Không nâng dependency.
- `lib/app/`, `lib/main.dart` và `lib/features/progress_review/` nối route,
  `review_providers.dart`, `review_app_host.dart`, `review_progress_gateway.dart`,
  `review_route.dart` và `progress_review_page.dart`. Host hủy kết quả khi đổi
  phiên hoặc nguồn, loại lượt trả muộn và dùng controller riêng để giữ nháp Progress.
- M1 dùng `SupabaseNutritionDiarySource.captureDay`. Một phản hồi mỗi ngày với exact
  count, phân trang local và SHA-256 từ dữ liệu đã lưu cùng updated_at. Đây là
  revision nội dung quan sát được, không bảo đảm giao dịch xuyên ngày. Ngân sách
  kỹ thuật ban đầu là **31 ngày** do đọc tuần tự. Khoảng dài hơn báo M1 unavailable
  và giữ M2/M3 độc lập. Đây là file duy nhất khác trong 10 pin v00. Fixture, pin
  lịch sử và expected của sáu ca được giữ nguyên.
- M2 dùng `captureReviewWorkoutHistory` và logic Workout hiện có, kiểm identity,
  snapshot, số bản ghi và các trang lịch sử.
- M3 dùng `readWithDecoder` và decoder C11. Gắn nonce của request và số dòng từng
  loại với snapshot, scope và kết quả sau kiểm tra context, lease, dọn transport.
  Receipt và projection dùng đúng lượt đọc. Xác minh lại owner, phiên bản, khoảng
  và trạng thái phase trước khi đọc M1/M2 theo phase. Nếu chọn theo ngày thì lỗi
  M3 chỉ ảnh hưởng thẻ Progress.

## Kiểm tra local

Hai test file mới nằm trong `test/features/progress_review/`. `review_app_host_test.dart`
kiểm route, phiên, khoảng một ngày và 32 ngày, refresh, cặp ảnh, stale phase,
kết quả trả muộn và sáu fixture qua decoder/controller/projection C11 với UUID
giả lập. `review_diary_source_test.dart` dùng HTTP MockClient, kiểm ngày trống,
thiếu dòng và đổi phiên. Transport và context của M3 ở các ca app vẫn là giả lập.

| Lệnh | Kết quả |
| --- | --- |
| `dart format --set-exit-if-changed .` | 308 file, 0 thay đổi |
| `flutter analyze --no-pub` | Không có lỗi hoặc cảnh báo |
| `flutter test --no-pub test/features/progress_review --reporter expanded` | 373 đạt |
| `flutter test --no-pub --concurrency=2 --reporter expanded` | 1.270 đạt, 19 bỏ qua |
| `flutter build web --no-pub` | Thành công |
| `flutter build web --no-pub --dart-define=NOURA_REVIEW_FULL_READ_V1=true --output=build/web_review_read` | Thành công |

Hai build web có cảnh báo thiếu font CupertinoIcons. Build chỉ kiểm biên dịch.
Các test SQL và runtime cần môi trường riêng vẫn bỏ qua. Giữ hai opt-in
`NOURA_M2_RUN_D2` và `NOURA_M2_REAL_AUTH_PREFLIGHT` ở trạng thái tắt.

## Việc còn chờ

1. Trước khi bật `NOURA_REVIEW_FULL_READ_V1` cho bản chạy, xác minh môi trường
   đích thực hiện full-read v1, trả đủ phase của owner, đủ metrics/ảnh trong khoảng
   và báo lỗi khi quá giới hạn. So khớp số dòng lúc giải mã không phát hiện được
   server cắt dữ liệu âm thầm. Cờ mặc định tắt, không mở quyền ghi hoặc Storage.
2. Khi có quyền chạy DEV, kiểm đường đọc thực của cả ba miền, count/revision M1,
   lịch sử M2, nonce/context/thời gian M3, chuyển phiên A→B→A, logout và dữ liệu thiếu.
   Đối chiếu lại mốc C11 ngày 20–26/11/2026 với dữ liệu kiểm thử được phép dùng.
   Đo thời gian khi đọc dài ngày trước khi điều chỉnh ngân sách M1.
3. Phần xem ảnh thật cần luồng media riêng đã được cho phép và kiểm tra thu hồi
   khi đổi phiên. D3 chờ nguồn goal lịch sử và quy tắc được duyệt. Kiểm tra UI
   Android và ghi bằng chứng M4 riêng trước khi nghiệm thu.
