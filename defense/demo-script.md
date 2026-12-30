# Trình diễn Android DEV 8086 · 6 phút

Dùng một tài khoản thử với dữ liệu mô phỏng. Trước khi chiếu, tắt thông báo và chọn một kỳ có nhật ký của cả ba phần. Ghi lại số ban đầu để so sánh.

| Thời gian | Thao tác | Điều cần thấy |
|---|---|---|
| 0–1 phút | Mở Tổng kết, chọn giai đoạn | Khoảng ngày và số ngày thiếu dữ liệu |
| 1–2 phút | Thêm món ăn, đọc một món và lượng, kiểm tra bản nháp | Chỉ ghi khi xác nhận, kiểm tra tổng ngày |
| 2–3 phút | Mở buổi tập đã ghi | Bài, mức tạ, số lần, số hiệp và lịch sử |
| 3–4 phút | Xem Tiến trình và hai mốc | Cân nặng, số đo và ảnh mô phỏng |
| 4–5 phút | Trở lại cùng kỳ, chọn kỳ ngắn hơn | Đối chiếu các nguồn theo ngày, không coi ngày thiếu là ăn 0 kcal |
| 5–6 phút | Hỏi trợ lý về dinh dưỡng trong kỳ | Kiểm tra số liệu với Tổng kết và nêu giới hạn |

Nếu mất mạng, dùng [trích đoạn tuần 13](../evidence/week-13/demo/noura-note9.mp4) và nói rõ hai phiên bản. Nếu dùng bàn phím thay mic, chỉ ghi nhận nhập bằng chữ. Đây là kịch bản dự kiến.

---

# Kịch bản demo NOURA — bản chuẩn bị ngày 09/12/2026

[Kịch bản tuần 12 · 20/12/2026](../evidence/week-12/results/demo.md)

Em chuẩn bị kịch bản theo kết quả đã có; chưa quay video demo mới. Không ghép các ảnh tĩnh thành video rồi gọi là quay thao tác thật. Trạng thái chuẩn bị: **chưa đủ demo end-to-end toàn MVP**.

## Chuẩn bị

- Đối chiếu [bảng phạm vi](../docs/proposal-compliance.md), APK/source hash và các tài khoản thử được phép. Không dùng dữ liệu hay ảnh cơ thể cá nhân trong video.
- Nutrition: receipt APK4003, package `com.example.noura`, Pixel_7 API36, noura-dev, ngày dữ liệu30/11/2026. Nếu APK/dữ liệu hiện đã đổi, không nhận kết quả cũ là kiểm thử lại.
- Workout: receipt APK4008, package `com.example.noura.workoutdev`, entrypoint `lib/main_workout_dev.dart`; đây là demo DEV riêng, không giả làm cùng APK tích hợp.
- Dùng hai mẫu A/B tổng hợp; chủ dự án tự đăng nhập ngoài phần quay. Không quay mật khẩu, token, console SQL, email hoặc định danh thật. Không wipe/cài đè app hoặc chạy migration chỉ để tạo video.
- Chỉ thực hiện thao tác dữ liệu khi đúng môi trường và phạm vi được chủ dự án cho phép. Kịch bản là hướng dẫn trình diễn, không phải quyền tự chạy backend.

## Luồng trình bày dự kiến, khoảng 5–7 phút

| Thời lượng | Người trình bày / thao tác | Kết quả và điểm cần nói rõ |
|---|---|---|
| 0:00–0:45 | Giới thiệu ba miền Nutrition, Workout, Progress và hướng Review/AI | Phân biệt phần đã kiểm chứng với phần đang làm; không nói toàn MVP đã hoàn thành |
| 0:45–2:00 | Nutrition: tìm món, nhập gram, xem preview, xác nhận, mở Today/Diary | Nếu thực hiện lượt ghi mới phải có phạm vi cho phép. Có thể chỉ đọc lịch sử30/11 và đối chiếu A138.3kcal; nói rõ đây là dữ liệu thử |
| 2:00–2:45 | Đổi ngày/lịch sử; kiểm tra quyền A/B nếu được phép | Đăng nhập ngoài phần quay; không để lộ credential. Không xem ngày thiếu log là người dùng không ăn |
| 2:45–4:15 | Mở Workout DEV riêng: xem buổi, set warm-up/working và lịch sử/PR | Chỉ trình bày chức năng thực có trên APK4008. Nêu rõ app DEV riêng; không suy tăng PR thành tăng khối lượng cơ |
| 4:15–5:15 | Trình bày Progress và các phần còn thiếu | Gate Progress còn đóng, ảnh chưa nghiệm thu. Nếu chỉ dùng ảnh UI/fixture thì gắn nhãn bản minh họa local; không nói lưu backend đã chạy |
| 5:15–6:30 | Nêu thiết kế Review/AI, kết quả số đo và giới hạn | Review/AI/voice chưa có nghiệm thu. Hiển thị bảng snapshot và test, kể cả full-suite M3 lỗi; không diễn ACT giả |

## Video dự phòng và tiêu chí kết thúc

Thư mục dự kiến `evidence/mvp/demo/`. Hiện **chưa có video demo thật được xác minh**, nên chưa đăng ký loại `demo_video` trong manifest. Ảnh UI ngày30/11 có ở `evidence/mvp/screenshots/`, chỉ là minh chứng tĩnh.

Sau khi quay cần lưu video thật với phiên bản app/nguồn/ngày/môi trường, kiểm tra đoạn đầu/cuối và các luồng quan trọng, lọc thông tin cá nhân; cập nhật manifest bằng đường dẫn video đúng. Cần một bản Android tích hợp chạy được các miền bắt buộc trước khi nhận toàn hệ thống end-to-end. Không coi việc có kịch bản là đã có video hoặc đã qua G1.

## Minh chứng tuần 13 · ngày 26/12/2026

[Video quay màn hình Galaxy Note 9](../evidence/week-13/demo/noura-note9.mp4) gồm ba trích đoạn đã bỏ âm thanh và thanh trạng thái, có nhãn phiên bản. Mở tệp MP4 để xem dự phòng.

- 0–4 giây · 8084 ngày 23/12. Ghi 150 g cơm vào bữa trưa, kiểm tra thông báo đã lưu.
- 4–10 giây · 8084. Chọn Hôm nay trong Tổng kết, đối chiếu 195 kcal với phần cơm.
- 10–15 giây · 8086 ngày 24/12. Xác nhận một hiệp đẩy ngực 45 kg × 8 và xem trạng thái hoàn tất.

Các lần quay thuộc các phiên thử riêng. Video chưa bao phủ toàn bộ kịch bản trên một APK. Khi trình bày, cần nói rõ phạm vi này.
