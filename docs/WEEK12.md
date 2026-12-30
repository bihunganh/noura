# NOURA · Tuần 12 · Android DEV 8074

Bản mã phục vụ đối chiếu tuần 14–20/12/2026, nối tiếp 657cc09. Các tài liệu mốc cũ chỉ phản ánh phiên bản ghi trong từng biên bản. Đọc báo cáo tuần trong nhánh master để xem phạm vi kiểm tra. Không đưa thông tin đăng nhập, ảnh tiến trình, APK, dữ liệu thiết bị hay các gói cấu hình DEV lên GitHub.

- [Kết quả thực nghiệm giọng tổng hợp](m6/M6_8062/metrics.csv). Mỗi hàng là một cấu hình. Chỉ so sánh trên cùng bộ câu.
- [Mã băm gốc khi kiểm 8074](m6/M6_8074/verification.json). Đây là biên nhận cục bộ trước chuẩn hóa xuống dòng Git. Dựng lại bản DEV cần cấu hình và bản nền 7017 được cấp riêng.
- [Nguồn ảnh thực phẩm](../data/food_catalog/m6/photos.json) ghi tác giả, liên kết và giấy phép từng ảnh. [Dữ liệu sản phẩm](../data/food_catalog/m6/retail_vn.json) theo ODbL 1.0, ghi công Open Food Facts contributors.
- [Danh sách minh họa](../data/food_catalog/m6/retail_photos.json) mô tả 100 ảnh dùng trong APK. Bản công khai gồm 33 ảnh Open Food Facts đã thu nhỏ và nén WebP theo CC BY-SA. Giữ riêng 67 ảnh chưa xác minh quyền phân phối. App có giao diện thay thế khi thiếu ảnh. Để chạy đủ ca giải mã 100 ảnh, bổ sung các tệp được phép từ bộ tài nguyên DEV vào assets/retail theo tên và SHA-256 trong danh sách.
- SQL trong supabase/proposals là các phương án theo từng đợt. Không chạy cả thư mục trên máy chủ. Các ca thử dùng tài khoản hoặc thiết bị thật cần môi trường riêng.
