# Nền đọc nhật ký dinh dưỡng — 29/11/2026

## Kết quả và giới hạn

Nền đọc riêng đã qua năm kiểm tra máy và một phiên phản biện độc lập trong chat.
Kết quả kỹ thuật là REVIEWED; lượt audit của controller vẫn BLOCKED, không phải
ACCEPTED. Không sửa log/verdict cũ để hợp thức hóa kết quả.

Snapshot bất biến, nhóm Bữa 1–8/Ăn phụ và tổng kcal/protein/carb/fat dùng số
thập phân cố định bốn chữ số từ tổng đã lưu. Không tính lại lịch sử từ catalog
hay lượng gram hiện tại. Ngày đọc lịch sử hợp lệ không bị giới hạn cửa sổ ghi.
Reader kiểm tra chủ/ngày, trùng ID, trang quá lớn/không tiến triển, đòi kết thúc
rõ ràng và giới hạn 20 trang × 100 dòng. Ngày rỗng khác lỗi; không trả dữ liệu
dở dang, cache dùng chung hay chi tiết backend. Mỗi chuyển trạng thái xác thực
phải cấp identity mới, kể cả A → B → A; kiểm tra trước/sau tải và trước trả kết quả.

Mã mới:

- [Snapshot và tổng theo ngày](../lib/features/nutrition_diary/domain/nutrition_diary_read.dart).
- [Reader kiểm soát phiên/phân trang](../lib/features/nutrition_diary/data/nutrition_diary_reader.dart).
- [Kiểm thử tổng hợp](../test/features/nutrition_diary/nutrition_diary_reader_test.dart).

Chưa có adapter Supabase, vòng đời provider, router hay giao diện Today/Diary
thật trong app chính. Pilot offline giữ nguyên, không dùng owner đó cho tài khoản
thật. Test reader không chứng minh UI/provider/RLS cách ly phiên. Nguồn thật còn
phải bảo đảm thứ tự, đủ trang dưới giới hạn server và xử lý thay đổi giữa các
trang; nhiều trang không mặc nhiên là một transaction/snapshot DB nhất quán.
Số JSON được kiểm tra theo biểu diễn sau khi giải mã; muốn xét token JSON gốc
phải giữ token dạng text ở transport.

## Bằng chứng

Lượt triển khai `NOURA-DIARY-READ-FOUNDATION-20261129` giữ NEEDS_FIX sau ba vòng.
Vòng đầu có lỗi biên dịch test/lint; hai vòng sau qua analyze, 342 tests, Web và
diff check nhưng còn format. Quản lý chạy Dart formatter sau khi lượt dừng:
chỉ xuống dòng một lời gọi trong test, có receipt trước/sau và diff.

Hai audit sau đó đều giữ BLOCKED: `20261128-200718-22cd99a3a8` bị chặn do developer
ghi nhầm role reviewer; `20261128-201117-e5402f1259` hết hạn mức CLI trước khi
developer trả báo cáo. Cả hai đã chạy đủ năm kiểm tra trên cùng bản cuối, đều qua.
Quản lý và phiên phản biện trong chat đối chiếu hash nguồn hiện tại cùng snapshot
đã dùng để kiểm tra, hash task và các log stdout/stderr. Bản phản biện mới được
ghi riêng; không dùng báo cáo sai role làm bằng chứng nghiệm thu controller.

Các lệnh đã qua trên bản cuối (342 tests, trong đó 12 mới):

```text
dart --suppress-analytics format --output=none --set-exit-if-changed .
flutter --suppress-analytics --no-version-check analyze --no-pub
flutter --suppress-analytics --no-version-check test --no-pub --reporter expanded
flutter --suppress-analytics --no-version-check build web --no-pub
git diff --check HEAD
```

Kiểm tra mới bao phủ tổng chính xác/snapshot, lịch sử/leap/rollover, dữ liệu sai,
phân trang, lỗi/retry và sign-out/đổi tài khoản/A → B → A. Web còn cảnh báo font
CupertinoIcons đã có trước. Kiểm tra khoảng trắng sau khi stage bao phủ file mới.
[Receipt và phản biện](ai/evidence/nutrition-diary-read-20261129.json).

## Android/backend và việc tiếp theo

Chủ dự án đã chọn Pixel_7 Android 36. Đã boot AVD hiện hữu bình thường và đọc
metadata/hash APK: emulator-5554, API36, x86_64, boot_completed=1.
com.example.noura 1.0.0 đã cài; com.example.noura.fooddev chưa cài. Entry point
và Git SHA của APK hiện hữu chưa xác định. Không wipe/reset, cài/gỡ/thay app
hay đọc dữ liệu riêng. Đây không phải nghiệm thu Android của mã hiện tại.
[Metadata](ai/evidence/android-target-20261129.json).

Auth Supabase trả HTTP200, REST ẩn danh HTTP401; trang quản trị trong trình duyệt
chat yêu cầu đăng nhập. Chưa xác minh live schema/RLS/RPC hay giải quyết mâu thuẫn
tài liệu migration. Không lưu key/token/body phản hồi hoặc nhật ký cá nhân.
[Kiểm kê trước boot](ai/evidence/environment-readonly-20261129.json).

Tiếp theo: đăng nhập đúng Supabase project, đối chiếu metadata/quyền chỉ đọc,
sau đó nối adapter/provider/UI vào Today/Diary và nghiệm thu Pixel_7 với kế hoạch
bảo toàn app/dữ liệu hiện hữu. Thao tác ghi chờ chốt khác biệt snapshot/ngày.
Không có migration, catalog publication, thay dependency hay release ở mốc này.
Các phần Workout, Progress và AI vẫn thuộc đề cương đã duyệt.
