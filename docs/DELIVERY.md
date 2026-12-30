# Hướng dẫn kiểm tra NOURA · 30/12/2026

## Chọn cách chạy

1. Để kiểm tra logic và giao diện bằng dữ liệu thử, chạy các lệnh trong [README](../README.md). Không cần tài khoản hay khóa dịch vụ.
2. Để mở ứng dụng cơ sở, sao chép [mẫu cấu hình](../config/dev.example.json) ra ngoài Git. Dùng URL HTTPS và publishable key của môi trường thử đã được cấp quyền. Chạy `flutter run -t lib/main.dart --dart-define-from-file=/path/to/dev.json` với đường dẫn thực. Nếu thiếu cấu hình, app hiện hướng dẫn cấu hình. Backend phải có schema và quyền tương thích. Không chạy migrations vào hệ thống đang dùng để thử bản bàn giao.
3. Để trình diễn đầy đủ, dùng bản Android Profile DEV 8086 đã chuẩn bị riêng, ARM64, Android 7.0 trở lên. Máy đối chiếu trước đó là Galaxy Note9, Android 10. Dùng tài khoản thử, kết nối mạng và cấp quyền mic khi thử giọng nói. Không trình chiếu thông tin đăng nhập hay ảnh cá nhân.

## Vì sao bản cơ sở khác bản demo

[Gradle](../android/app/build.gradle.kts) chọn 1.0.0-m6.86+8086 cho recordsDev. Phiên bản mặc định trong pubspec là 8084. Có nhiều bản cùng mã 8086 nên cần đối chiếu dấu kiểm SHA-256 của APK trong gói riêng. [Trình dựng nội bộ](../tool/build_m6_dev.py) dùng lib/main_m5_dev.dart, APK nền 7017 đã ghim, cấu hình client riêng và Gradle. Một số hành động phụ thuộc tài khoản thử và cờ DEV. Kho công khai không đủ để tái tạo đúng tệp APK đó hoặc tự cấp quyền truy cập. Không đặt khóa đặc quyền hay khóa nhà cung cấp AI trong ứng dụng.

- [Ứng dụng Flutter](../lib/features/) có các phần nhật ký, tập luyện, tiến trình, Tổng kết và trợ lý. [Migrations](../supabase/migrations/) lưu thay đổi schema. [Edge Functions](../supabase/functions/) xử lý các yêu cầu phía máy chủ. Có phép tổng hợp trên Flutter. Không quy toàn bộ phép tính cho máy chủ.
- [Danh mục đóng gói](../data/food_catalog/m6/retail_photos.json) có 100 mã. Kho kèm 33 ảnh Open Food Facts có ghi nguồn, [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/). 67 ảnh khác chưa xác minh quyền phân phối. Giao diện có biểu tượng dự phòng. Bài thử kiểm tên, mã và nguồn của cả 100 mục, giải mã đúng 33 ảnh công khai hoặc đủ 100 ảnh nội bộ.
- Hồ sơ GPRS vẫn dùng phân loại web_application trong project.yaml theo cấu hình hiện có. Sản phẩm trình diễn là Android. Cần đối chiếu với GVHD nếu LMS yêu cầu đổi phân loại.
- Các tài liệu có ngày cũ phản ánh từng lần kiểm tra. Không cộng dồn số ca kiểm thử nhiều phiên bản thành kết quả của một bản.

## Chạy thêm hai bộ thử độc lập

Từ gốc dự án, sau khi cài các gói theo README, chạy bộ danh mục trong thư mục riêng. Với phép thử mục tiêu theo ngày, cài PGlite vào một thư mục tạm và chỉ nạp migration được chỉ rõ. Ví dụ PowerShell

```powershell
Push-Location tools/food_catalog
dart test -j 3 --timeout 3m
Pop-Location
$dir = New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid().ToString()))
Copy-Item test/supabase/m6_past_targets.mjs $dir.FullName
npm.cmd install --prefix $dir.FullName --no-audit --no-fund --ignore-scripts @electric-sql/pglite@0.3.14
node (Join-Path $dir.FullName 'm6_past_targets.mjs') supabase/migrations/20261226002500_m6_past_targets.sql
```

PGlite dùng hai danh tính giả và bảng tối thiểu trong bộ nhớ. Kết quả không xác nhận cấu hình RLS thực tế của một dự án Supabase.
