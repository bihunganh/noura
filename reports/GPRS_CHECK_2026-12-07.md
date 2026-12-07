# Đối chiếu mẫu báo cáo ngày 07/12/2026

Hai bộ mẫu DATN-K64-SV105 được đối chiếu với các tệp báo cáo đã có trên nhánh mặc định `master`.

- Tuần 10: đúng đường dẫn `reports/week-10/report.yaml`, project ID `DATN-K64-SV105`, khoảng ngày 30/11–06/12/2026; không còn cờ `draft: true`; hai declaration đều true; các tệp minh chứng được liệt kê trong manifest đã có trong repo.
- Sửa lỗi định dạng manifest tuần 9: chuỗi ký tự `\n` nằm trong comment từng làm `schema_version` bị tính là comment. Thay bằng xuống dòng thật, giữ nguyên danh sách minh chứng rỗng.
- Bổ sung nguyên bản bốn JSON schema và `scripts/validate_submission.py` từ bộ tuần mẫu; kiểm tra báo cáo bằng `python scripts/validate_submission.py --reports`.
- Sửa `resources.mvp_scope` sang tài liệu tồn tại trong repo; tài liệu này ghi lại phạm vi hiển thị trên LMS, không coi hồ sơ là đã được GVHD duyệt.
- Bộ kiểm tra cấu trúc tổng quát của mẫu yêu cầu `src/` và `tests/`; repo Flutter dùng `lib/` và `test/`. Đây là khác biệt cấu trúc còn cần xác nhận với GVHD/LMS. Không tạo thư mục giả để tuyên bố đạt kiểm tra cấu trúc.
- Loại/profile `web_application` trong mẫu xuất chưa khớp mô tả ứng dụng di động trên hồ sơ; chưa tự thay loại đánh giá.

Ảnh LMS ngày 07/12 hiển thị repo `bihunganh/noura` có trạng thái `ok`, hồ sơ `Nháp`, và thông báo chờ GVHD duyệt kế hoạch, sau duyệt hệ thống mới quét/ghi nhận. Không thể kết luận LMS đã nhận báo cáo chỉ từ việc GitHub push thành công; cần trạng thái quét/nộp từ chính LMS.
