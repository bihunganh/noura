# Phạm vi MVP NOURA khai báo trên LMS

Em ghi lại phạm vi đang hiển thị trên hồ sơ LMS ngày 07/12/2026 để đối chiếu với báo cáo. Hồ sơ vẫn ở trạng thái Nháp, chờ GVHD duyệt kế hoạch; nội dung dưới đây chưa phải quyết định phê duyệt hoặc kết quả nghiệm thu của thầy.

Ứng dụng di động NOURA cho phép người dùng tạo hồ sơ và mục tiêu; ghi nhật ký dinh dưỡng, buổi tập và chỉ số cơ thể; theo dõi tiến trình theo khoảng thời gian hoặc giai đoạn mục tiêu; xem bản tổng hợp liên kết dữ liệu dinh dưỡng, tập luyện và cơ thể; sử dụng trợ lý AI để truy vấn, giải thích dữ liệu và đề xuất thao tác. Mọi thao tác AI làm thay đổi dữ liệu phải hiển thị bản xem trước và chỉ được lưu sau khi người dùng xác nhận.

## Trạng thái được báo cáo ở tuần 10

M0/M1 Nutrition đã có receipt kiểm tra Android dev; [báo cáo tuần 10](../reports/week-10/report.md) phân biệt bằng chứng local với source trên master. Workout, Progress, Review và AI trong sản phẩm là các phần tiếp theo; không xem nội dung phạm vi này là xác nhận đã triển khai.

## Điểm cần đối chiếu với GVHD/LMS

Repo mẫu được LMS xuất với `project.type` và `assessment.profile` là `web_application`, trong khi mô tả MVP trên hồ sơ là ứng dụng di động Flutter. Em giữ giá trị do LMS xuất cho đến khi xác nhận loại hồ sơ phù hợp. Source Flutter đặt ở `lib/`, test ở `test/`.
