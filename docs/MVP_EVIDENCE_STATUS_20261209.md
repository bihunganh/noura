# Tình trạng gói MVP — 09/12/2026

Ảnh LMS ghi lần quét cuối09/12/2026 02:30, commit56f90a7. Lần này hệ thống **đã quét** và đã đọc các tệp báo cáo; thông báo “gói MVP 0/6” là tình trạng sáu nhóm minh chứng, không phải thiếu báo cáo tuần10.

| Nhóm LMS | Đã bổ sung trong commit này | Giới hạn cần tiếp tục |
|---|---|---|
| Hệ thống chạy end-to-end | README phân biệt master với runtime; hai ảnh Nutrition đã xem và bản ghi kiểm tra | Chưa có video thật; chưa nghiệm thu một APK nối đủ Nutrition/Workout/Progress/Review/AI |
| Bảng số đo chính | `evidence/mvp/results/*.csv` và `scripts/reproduce_results.py` | Bảng tái xử lý snapshot đã quan sát, không phải chạy lại backend, SUS hay độ trễ |
| Bộ kiểm thử + log | Log Nutrition416PASS; log M3 và receipt ngày09/12 | Full M3 có1404PASS/25SKIP/1FAIL; file riêng31PASS không xóa lỗi full-suite |
| Bảng đối chiếu đề cương | `docs/proposal-compliance.md`, đối chiếu F01–F16/NF và trích yêu cầu | Tự đánh giá, các điều chỉnh chưa được coi là GVHD phê duyệt |
| Kịch bản demo + video dự phòng | `defense/demo-script.md` | Video dự phòng vẫn chưa có, không đăng ký video giả |
| Dữ liệu/ảnh minh chứng | Dữ liệu thử A/B không định danh, source/basis và ảnh UI từ lượt thử | Hai ảnh UI không thay ảnh Progress; không dùng ảnh cơ thể cá nhân |

Gói này chỉ bổ sung minh chứng và tài liệu. Chưa có xác nhận LMS tăng lên bao nhiêu mục; phải chờ quét commit mới và GVHD xác minh. Không đặt số0/6 thành6/6 trong tài liệu.

## Việc chủ dự án cần làm trên LMS

Thông báo còn thiếu cam kết liêm chính học thuật Module00 là một thao tác cá nhân: mở học liệu Module00, đọc cam kết rồi tự xác nhận. Commit trên GitHub không thay thao tác này. Không tạo tệp tự xác nhận hoặc bấm thay khi chưa đọc cam kết.

## Phiên bản và giới hạn

master trong đợt này là nhánh báo cáo, không chứa toàn bộ M3 local. M2 có commit runtime riêng `baa327057527ba9c3648e0a270e02e3f05b132f7`; M3 còn có thay đổi chưa commit. Lượt M3 mới nhất đọc ở thời điểm chuẩn bị hồ sơ là chẩn đoán offline09/12, M3 PARTIAL. Bằng chứng trước đây giữ đúng ngày, không được gọi là test mới của commit báo cáo.
