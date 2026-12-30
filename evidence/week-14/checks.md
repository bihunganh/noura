# Kiểm tra bàn giao · 30/12/2026

Phạm vi là mã nguồn DEV 8086 trên Windows, Flutter 3.44.2 và Dart 3.12.2. [Mã app](https://github.com/bihunganh/noura/commit/5bab953560dd7569c0eea63c9b3a9ae4462f740d) lấy từ bản làm việc M6, [bài thử ảnh](https://github.com/bihunganh/noura/commit/2edb8a94e27982dab36256afe9013daa9d322e99) phân biệt bộ công khai và nội bộ. Dùng [hướng dẫn cài đặt](../../README.md) và [phép thử bổ sung](../../docs/DELIVERY.md).

| Kiểm tra | Kết quả quan sát |
|---|---|
| Định dạng | 671 tệp, không cần thay đổi |
| Phân tích tĩnh | Lần đầu thiếu cấu hình package cho tools/food_catalog. Sau khi chạy dart pub get riêng, không còn lỗi hay cảnh báo |
| Flutter trên bản sao riêng | 3.494 đạt, 25 bỏ qua, 0 lỗi. Có các ca cần bộ dữ liệu kiểm thử PostgreSQL. Không tính ca bỏ qua là đạt |
| Ảnh sản phẩm | Chạy riêng bài 8072 trên 33 ảnh công khai, đạt. Kiểm tra đối chiếu mã và nguồn cho 100 mục |
| Web | Biên dịch lib/main.dart thành công. Có cảnh báo thiếu phông CupertinoIcons. Chưa kiểm tra giao diện Web bằng mắt |
| Mục tiêu ngày trước | PGlite 0.3.14 với migration 20261226002500, đạt các kiểm tra khoảng ngày, khôi phục khi lỗi, sửa, bỏ, phiên bản cũ, quyền chủ và khách |
| Hồ sơ | Bốn bài thử Python đạt. Hai CSV MVP khớp dữ liệu lịch sử. Số liệu tuần 14 được kiểm tra ở mức tổng hợp, không công bố phiếu cá nhân |

Đối chiếu 338 tệp Dart trong lib với bản làm việc 8086 sau chuẩn hóa xuống dòng. Không có sai khác. Đợt này không cài APK, không thực hiện phép thử trên máy người dùng, không triển khai backend. Không suy ra nghiệm thu production hay xác nhận của GVHD.

Bộ thử CLI biên soạn danh mục chạy riêng, không cộng vào 3.494 ca Flutter. Lần chạy đầu có ca kiểm tra ngày phát hành Survey vượt 30 giây. Hướng dẫn dùng giới hạn 3 phút cho từng ca CLI để kiểm tra lại. Chưa tính bộ phụ này vào kết quả nghiệm thu app.
