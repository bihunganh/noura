# Tuần 11 · 07–13/12/2026

Tuần này em hoàn thành phần theo dõi tiến trình cá nhân (M3) trên Android DEV và tích hợp màn hình tổng hợp dinh dưỡng, tập luyện và số đo cơ thể (M4). Em đã kiểm tra sáu tình huống đọc dữ liệu trên bản tích hợp. Phần đánh giá mức độ bám sát mục tiêu và việc kiểm chứng quyền truy cập vẫn còn mở. Báo cáo cập nhật đến ngày 12/12/2026.

## Theo dõi tiến trình cá nhân trên Android DEV

Em đã kiểm tra việc tạo giai đoạn, ghi và sửa số đo, so sánh hai mốc và quản lý ảnh riêng tư. Với dữ liệu thử từ 20 đến 26/11, sau khi mở lại ứng dụng, cân nặng tăng 1 kg và vòng eo giảm 1 cm. Đây là dữ liệu kiểm thử. Bản 5002 đạt 18/18 ca, gồm cả mất mạng, bấm lặp và đổi phiên. Em vẫn giữ riêng các yêu cầu ảnh chưa rõ kết quả để tránh gửi trùng.

[Minh chứng](../../evidence/week-11/results/m3-c11.json)

## Tích hợp và kiểm tra sáu tình huống đọc Progress Review

Em ghép dữ liệu ba phần theo khoảng ngày hoặc giai đoạn. Trong một ca thử có 2 ngày ghi ăn trên 9 ngày, ứng dụng hiển thị trung bình 151,64 kcal trên 2 ngày có nhật ký. Khi cả 3 ngày đều thiếu nhật ký ăn, ứng dụng không tính trung bình nhưng vẫn hiện 3 buổi tập. Em cũng kiểm tra việc đổi tài khoản A → B → A và mở lại ứng dụng. Bản 6003 đạt R1–R6. Phần ảnh chỉ dùng thông tin mô tả. 18 ca riêng của bản 5002 chưa được chạy lại đầy đủ trên 6003.

[Minh chứng](../../evidence/week-11/results/m34-6003.json)

## Rà soát kết quả kiểm thử và bổ sung minh chứng đồ án

Em đã bổ sung bảng đối chiếu đề cương, kịch bản demo, dữ liệu mẫu và cách tạo lại bảng kết quả trên GitHub ngày 09/12. Khi rà soát bản 6003, em phát hiện công cụ đối chiếu có thể bỏ sót trường hợp đảo số đo đầu và cuối kỳ. Sau khi sửa, công cụ phát hiện cả 7 trường hợp cố ý làm sai dữ liệu. Bộ kiểm thử Flutter của bản gốc ghi nhận 2.227 ca đạt và 25 ca bỏ qua.

[Minh chứng](../../evidence/week-11/results/verification.json)

## Phần còn lại

Em chưa đủ căn cứ để kết luận toàn bộ M4 đã hoàn tất. Phần tính mức độ bám sát mục tiêu (D3) đang hoãn. Đổi tài khoản trên màn hình chưa đủ để chứng minh máy chủ ngăn truy cập chéo và truy cập ẩn danh. Em chưa chốt bản phát hành toàn ứng dụng.

- Chốt cách xử lý D3 và đối chiếu phần còn lại của AC-R2, AC-S1 và AC-S2.
- Kiểm tra lại luồng ảnh trên bản tích hợp, hoàn thiện kịch bản và quay video demo khi đủ điều kiện.

[Mã nguồn tích hợp](https://github.com/bihunganh/noura/tree/657cc0906e51799adea439a99a98112f0d21cc34) · [Nhật ký sử dụng AI](../../ai-logs/week-11.yaml)
