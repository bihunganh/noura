# Đối chiếu kết quả tuần 12

[Mã nguồn dùng để kiểm tra](https://github.com/bihunganh/noura/tree/28af4aad6e511edcefc480b765659a578389cfdd) · [Giới hạn của bản công khai](https://github.com/bihunganh/noura/tree/28af4aad6e511edcefc480b765659a578389cfdd/docs/WEEK12.md)

Các đường dẫn docs trong results.csv chỉ đến biên bản ở workspace M6 cục bộ. Bảng tách số liệu theo bản dựng. Tệp verification.json giữ mã băm gốc trước khi Git chuẩn hóa xuống dòng. Đã kiểm tra khớp hai APK 8073, 8074 và sáu tệp nguồn, kiểm thử, cấu hình ghi trong biên nhận. Không đưa tệp APK và ảnh cá nhân lên GitHub.

Ngày 20/12, từ thư mục gốc bản mã công khai, chạy lại các lệnh sau với Flutter và Node có sẵn.

```sh
flutter pub get --offline
flutter test --no-pub --reporter expanded test/features/assistant/voice_transcription_test.dart test/features/nutrition_diary/nutrition_add_screen_test.dart test/features/nutrition_diary/m6_catalog_photos_test.dart
node --test supabase/functions/noura-assistant/*.test.mjs
```

Tệp flutter.txt đã bỏ đường dẫn máy. Hai bộ kiểm tra tập trung không cộng vào 3.379 ca của bản đầy đủ. Trong 100 ảnh sản phẩm trong APK DEV, 67 ảnh chưa xác minh quyền phân phối được giữ riêng. Muốn kiểm đủ ảnh bán lẻ cần bộ tài nguyên DEV.

Trong voice.csv, lọc source=vais1000 và prompt=on để so hai mô hình cùng điều kiện. Cột draft chỉ tính trên 14 câu đủ điều kiện, cột wer_pct đo tỷ lệ lỗi từ trên 30 mẫu. Độ trễ của phép gọi thử khác thời gian từ lúc nói đến khi xem bản nháp trên điện thoại.
