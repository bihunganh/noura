# Dashboard chỉ đọc — nghiệm thu 29/11/2026

## Kết quả

ACCEPTED cho dashboard local tại `http://127.0.0.1:8767/`.
Audit `20261128-193325-8c678419ea`; developer `01a223a5-ff9c-7570-991b-86998a2deaca` và reviewer
`01a223a6-837e-7741-91ba-3e5915c7e169` độc lập, cả hai PASS.
[Checkpoint nguồn/check/review](ai/evidence/dashboard-audit-20261129.json).
23 test được chạy ở mỗi lượt trước/sau developer: 22 đạt, 1 bỏ qua vì Windows
không tạo được symlink thư mục tạm. Node state regression chạy đạt; syntax check
`node --check tools/noura_dashboard/web/dashboard.js` đạt; diff checks đạt.
Hash các tệp dashboard đã được manager đối chiếu với đúng snapshot reviewer.
Năm tệp runtime/controller workflow trước đó giữ nguyên hash đã nghiệm thu.

## Công việc đã có

`tools/noura_dashboard/` gồm server Python stdlib, launcher PowerShell, HTML/CSS/JS
và unittest. [Hướng dẫn](AI_DASHBOARD.md); [bảng mốc dự án](AI_PROJECT_BOARD.json).
Ba phần giao diện: tổng quan có việc mới nhất; luồng task có phiếu giao việc,
mọi vòng developer/check/reviewer; lịch sử và lưu ý có nguyên nhân bị chặn.
Poll 3 giây không gọi chồng; giữ lựa chọn và phần đã mở. Không suy phần trăm đồ
án từ số task đạt. Phiếu dài mở theo yêu cầu, nhãn trạng thái tiếng Việt.

Chỉ đọc dữ liệu ở thư mục NOURA riêng và các lịch sử đăng ký rõ. Không sửa
controller, chạy task, xóa khóa, xem raw logs/source/prompts, gọi Supabase hoặc
thay dữ liệu app/AVD. Dashboard dùng các hàm kiểm tra thuần dữ liệu có sẵn của
controller; regression chặn execute/run_process/git để xác minh không gọi hành động.
API loopback GET/HEAD, kiểm tra Host/Origin, đường dẫn và
kích thước, lọc trường/che mẫu credentials. Bản lưu luôn chưa xác minh, tách
`recorded_status` để ghi lại kết quả lịch sử. Task directory thiếu phiếu/field,
mode, dấu nhận diện hoặc lệnh check lệch không được hiện
ACCEPTED. Đây là viewer cho log local tin cậy, không phải kho chống chỉnh sửa.

## Kiểm tra trình duyệt thực tế của quản lý

Đã mở bản phục vụ thật bằng launcher, đổi tab, chọn task lịch sử và xem báo cáo.
Trên fixture tổng hợp ở thư mục validation riêng (không sửa run thật):
vòng sửa 2 -> reviewer -> ACCEPTED tự cập nhật; lựa chọn và phần mở vẫn giữ;
JSON hỏng làm chi tiết mất trạng thái đạt cũ; phục hồi JSON tự tải lại;
dừng server QA làm kết nối/chi tiết báo cũ; mở lại server tự hồi phục đúng task.
Kiểm tra bàn phím trên bản cuối: nút xem việc mới nhất giữ focus qua poll thực tế.
Không tràn ngang ở kích thước panel 429 px trên bản cuối. Bản UI trước polish
đã được đo ở 320 px; viewport desktop lớn trong IAB không áp dụng được nên không
khẳng định đã kiểm tra trực quan bản cuối ở 1140 px. Server QA đã dừng; server
thật và tab dashboard được giữ cho chủ dự án sử dụng.

## Lịch sử chưa đạt và giới hạn

Implementation `20261128-120628-6077df119d` kết thúc NEEDS_FIX sau hai vòng;
audit `20261128-122817-afdeff254c`, `20261128-123134-687d3887da` và
`20261128-123537-8dee2ad271`, `20261128-123919-a5525cb011` và
`20261128-124146-e8fa40a7dc` và `20261128-124752-b30859dbbb` và `20261128-190931-dd9698c150` cũng NEEDS_FIX.
Manager sửa các phát hiện và mở audit mới; không nâng kết quả cũ thành PASS.
Các lượt chưa đạt tiếp theo vẫn nằm nguyên trong thư mục run riêng và được
dashboard liệt kê. Lượt ACCEPTED ở đầu báo cáo là bằng chứng nghiệm thu hiện tại.
Các lỗi đã sửa gồm phiếu thiếu/khác mode, check command lệch, thứ tự redaction,
định danh legacy, chi tiết stale, pha vòng sửa và focus nút khi poll.

Kết nối dashboard thành công không chứng minh AI còn chạy. Tuổi hoạt động chỉ từ
metadata file; mốc dự án do quản lý cập nhật với ngày và bằng chứng. Chưa có cầu
nối tự động tới chat ChatGPT bên ngoài. Chưa nghiệm thu Android/schema từ xa hay
release; không thay Dart, SQL, dependencies hoặc dữ liệu catalog. Giữ server
chạy để xem trực tiếp; sau khi dừng/máy khởi động lại dùng launcher mở lại.
