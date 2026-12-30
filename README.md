# NOURA · Nhật ký ăn uống, tập luyện và tiến trình

NOURA giúp người tập trả lời câu hỏi **“Trong giai đoạn này, mình đã ăn và tập thế nào, cơ thể thay đổi ra sao?”** Màn hình Tổng kết đặt nhật ký ăn, buổi tập và số đo trên cùng khoảng ngày. Khi thiếu nhật ký, người dùng cần thấy khoảng trống đó trước khi diễn giải kết quả.

**Bản bàn giao kỹ thuật ngày 30/12/2026** · Flutter + Supabase · Android DEV 8086, biến thể mục tiêu theo ngày. Quyển và slide đang chờ góp ý. Kho công khai chỉ cung cấp mã nguồn, hướng dẫn và minh chứng chọn lọc.

| Muốn kiểm tra | Mở |
|---|---|
| Kết quả sử dụng thử và giới hạn | [Tuần 14](reports/week-14/report.md) · [Bảng tổng hợp](experiments/results/week-14.csv) |
| Mã nguồn và kiểm thử | [Flutter](lib/) · [Kiểm thử](test/) · [Supabase](supabase/) · [Phiếu kiểm tra](evidence/week-14/checks.md) |
| Trình diễn | [Kịch bản](defense/demo-script.md) · [Video trích đoạn tuần 13](evidence/week-13/demo/noura-note9.mp4) |
| Đối chiếu đồ án | [Đề cương](docs/proposal-compliance.md) · [Trạng thái](docs/STATUS.md) · [Báo cáo các tuần](reports/) · [Nhật ký AI](ai-logs/) |

## Chạy kiểm thử từ bản sao sạch

Dùng Flutter 3.44.2, Dart 3.12.2 và Python 3.12 hoặc tương thích. Tại thư mục gốc chạy

```sh
flutter pub get
dart pub get --directory=tools/food_catalog
dart format --output=none --set-exit-if-changed .
flutter analyze --no-pub
flutter test --no-pub -j 4
flutter build web --no-pub --no-wasm-dry-run --no-web-resources-cdn
python -m pip install pyyaml jsonschema
python scripts/validate_submission.py
python scripts/reproduce_results.py --check
python -m unittest discover -s tests
```

Lệnh tái lập kiểm tra các bảng MVP lịch sử. Bộ kiểm thử Python đối chiếu thêm tuần 13 và 14. Xem [hướng dẫn phiên bản](docs/DELIVERY.md) trước khi chạy app. Web chỉ dùng để kiểm tra biên dịch. Các phép thử cục bộ không yêu cầu cấp quyền vào dữ liệu DEV.

## Phạm vi đánh giá

Nhật ký, mục tiêu, lịch sử, ảnh riêng tư, Tổng kết và trợ lý có các điều kiện chạy riêng. Lệnh ghi qua trợ lý cần người dùng xác nhận. [Kết quả tuần 13](reports/week-13/report.md) ghi riêng thiết bị, phiên bản và mốc đo. Video ghép hai bản DEV chưa chứng minh mọi luồng trên một APK. [Hồ sơ MVP ngày 09/12](docs/MVP_EVIDENCE_STATUS_20261209.md) là ảnh chụp lịch sử. Chưa có xác nhận nghiệm thu cuối của GVHD.
