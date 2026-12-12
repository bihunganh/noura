# Rà soát độc lập M4 Progress Review ngày 12/12/2026

**Bản 6002 có một lỗi P2 cần sửa trước khi ghép và một lỗi P3 về hướng dẫn.**
Sau khi sửa cả hai, reviewer kiểm lại ba file và kết luận có thể chuyển sang
bước ghép có kiểm thử. Chưa ghép nhánh, chưa phát hành hoặc nghiệm thu Android
cho mã sau sửa. [Biên nhận 6002](M4_ANDROID_6002_20261212.json) vẫn ghi đúng
kết quả của APK cũ. [Danh sách file và mã băm](M4_INDEPENDENT_REVIEW_6002_20261212.json)
ghi riêng phần sau sửa.

## Ai kiểm và kiểm gì

- Reviewer là một agent mới, không tham gia viết M4, không nhận lịch sử hội thoại.
  Reviewer chỉ đọc mã trong working tree M4, contract v03, tiêu chí AC-R1–R3,
  biên nhận và bằng chứng cục bộ. Reviewer tự đối chiếu mã băm, kiểm lại chuỗi
  trong UI dump và đọc lại bản sửa. Reviewer không tự chạy Flutter hay DEV.
- Agent phụ trách M4 đối chiếu độc lập cùng tập bằng chứng, chạy lại Flutter,
  tái hiện lỗi, sửa mã và chạy các test C11 tương thích. Không truy cập tài khoản,
  thiết bị, SQL hay Storage trong lần rà soát này. Không đụng vào thay đổi của M3.
- Trước sửa, 248/248 đầu vào trong manifest nguồn, APK, 6 log, 36 bản ghi UI,
  tệp đối chiếu DEV A và tệp kiểm tra đều khớp SHA-256. Đạt 116 kiểm tra chuỗi
  phải có và 30 kiểm tra chuỗi phải vắng. Còn 10 bản ghi ngoài tập kiểm chuỗi
  ban đầu, đã kiểm tra riêng hai màn chính và tám khoảng ngày tương ứng.
  Các phép kiểm trên bằng chứng đã lưu không thay thế chạy Android lại.

## Hai phát hiện và cách xử lý

**P2 · Hết hạn lịch ghi làm mất trạng thái đọc.** Khi lịch chuẩn bị nháp của
M3 hết hạn, controller phát thay đổi trạng thái. Review coi đó là thay đổi nguồn
nên xóa cả lựa chọn lẫn ba miền, kể cả khi chỉ M1 còn tải. Hai ca dùng đồng hồ
giả đã tái hiện lỗi trên logic 6002 bằng lịch 5 giây rồi tiến thêm 6 giây.
Cả ca phase và khoảng tùy chọn đều mất request.

- `lib/features/progress/application/progress_controller.dart` trong M4 thêm
  `allowDraftPreparation`, mặc định bật để giữ hành vi màn Tiến trình. Controller
  kiểm tra scope, owner và khoảng trước khi quyết định giữ lịch để chuẩn bị nháp.
- `lib/features/progress_review/application/review_app_host.dart` chỉ tắt chuẩn bị
  nháp cho controller đọc riêng. Không tạo timer hết hạn nháp trên reader này.
  Giữ nguyên kiểm tra context SDK, receipt, snapshot, phiên và thu hồi khi đổi nguồn.
- `test/features/progress_review/review_app_host_test.dart` kiểm dữ liệu đã tải,
  M1 đang chờ, thu hồi sau đó và lịch khác scope dù cùng owner.

**P3 · Phase cũ thiếu chỉ dẫn phục hồi.** Khi version đổi, Review từ chối gắn
nhãn phase cũ và xóa lựa chọn. Nút tải lại tổng kết khi đó không hiển thị.
Thông báo mới hướng dẫn quay lại Tiến trình để tải lại danh sách hoặc chọn
khoảng ngày. Thêm test cho thông báo. Không tự tải lại controller dùng chung
khi người dùng có thể đang giữ nháp.

## Kết quả thực chạy

| Kiểm tra | Trước sửa | Sau sửa |
| --- | --- | --- |
| Định dạng 308 file nguồn | 0 thay đổi | 0 thay đổi |
| Flutter analyze | Sạch | Sạch |
| Review | 375 đạt | 379 đạt |
| Toàn bộ workspace | 1.272 đạt, 19 bỏ qua | 1.276 đạt, 19 bỏ qua |
| Build web | Thành công | Thành công |

Ba ca bổ sung ban đầu thất bại đúng tình huống P2/P3 trước sửa. Ca thứ tư
kiểm lịch sai scope được thêm sau sửa. Lệnh đã dùng gồm
`dart format --output=none --set-exit-if-changed lib test integration_test tools`,
`flutter analyze --no-pub`, `flutter test --no-pub test/features/progress_review`,
`flutter test --no-pub --concurrency=2` và `flutter build web --no-pub`.
Các test dùng reporter expanded. Cảnh báo font CupertinoIcons còn ở web.

Chạy thêm **72 test C11** từ 5 file test trên bản sao riêng, giữ nguyên nội dung
và xác minh SHA-256 trước khi chạy với mã M4 đã sửa. Các nhóm gồm controller,
projection, host binding, host providers và Supabase gateway dùng máy chủ giả
lập loopback. Lịch vẫn vô hiệu hóa preview ở controller mặc định. Đây là tập
hồi quy bổ sung ngoài bộ test M4. Chưa chạy toàn bộ test native/media của M3.

## Khi ghép với C11

Cả hai worktree cùng HEAD nhưng có mã chưa commit. Trong các file app và test
thay đổi so với HEAD, 61 file trùng nội dung, 35 file chỉ M4 thay đổi, 106 file
chỉ M3 thay đổi và 7 file cùng thay đổi nhưng khác nội dung. Đây là so sánh
working tree theo byte, không phải kết quả chạy Git merge.

| File chung | Cần giữ khi ghép |
| --- | --- |
| `android/app/build.gradle.kts` | Giữ cờ candidate, native và chẩn đoán của M3. Thêm biến thể debug riêng M4 vào kiểm tra loại trừ lẫn nhau. Ghép cùng placeholder nhãn trong AndroidManifest.xml. Không chép đè Gradle M3 bằng file M4 |
| `lib/main.dart` | Giữ bootstrap C11 và điều kiện bật đọc Review riêng khi không chạy candidate |
| `lib/app/router/app_router.dart` | Giữ kiểm tra đăng nhập, hồ sơ, giới hạn điều hướng candidate và route Review |
| `lib/features/progress/application/progress_controller.dart` | Giữ chọn phase theo version và tùy chọn chuẩn bị nháp của bản sửa P2 |
| `lib/features/progress/data/supabase_progress_gateway.dart` | Giữ xác minh nonce, context, lease và đường giải mã cho receipt |
| `lib/features/progress/presentation/progress_page.dart` | Nút Review chỉ ở app thường |
| `test/app/router/auth_routing_test.dart` | Giữ test của C11 và ca bảo vệ route Review |

Sau khi ghép ở workspace tích hợp riêng, chạy lại test ứng dụng và bộ M3,
build APK mới, kiểm R1–R6, refresh, restart, để Review mở qua thời điểm hết hạn
lịch và thử phase cũ. Xác nhận A → B → A trên đúng APK. Không chuyển kết quả
Android 6002 cho bản đã sửa. D3 vẫn hoãn, chỉ kiểm metadata ảnh, M1 vẫn có
ngân sách 31 ngày. Hai gate ảnh và các lệnh M3 đang chờ nằm ngoài lượt này.
