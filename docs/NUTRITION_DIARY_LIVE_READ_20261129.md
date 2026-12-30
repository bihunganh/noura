# Nguồn đọc Supabase cho Today/Diary — 29/11/2026

## Kết quả và mức bằng chứng

Đã nối adapter đọc `food_log_entries` vào bootstrap `main.dart`, dùng cùng
Supabase client của phiên ứng dụng. Không dùng fixture, owner pilot hoặc phiên
quản trị trình duyệt thay cho phiên người dùng. Today/Diary dùng controller và
reader đã có. Đây là **REVIEWED ở cấp mã/kiểm thử**, M0/M1 vẫn **PARTIAL**:
chưa kiểm thử REST bằng hai tài khoản thật, chưa chạy bản này trên Android,
chưa search/ghi và chưa nghiệm thu Nutrition end-to-end.

Sau khi chủ dự án đăng nhập, đã quan sát đúng `noura-dev`, Singapore,
PostgreSQL 17.11 qua ba truy vấn SELECT metadata. Cả 11 bảng nutrition tồn tại
và bật RLS; 11 cột đọc nhật ký khớp kiểu/nullability, khóa chính là `id`.
Bảng nhật ký chỉ có policy SELECT của `authenticated`, `auth.uid() = user_id`;
`anon` không có quyền đọc/ghi, `authenticated` có SELECT và không có quyền ghi
bảng/cột trực tiếp. Hai role không superuser/bypass RLS. Đây là kiểm tra metadata,
không thay thế thử quyền A/B. [Biên bản](ai/evidence/supabase-diary-read-metadata-20261129.json)
ghi rõ phương pháp, phạm vi, kết quả và phần chưa kiểm chứng.

Các tài liệu cũ mâu thuẫn về applied-state không được viết lại: lần này xác nhận
sự tồn tại/quyền đọc giới hạn, chưa chứng minh toàn bộ nội dung migration/RPC
khớp repo. `force_rls=false` với owner postgres không tự chứng minh lỗi ở caller
authenticated; cũng không mở rộng kết luận sang RPC security-definer.

## Cách đọc và bảo vệ tổng ngày

- Mỗi lần tải/chọn ngày/tải lại tạo source mới. Các trang logic 100 dòng lấy từ
  **một phản hồi thành công đầy đủ**, không ghép nhiều phiên bản ngày từ nhiều
  trang HTTP. SDK có thể thử lại GET lỗi; không tuyên bố luôn chỉ một lần thử.
- Query chỉ lấy 11 trường snapshot, lọc owner/ngày, sắp xếp `id` tăng dần,
  yêu cầu exact count và tối đa 2000 dòng. Count thiếu, số dòng không khớp hoặc
  vượt giới hạn đều lỗi; server cap thấp hơn cũng lỗi, không cộng tổng thiếu.
  Không đổi API row cap hoặc thêm RPC/migration để vượt giới hạn.
- Gram và nutrient dùng `::text` để giữ decimal; từ chối kiểu số nếu cast không
  được đáp ứng. Reader kiểm tra owner/ngày/ID trùng/giá trị trước khi công bố
  ngày. Tổng dùng snapshot đã lưu, không tính lại theo catalog hiện tại.
- Giữ session identity trước/sau đọc và trang cache; controller tiếp tục chặn
  phản hồi cũ sau đổi tài khoản/ngày/refresh/timeout. Timeout bỏ kết quả, không
  bảo đảm hủy HTTP đang chạy. Không cache trên đĩa hoặc chia sẻ cache giữa tải.
- Startup không có cấu hình vẫn dừng ở màn cấu hình; provider không được startup
  cấp source vẫn unavailable. Không tạo ngày rỗng giả khi chưa kết nối/lỗi.

