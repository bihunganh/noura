# Bảng theo dõi NOURA

## Mở và dừng

Từ thư mục gốc NOURA, chạy bằng PowerShell với Python 3.10+ sẵn có.

```powershell
.\tools\noura_dashboard\Start-NouraDashboard.ps1
```

Mở `http://127.0.0.1:8767/`. Nếu dùng `-Port 0`, mở đúng địa chỉ mà server in ra. Launcher nhận thêm `-RepoPath`, `-RunsRoot` và `-LegacyRoot`. Có thể gọi `python -B tools/noura_dashboard/server.py` với các tùy chọn `--repo`, `--runs-root`, `--legacy-root` và `--port` tương ứng.

Giữ cửa sổ PowerShell chạy để trình duyệt cập nhật mỗi 3 giây. Có thể đóng rồi mở lại tab bằng cùng địa chỉ trong khi server còn chạy. Nhấn `Ctrl+C` trong PowerShell để dừng. Chạy lại launcher để mở server lần sau.

## Nguồn hiển thị

Thư mục chính mặc định là `%LOCALAPPDATA%\NouraAI\projects\noura\runs`. Khi quản lý khởi chạy task đã được duyệt, truyền thư mục riêng này bằng tham số `-RunRoot` của launcher workflow hiện tại:

```powershell
$nouraRuns = Join-Path $env:LOCALAPPDATA 'NouraAI\projects\noura\runs'
& .\tools\noura_ai\Invoke-NouraAI.ps1 -Mode Implement `
    -TaskPath 'C:\path\approved-task.json' -RunRoot $nouraRuns
```

Dashboard chỉ tra các ID trong `legacy_runs` của `docs/AI_PROJECT_BOARD.json` ở `%LOCALAPPDATA%\NouraAI\runs`. Nếu checkpoint lịch sử không đọc được, dashboard thử bản chứng cứ JSON đã đăng ký tại `docs/ai/evidence/` và hiển thị nguồn sử dụng. Bản chứng cứ lưu trữ có thể thiếu gói task hoặc metadata hoạt động. Lượt tiếp nối và lượt gốc giữ định danh riêng.

Với bản chứng cứ lưu trữ thiếu phiếu task, trạng thái hiện tại luôn là "Chưa xác minh". Kết quả mà bản lưu ghi được hiển thị riêng, ví dụ "Bản lưu ghi: ACCEPTED". Đây là lịch sử để đối chiếu, không phải dashboard tự nghiệm thu lại. Khi lịch sử nhiều hơn danh sách gần đây, task đang chọn vẫn được tra trực tiếp theo ID; danh sách lỗi sẽ tạm khóa lựa chọn và chỉ khôi phục sau lượt tải hợp lệ.

Quản lý cập nhật mốc, ngày, việc tiếp theo và lưu ý bằng bảng dự án. `ACCEPTED` trên một lượt ghi nhận kết quả kỹ thuật trong phạm vi task đó. Mốc sản phẩm, nghiệm thu Android và trạng thái backend cần bằng chứng tương ứng. Chỉ báo tải dashboard đo lần đọc API local thành công. Thời điểm chỉnh sửa checkpoint và các log đã biết là dấu hiệu hồ sơ cập nhật. Sau hai phút chưa có cập nhật, một lượt `IN_PROGRESS` vẫn là hồ sơ chưa kết thúc với trạng thái tiến trình chưa xác nhận.

Dashboard phục vụ qua loopback, với báo cáo đã lọc trường và che dạng thông tin xác thực thường gặp. Giao diện chỉ hiện metadata log và mã thoát thực tế. Log thô, prompt, phần suy luận và nội dung bản sửa nằm ngoài giao diện. Chỉ dùng với hồ sơ dự án tin cậy trên máy của bạn. Dữ liệu có thể đổi giữa hai lần đọc và hồ sơ local có thể được sửa bên ngoài dashboard.

Trang Tổng quan có mục công việc mới nhất tự cập nhật; chọn "Xem diễn biến và phản hồi" để đi tới task đó. Lịch sử giữ từng lượt riêng, cả lượt không đạt. Nội dung giao việc gốc nằm trong mục mở rộng để các báo cáo và vòng sửa dễ nhìn hơn. Khi controller chuyển sang vòng sửa mới, checkpoint có thể còn giữ `NEEDS_FIX` của vòng trước: dashboard dùng cả pha hiện tại để thể hiện đúng bước đã ghi nhận. Điều này không chứng minh tiến trình AI còn sống. AI có thể mất vài phút mới trả báo cáo, trong khi bản ghi chưa có hoạt động mới.

## Kiểm tra

```powershell
python -B -m unittest discover -s tools/noura_dashboard/tests -p 'test*.py' -v
git diff --check HEAD
```

Bộ unittest dùng thư mục tạm và server loopback với cổng tự chọn. Kiểm tra trình duyệt thực tế gồm đổi tab, chọn lượt, mở vòng, mất kết nối rồi kết nối lại và bố cục từ 320 px.
