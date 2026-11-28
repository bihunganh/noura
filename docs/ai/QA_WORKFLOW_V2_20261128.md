# Nghiệm thu workflow v2 — 28/11/2026

Kết quả: **ACCEPTED** cho workflow xử lý từng task có giới hạn. Đây là nghiệm thu
cơ chế giao việc và kiểm tra chéo; các mốc sản phẩm/Android/Supabase vẫn tách riêng.

## Bằng chứng thực tế

- Nhánh `feat/ai-workflow-v2`; mã được kiểm tra tại `6afbecdacdc636431e58c04d30a2d598f34649ea`.
- Lượt audit: `20261128-114719-review-36399e6f`; task SHA256 `61551ab2a279b520c817938dd6a02bd3dfb4831df436740559c289435f5f43d3`.
- Developer `01a22013-d0ee-7092-98b3-9c6c0b6c41aa`: PASS.
- Reviewer độc lập `01a221fb-4ab0-72f0-99b6-11548245237e`: PASS.
- Reviewer được tiếp tục trong một lượt đọc riêng sau khi hạn mức CLI được mở lại.
  Lượt gốc `20261128-025149-db20af3d9a` vẫn BLOCKED; manager đã đối chiếu
  lại task, nguồn, index và hash đầy đủ của các log kiểm thử trước khi dùng lại
  chứng cứ developer/checks. Không chạy lại hoặc nâng kết quả lượt cũ thành PASS.
- **69 test đạt ở cả hai lượt**, trước và sau báo cáo developer; hai lần kiểm tra
  `git diff --check HEAD` đều exit0. Không có ca workflow bị bỏ qua.
- [Checkpoint audit](evidence/workflow-v2-audit-20261128.json) giữ kết quả, danh tính
  phiên, hash mã nguồn và chứng cứ kiểm thử đã được đối chiếu.
- [Bài thử sửa mã thật](evidence/workflow-v2-edit-smoke-20261128.json):
  `20261128-022920-75a257c68e`, ACCEPTED; chỉ sửa `lib/label.py` trong repo thử riêng.
  Developer `01a21ffc-593e-71b2-9554-1ffd02e8a100` và reviewer
  `01a21ffc-9233-7aa3-9374-0d37298e5c22` khác nhau; unit/diff checks đều exit0.
  Fixture này chạy tại checkpoint `bc349ca`, trước các guard deadline cuối;
  69 test hai lượt và review nguồn cuối bao phủ những sửa đổi sau đó.

Lệnh đã chạy: `Invoke-NouraAI.ps1 -Mode Preflight`, `-Mode Audit` và `-Mode Implement`
trên fixture; `python -B -m unittest discover -s tools/noura_ai/tests -p test*.py -v`.
Raw logs nằm riêng tại LocalAppData/NouraAI/runs, không phải dữ liệu để chia sẻ công khai.

## Những lỗi đã xử lý

Phạm vi sửa và context review phải khớp từng tệp; đề xuất phải đúng hash trước sửa.
Sai phiên, báo cáo thiếu, checks lỗi, task/bản ghi bị thay đổi đều chặn nghiệm thu.
Git được đối chiếu cả nội dung staged và cờ theo dõi; các cờ ẩn sửa đổi có sẵn chặn
implementation trước khi gọi worker. Thời gian khởi động và xác minh cuối được
tính vào hạn chạy, với thời gian dọn tiến trình riêng.

Bản đầu chỉ đọc lịch sử tiến trình khi kết thúc đã gặp lỗi 5 sau khi 65 test đạt;
lượt đó vẫn BLOCKED. Sau khi kiểm tra tiến trình đã thoát và Git không đổi, khóa
cũ được lưu trữ thủ công, không nâng kết quả cũ thành PASS. Bản hiện tại giữ handle
ngay trong lúc chạy, chặn sinh tiến trình khi dọn, dừng/join watcher rồi đối chiếu
đủ thông báo với tổng số tiến trình và chờ handle kết thúc. Thiếu thông báo/lỗi
watcher không được chấp nhận. [Probe 100 lệnh Git lồng nhau](evidence/process-watcher-20261128.json)
đã đối chiếu đủ 302 tiến trình; các test bổ sung kiểm tra cả nhánh thất bại.

## Kiểm tra ứng dụng đã có — 22/11/2026

Đợt workflow không đổi Dart/app, dependency, Supabase hay dữ liệu catalog.
122 tệp Dart không cần format lại; Flutter analyze sạch; **330 test Flutter đạt**;
Web build thường `flutter build web --no-pub` thành công. Cảnh báo font
CupertinoIcons có sẵn vẫn còn. Full catalog chạy riêng tuần tự đạt **680 test**,
**1 skip** do thiếu archive, exit0; lượt chạy song song lỗi trước đó vẫn là lịch sử.
Generator Python 3 và pipeline Python 34 test đạt trong đợt tiếp nhận.

## Phạm vi vận hành và bước tiếp

Windows native, Python stdlib và Codex CLI đã đăng nhập; mỗi task có scope, tiêu
chí, checks và số vòng sửa cố định. Checks dùng quyền người dùng trên dự án tin cậy,
không phải môi trường cách ly mã không tin cậy. Deadline là kiểm tra hợp tác,
không cưỡng chế ngắt kernel/filesystem. Không tự chạy hết backlog, merge/push,
áp dụng migration hoặc phát hành sản phẩm. Dữ liệu nhật ký local không phải kho
bất biến chống người dùng sửa sau khi tiến trình thoát.

Đề cương tiếng Việt, Nutrition + Workout + Progress + AI liên mô-đun, khoảng
tháng 2/2027 vẫn là phạm vi ưu tiên. SDK cấu hình tại C:\Android\Sdk; Pixel_7 và
AVD thử cũ có sẵn theo inventory 28/11, lúc đó không có target kết nối. Chưa boot
hoặc sửa dữ liệu AVD. Schema Supabase hiện tại chưa được xác minh trực tiếp.
Bước tiếp theo: xác minh emulator/backend rồi nối luồng dinh dưỡng vào app chính.

## Tác vụ thật trên NOURA sau nghiệm thu

`NOURA-ENV-PREFLIGHT-20261128` đã ACCEPTED một vòng trên controller cuối,
không cần chủ dự án chuyển prompt. Chỉ thêm [tài liệu tiền kiểm](../ANDROID_BACKEND_PREFLIGHT_20261128.md),
host diff check exit 0, reviewer độc lập PASS cả bốn tiêu chí.
[Checkpoint task](evidence/project-preflight-task-20261128.json) giữ hash tệp
đã được review và hai session ID. Manager đối chiếu lại hash, giới hạn độ dài và
mọi đích liên kết local trước khi lưu checkpoint. Không sửa tệp sau review.
[Ghi nhận môi trường](evidence/environment-readonly-20261128.json) được thu riêng,
sau task; không gộp thành bằng chứng schema hoặc nghiệm thu Android.
