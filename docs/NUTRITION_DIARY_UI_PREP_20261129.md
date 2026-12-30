# Màn đọc Today và Diary trong app chính — 29/11/2026

## Kết quả đúng phạm vi

Đã thay hai placeholder Today/Diary bằng màn đọc dùng chung ngày, tổng snapshot
và trạng thái. Có chọn ngày lịch sử, nút về hôm nay/tải lại, tổng kcal/ba macro,
nhóm bữa và các mục đã lưu. Phân biệt locked/unavailable/loading/ready/failed;
nguồn chưa kết nối không hiển thị số 0 giả. Lỗi không lộ chi tiết backend.

Controller nghe cả raw auth stream lẫn trạng thái hồ sơ: xóa dữ liệu trước khi
hồ sơ tài khoản mới trả về; cấp identity mới, chặn A→B→A, kết quả ngày cũ/tải lại/
timeout đến muộn và cập nhật sau dispose. Timeout cũng chặn phân trang tiếp theo.

**Nguồn production mặc định vẫn null.** Chưa có adapter Supabase, search hay ghi
thực phẩm thật. Không dùng owner offline hay fixture trong app chính. Phần này
là chuẩn bị UI/lifecycle của M1, không nghiệm thu M0/M1, RLS hay Android.
AC-N3 mới được kiểm chứng bằng fixture ở lớp UI/state; AC-N1/AC-N2 còn chờ.

## File mã và kiểm thử

- [Controller/state](../lib/features/nutrition_diary/application/nutrition_diary_controller.dart).
- [Màn Today/Diary](../lib/features/nutrition_diary/presentation/nutrition_diary_screen.dart).
- [Router](../lib/app/router/app_router.dart): chỉ đổi đích Today/Diary, giữ auth guard.
- [12 test controller](../test/features/nutrition_diary/nutrition_diary_controller_test.dart).
- [7 test UI](../test/features/nutrition_diary/nutrition_diary_screen_test.dart).
- Các test cũ cập nhật selector placeholder thành key thật, không bỏ kiểm tra:
  [shell](../test/widget_test.dart), [router/auth](../test/app/router/auth_routing_test.dart),
  [splash](../test/app/splash_lifecycle_test.dart),
  [auth/onboarding](../test/features/auth/presentation/auth_onboarding_routing_loop_test.dart),
  [onboarding negatives](../test/features/onboarding/presentation/onboarding_flow_test.dart).

## Kiểm tra đã thực hiện

```text
dart --suppress-analytics format --set-exit-if-changed .
flutter --suppress-analytics --no-version-check analyze --no-pub
flutter --suppress-analytics --no-version-check test --no-pub --reporter expanded
flutter --suppress-analytics --no-version-check build web --no-pub
git diff --check
```

Kết quả: 129 file đã đúng định dạng, analyze sạch, 361 tests PASS (19 mới), bản
Web từ main.dart thành công trong 44,0 giây, diff check PASS. Web còn cảnh báo
font CupertinoIcons đã có; Wasm dry run succeeded. Không đổi dependency để xử
lý cảnh báo ngoài phạm vi.

Lượt full đầu 354 pass/7 fail do selector text placeholder cũ. Giữ log thất bại;
sửa cả các assert âm để chúng vẫn kiểm tra màn thật, rồi chạy lại đủ các check.
Phiên phản biện độc lập trong chat PASS, không phát hiện lỗi cần sửa; hash 10
file Dart và log được gắn trong [receipt](ai/evidence/nutrition-diary-ui-20261129.json).
Không tạo sự kiện ACCEPTED giả cho controller CLI: repo có sẵn 9 file kế hoạch
chưa commit, không bypass gate clean checkout, không stage/commit/reset/stash.

## Xem giao diện và giới hạn demo

Bản xem thử riêng tại http://127.0.0.1:8770/ trong lúc local server chạy, có
banner KIỂM THỬ. Entrypoint/nguồn tổng hợp và output preview nằm ngoài repo,
không là cấu hình hay dữ liệu của app chính. Kiểm tra trực tiếp Today → Diary
ở 390×844 và 320×740 px: tổng 320,6 kcal, 40,2 g đạm, 50 g carb, 9 g béo khớp
hai mục mẫu; cuộn tới bữa phụ được, đã đối chiếu empty/error/unavailable. Test
widget riêng của Diary ở 320×740 px với text scale 1,8 cũng qua. Không so sánh
reference images nên không tuyên bố visual fidelity hay nghiệm thu native.
Bottom nav và một phần date picker vẫn
dùng ngôn ngữ cũ; chưa hoàn thành bản địa hóa toàn ứng dụng.

## Giữ nguyên và bước tiếp theo

Giữ nguyên mọi thay đổi kế hoạch chưa commit từ đợt trước, chỉ bổ sung trạng
thái tiến độ thật ở phần hiện hành. Không sửa các phần lịch sử/QA/receipt cũ.
Không đổi domain arithmetic/reader, auth controller, pilot, SQL/migrations,
catalog/manifest, dependencies, runtime config hoặc workflow controller.

Supabase quản trị vẫn hiện form đăng nhập khi kiểm tra. ADB không có thiết bị
online; không boot/cài/gỡ/thay app hay đọc dữ liệu riêng trong đợt này. Cần đăng
nhập để đối chiếu metadata/quyền rồi nối read adapter; trước đường ghi phải
chốt snapshot/ngày và dữ liệu demo đúng quyền. Không coi fixture như dữ liệu
remote đã được duyệt. M0/M1 vẫn PARTIAL; kế hoạch bốn module không thay đổi.
