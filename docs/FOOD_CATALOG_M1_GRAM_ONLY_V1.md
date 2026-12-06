# Chính sách development 6 món M1 — gram-only v1

Chủ dự án đã duyệt trong chat ngày 29/11/2026: “Duyệt 6 món và chính sách
gram-only cho noura-dev”. Quyết định áp dụng riêng snapshot
`m1-dev-catalog-6.gram-only.v1`, development project `noura-dev`, không là
production release hay xuất bản manifest canonical 40 món.

## Thành viên và nguồn giữ nguyên

Chỉ `starter-v1-c01`, `c02`, `c04`, `c16`, `c26`, `c39` trong starter-v1:
ức gà sống, ức gà nướng chín, trứng luộc, cơm gạo trắng hạt dài không tăng cường
vi chất/nấu chín/không muối, chuối chín hoặc hơi chín/tươi, dầu ô liu dùng salad
hoặc nấu ăn. Giữ chính xác item_version, nutrition_digest, trạng thái chế biến,
nguồn, review/licensing, 24 token dinh dưỡng và giới hạn phần ăn được đã duyệt.
Không thêm alias, recipe, portion, yield hoặc chuyển đổi gram/ml tùy ý.

## Ngoại lệ portion có phiên bản, giới hạn rõ

Riêng sáu thành viên này, publication development được phép **không có default
household portion**. Đây là thay đổi được chủ dự án duyệt so với default-portion
gate trước đây, chỉ có hiệu lực sau khi snapshot/mapping và các kiểm tra liên
quan đạt. Mọi món/bản phát hành khác vẫn theo policy hiện hữu; không tự mở rộng.

Người dùng phải nhập gram: ô lượng ban đầu **để trống**, >0 đến 5000 g, tối đa
bốn số thập phân; có preview rồi chủ động xác nhận. Basis 100 g dùng giải thích
và tính toán, không được gán thành khẩu phần gia dụng đã duyệt. Hiển thị tên/
phạm vi chế biến, nguồn/version/attribution và nhãn dữ liệu demo phát triển.
Backend tiếp tục tính snapshot, kiểm quyền và idempotency. Giá trị nguồn không
bị AI hoặc UI sửa theo mong muốn.

## Publication/import

Snapshot development riêng phải `import_ready`, đúng sáu thành viên `published`,
có publication timestamp thực sau phê duyệt, kế thừa review timestamp trước đó.
Ngày lấy nguồn chỉ có độ chính xác ngày; ánh xạ lưu tại UTC 00:00 của chính ngày
đó không được diễn giải thành thời điểm truy xuất chính xác. Chủ dự án đã chấp
nhận quy ước ánh xạ này trong câu hỏi phê duyệt.

Validator hiện có phải đạt STRUCTURE VALID/RELEASE READY; ba cảnh báo thiếu soft
target vẫn công bố. Kiểm tra bổ sung bắt buộc: membership, token/digest/source,
scope/policy, mapping cột operational, replay fail-closed và nguyên vẹn canonical
40. Không chỉ dùng cờ releaseReady thay thế những điều kiện này.

SQL đã được kiểm tra chéo phải xác minh đúng project ngoài DB, trusted admin,
PostgreSQL/RLS, khóa bảng và catalog toàn bộ rỗng trước INSERT. Kiểm toàn bộ giá
trị và không có aliases/portions trước COMMIT. Không UPSERT/UPDATE/DELETE, không
đổi schema/grants/RLS. Nếu remote không rỗng thì dừng để đối chiếu; không chạy
lặp hay tự ghi đè. Phê duyệt không miễn kiểm tra artifact và postflight.

## Nghiệm thu còn riêng

Phê duyệt/import không đồng nghĩa M0/M1 đã đạt. Phải kiểm thử app Android theo
phiên A/B, nguồn/không dấu/alias trong phạm vi có thật, ngày/bữa/lượng, lỗi/retry,
snapshot/tổng/persist/restart và quyền backend. Không tạo alias để giả đã được
review, không nhận fixture/metadata thay runtime, không cần chờ 100 món.

Manifest canonical và bằng chứng cũ không được viết lại. Snapshot import và
biên bản áp dụng/postflight sẽ có evidence riêng gắn SHA và kết quả thực tế.
