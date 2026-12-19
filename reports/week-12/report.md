# Tuần 12 · 14–20/12/2026

**DATN-K64-SV105 · NGHIỆM THU & VIẾT QUYỂN**

Tuần này em kiểm tra cách NOURA tổng hợp nhật ký ăn, buổi tập và số đo trong cùng giai đoạn. Em mở rộng danh mục lên 250 thực phẩm USDA, 70 bài tập và 100 mã sản phẩm. Em cũng so sánh hai mô hình nhận dạng tiếng Việt để đánh giá khả năng ghi nhật ký bằng giọng nói.

## W12-S01 · Hoàn thiện gói MVP 6 hạng mục

**Đang thực hiện.** Em ước tính đã chuẩn bị 4/6 hạng mục (67%) gồm bảng số liệu, kiểm thử, đối chiếu đề cương và bộ minh chứng. Hai mục còn mở là kiểm thử xuyên suốt trên bản chốt và demo. Tỷ lệ này chỉ áp dụng cho gói G2.

Trên Pixel 7, bản 7017 ghi nhận 2 ngày có nhật ký ăn trong 11 ngày từ 04 đến 14/12, cùng 3 buổi tập, 14 hiệp chính và tổng khối lượng 5.615 kg·lần. Bản 8023 đạt 12/12 luồng trợ lý bằng văn bản. Trên Galaxy Note8, bản 8074 giữ được bản nháp khi quay lại từ màn hình tra mã hoặc công thức. Khi nhập tay mã Choco Pie, ứng dụng hiển thị 139,9 kcal cho 33 g. Ca này chưa kiểm tra camera hoặc lưu món vào bữa.

| Bản kiểm tra | Kết quả | Giới hạn |
|---|---|---|
| 8059 · Note8 | Số ảnh riêng tư lần lượt là 9, 10 và 9 sau khi thêm rồi xóa ảnh thử | Chỉ xác nhận chuỗi thao tác này |
| 8074 · Profile DEV · Note8 Android 14 | Bản ghi kiểm thử Flutter cục bộ có 3.379 ca đạt, 8 bỏ qua, 0 lỗi | Chưa chạy lại toàn bộ trên bản công khai |
| Mã công khai · 20/12 | [63/63 Flutter](../../evidence/week-12/results/flutter.txt) và [33/33 Node](../../evidence/week-12/results/node.txt) | Hai bộ kiểm tra tập trung, không cộng dồn với kết quả trên |

## Điều em rút ra khi thử giọng nói

Với cùng 30 mẫu giọng tổng hợp có gợi ý, Whisper Large V3 tạo đúng 5/14 bản nháp đủ điều kiện, còn Turbo đúng 3/14. Turbo có tỷ lệ lỗi từ thấp hơn (36,64% so với 38,14%) và độ trễ trung vị thấp hơn (698 so với 776 ms). Em ưu tiên V3 để thử tiếp vì người dùng cần đúng món và lượng ăn khi lưu.

## Việc còn lại trước khi chốt MVP

Em chưa có đủ minh chứng chạy xuyên suốt và video demo trên cùng một APK. Chất lượng nhận giọng người thật vẫn cần kiểm tra trên Samsung. Em tách kết quả theo bản dựng, chuẩn bị kịch bản 5 phút và kiểm tra lại các phần giọng nói, thêm món, ảnh danh mục và trợ lý trên bản mã công khai.

## Kế hoạch tuần sau

- Chạy toàn bộ kịch bản trên một APK, kiểm giọng thật và quét bao bì, lưu bảng kết quả và video demo.
- Đối chiếu số liệu, cập nhật chương thực nghiệm và xin GVHD xác nhận các mục còn mở trước khi chốt MVP.

## Tài liệu đối chiếu

[Bảng số liệu](../../evidence/week-12/results/results.csv) · [Thử nghiệm giọng nói](../../evidence/week-12/results/voice.csv) · [Đề cương](../../evidence/week-12/results/compliance.md) · [Kịch bản demo](../../evidence/week-12/results/demo.md) · [Minh chứng và cách chạy lại](../../evidence/week-12/results/README.md) · [Nhật ký AI](../../ai-logs/week-12.yaml) · [Mã nguồn](https://github.com/bihunganh/noura/tree/28af4aad6e511edcefc480b765659a578389cfdd)
