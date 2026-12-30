# NOURA AI workflow v2

Người dùng giao mục tiêu trong chat quản lý. Phiên quản lý đọc repo, tạo task có
phạm vi được phép rồi khởi chạy runner; người dùng không phải copy prompt qua lại.
Runner mở hai phiên Codex độc lập: developer và reviewer. Cả hai nhận bản chụp mã
nguồn có SHA256; không được gọi shell/tool hay tự sửa file. Developer đề xuất các
file thay thế có hash trước sửa; host kiểm tra và áp dụng đúng scope. Phản hồi NEEDS_FIX được
chuyển lại tự động trong số vòng cho phép. Đây là một task có giới hạn, không tự
chọn liên tục toàn bộ backlog hay tự merge/deploy.

## Nguồn trạng thái

- Yêu cầu trực tiếp mới nhất của owner là nguồn phê duyệt scope; tài liệu cũ không
  tự phủ quyết quyết định mới, cũng không tự cấp thêm quyền.
- AGENTS.md và hợp đồng nghiệp vụ quy định chất lượng/phạm vi dự án.
- THESIS_SCOPE_V2.md: đề cương đã duyệt, tiếng Việt, khoảng tháng 2/2027.
- CURRENT_STATE.md: chứng cứ và giới hạn, có thể lỗi thời.
- CURRENT_TASK.json: đầu vào máy đọc, duy nhất cho runner. CURRENT_TASK.md chỉ diễn giải.
- WORKFLOW.md: các bước, gate và khôi phục. PROMPTS.md: cách phiên quản lý vận hành.

## Chạy

Mặc định chỉ preflight, không gọi AI và không tiêu lượt chạy mô hình:

```powershell
& C:\dev\noura\tools\noura_ai\Invoke-NouraAI.ps1 -Mode Preflight
```

Task mặc định là kiểm tra workflow chỉ đọc, đã được cho phép trong scope hiện tại:

```powershell
& C:\dev\noura\tools\noura_ai\Invoke-NouraAI.ps1 -Mode Audit
```

Triển khai task riêng (phiên quản lý tạo JSON sau khi xác định phạm vi được owner cho phép):

```powershell
& C:\dev\noura\tools\noura_ai\Invoke-NouraAI.ps1 -Mode Implement -TaskPath C:\path\approved-task.json
```

Chấp nhận task triển khai chỉ khi đúng branch/full HEAD và worktree/index sạch,
bao gồm file untracked. Task có thể để ngoài repo để không làm dirty checkout;
runner đóng băng bản sao và hash trước khi chạy. Không bỏ qua kiểm tra sạch để
lách lỗi. Phiên quản lý chuẩn bị checkpoint trước khi giao worker.

Cần Python native 3.10+ trên Windows 11 và Codex CLI đang đăng nhập. WSL, Linux
và macOS không thuộc nền tảng được hỗ trợ của bộ giám sát tiến trình này. Không cần thư viện Python ngoài,
API key mới, đổi tài khoản hoặc server riêng. CLI dùng auth hiện có; quota và
khả năng chạy thực tế phải được xác minh. Không tự bật billing hay nâng quyền.

Log/checkpoint riêng nằm trong `%LOCALAPPDATA%\NouraAI\runs`. stdout JSONL của
Codex và stderr tách riêng. Không chia sẻ raw logs khi chưa rà soát dữ liệu nhạy cảm.
Mỗi checkpoint giữ task hash, branch/HEAD, session IDs, checks, feedback và kết quả.

## Giới hạn

ACCEPTED là kết quả của task cụ thể. Nó không phải chủ dự án đã nghiệm thu sản phẩm,
không thay kiểm thử Android thật, không chứng minh Supabase đang đúng schema và
không cho phép release. Scope guard kiểm tra file thay đổi sau mỗi pha; nó không
phải hàng rào hệ điều hành chặn mọi đọc dữ liệu hoặc truy cập mạng. Bản chụp chỉ chứa context_paths khai báo rõ; config/secrets, ảnh, database và file
ignored không được đưa vào. Host chạy checks đã duyệt. Cả hai phiên dùng read-only,
tắt shell_tool và bị cấm gọi tool. Không có cờ bypass trong launcher.

Control files/runner, config/secrets, dữ liệu canonical/Supabase, dependencies,
AGENTS và CI không thuộc phạm vi unattended worker. Thay đổi các phần này phải
được xử lý ở chat quản lý trong scope cụ thể. Các lệnh check chỉ lấy từ task đã
đóng băng, qua danh sách cho phép; không chạy lệnh tùy ý do báo cáo AI sinh ra.

## Quyền chạy kiểm thử

Task phải khai báo validation_profile=trusted_local. Các lệnh check đã được owner
cho phép chạy bằng quyền người dùng trên máy và có thể thực thi mã của dự án,
kể cả mã vừa sửa. Đây là cách kiểm thử dự án tin cậy hiện tại; nó không phải môi
trường cách ly mã không tin cậy, không bảo đảm chặn mọi tác động ngoài repo. Hai
phiên AI vẫn chỉ nhận snapshot và không có quyền gọi lệnh. Runner không được
mô tả quyền read-only của phiên AI thành quyền read-only của tiến trình test.

Developer dùng READY_FOR_CHECKS khi đã có đề xuất nhưng test chưa chạy; chỉ khi
host áp dụng đúng bản file, checks đạt và reviewer PASS thì task mới ACCEPTED.
Các phiên CLI chạy riêng, không dùng daemon chung với chat khác. Nếu không xác
minh được tiến trình đã dừng, runner giữ khóa repo để tránh chạy chồng.

Mỗi vòng có round_timeout_seconds, mặc định 30 phút trong template; thời gian còn
lại được truyền xuống các lệnh. Dọn tiến trình có hạn riêng. Việc cấm các công cụ
ngoài shell là quy định của phiên snapshot và kiểm tra sau sự kiện, không phải
cam kết mọi công cụ khác đều bị gỡ khỏi phiên. Chỉ dùng với ngữ cảnh dự án tin cậy.

## Nghiệm thu 28/11/2026

Đã đạt kiểm tra chéo. Xem [báo cáo và giới hạn](QA_WORKFLOW_V2_20261128.md).
Task JSON hiện tại là đầu vào audit có thể chạy lại; checkpoint giữ kết quả từng lượt.

## Bảng theo dõi trực tiếp

[Mở và sử dụng dashboard](../AI_DASHBOARD.md) · [Nghiệm thu](../AI_DASHBOARD_QA_20261129.md).
Task mới dùng `-RunRoot "$env:LOCALAPPDATA\NouraAI\projects\noura\runs"`.
Dashboard chỉ quan sát; phiên quản lý vẫn chọn và giao từng task được cho phép.