Projection cast được đối chiếu với [tài liệu PostgREST chính thức](https://docs.postgrest.org/en/stable/references/api/tables_views.html#casting-columns);
API count/range được kiểm tra trên mã SDK PostgREST 2.9.1 đang cài. Không nâng cấp.
Config dev hiện có trỏ đúng project, chỉ kiểm tra boolean, không in/ghi giá trị khóa.
Không dùng đăng nhập Supabase Dashboard để suy ra app đã đăng nhập.

## File mã và kiểm tra

- [Adapter mới](../lib/features/nutrition_diary/data/supabase_nutrition_diary_source.dart).
- [Controller](../lib/features/nutrition_diary/application/nutrition_diary_controller.dart):
  source factory theo từng lần tải và xử lý lỗi tạo source.
- [Bootstrap](../lib/main.dart): cấp factory với authenticated client hiện có.
- [Kiểm thử SDK qua loopback](../test/features/nutrition_diary/supabase_nutrition_diary_source_test.dart):
  GET/projection/filter/order/count, 0/100/101/2000 dòng, truncation/count lỗi,
  decimal, quyền lỗi, owner/date/duplicate, A→B→A và cache theo tải.
- [Controller tests](../test/features/nutrition_diary/nutrition_diary_controller_test.dart):
  thêm source mới cho refresh/ngày và lỗi khởi tạo. [UI tests](../test/features/nutrition_diary/nutrition_diary_screen_test.dart)
  đổi cách inject source, giữ nguyên các assertion hành vi.

Loopback chỉ dùng dữ liệu/phiên tổng hợp và localhost; không gọi Supabase thật.
20 tests mới, 51 tests chuyên biệt PASS; toàn bộ **381 tests PASS**.
`dart format --set-exit-if-changed .` kiểm tra 131 file, không đổi file;
`flutter analyze --no-pub`, `flutter test --no-pub`,
`flutter build web --no-pub` từ `main.dart` và `git diff --check` đều PASS.
Build 46 giây, còn cảnh báo font CupertinoIcons cũ. Build không truyền dev defines,
không phải kiểm thử runtime đã cấu hình. Lượt focused đầu 50 pass/1 fail vì kỳ vọng
order khác mặc định SDK; đã ghi rõ ascending và kiểm tra wire order thực tế,
giữ log thất bại, sau đó chạy lại đủ kiểm tra.

Phiên AI phản biện độc lập PASS, hash 6 file và log gắn trong
[receipt](ai/evidence/nutrition-diary-live-read-20261129.json). Không giả sự kiện
CLI ACCEPTED hay đổi BLOCKED cũ; không tạo commit để bypass dirty-doc gate.
Metadata tiến độ ở PLAN/STATUS/CURRENT_STATE/board và append-only DECISIONS
được cập nhật; bộ scope/product/AC và tất cả lịch sử/receipt cũ giữ nguyên.

## Tiếp theo và giới hạn giữ nguyên

Kiểm thử app bằng phiên người dùng trên Pixel_7 và kiểm chứng quyền A/B bằng
tài khoản/dữ liệu thử được phép; không tự tạo tài khoản hoặc ghi nhật ký để có demo.
Trước search/ghi phải chốt Q3 snapshot/ngày và Q4 tập món/môi trường được phép.
Không chờ đủ 100 món, cũng không biến 40 reviewed/0 published thành quyền import.
M2–M6 và mục tiêu đủ bốn module giữ nguyên.

Không thay SQL/migrations/quyền/RLS, dữ liệu Supabase, catalog/manifest,
thiết bị/dữ liệu app, dependency, config runtime hay workflow controller.
Chỉ có truy vấn metadata remote; không lưu SQL snippet hoặc chuyển token.
Không stage/commit/push/PR/merge; giữ các thay đổi chưa commit từ trước.


Kiểm tra bảo toàn cuối: hash 6 file mã khớp phiên phản biện, 338 file baseline
khác giữ nguyên, 7 phần lịch sử byte-identical, DECISIONS chỉ nối thêm. Tám liên
kết local trong báo cáo hợp lệ, HEAD giữ nguyên và index rỗng. Dashboard tại
http://127.0.0.1:8767/ đã đọc note mới của M0/M1, cả hai PARTIAL, warnings=0;
không tạo lượt chạy controller hoặc sửa bằng chứng cũ.
