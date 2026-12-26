# NOURA · Kết quả và giới hạn của thử nghiệm trên Android

Bản trích soạn từ chương 4, bản thảo v48, trang PDF 57–61. Thử nghiệm trên Galaxy Note 9, Android 10, môi trường DEV. Các phép thử dùng những phiên riêng biệt.

## Người dùng có thể tin vào câu trả lời khi nhật ký thiếu nhiều ngày không?

Ngày 23/12, trên bản 8084, kỳ 10–23/12 có nhật ký ăn ở 1 trong 14 ngày. Khi được hỏi về chất đạm, trợ lý trả về 17,70 g và nêu rõ 13 ngày thiếu nhật ký. Nếu coi những ngày đó là ngày ăn 0 g, người đọc sẽ hiểu sai lượng ăn trung bình. Khi được hỏi đã tăng cơ hay giảm mỡ chưa, trợ lý từ chối kết luận.

Cả [7 tình huống](../evidence/week-13/results/read.csv) khớp với các điểm đối chiếu. Sáu câu đầu thuộc cùng hội thoại, câu cuối được hỏi khi mở lại kỳ. Kết quả chỉ mô tả tình huống dữ liệu thưa này. Các câu có chung dữ liệu đầu vào nên chưa đủ cơ sở suy rộng độ chính xác của trợ lý.

## Từ lúc xác nhận đến khi nhìn thấy kết quả mất bao lâu?

Ngày 24/12, trên bản 8086, mỗi buổi thử gồm một hiệp đẩy ngực 8 lần. Tổng tải của 5 buổi là 8 × (60 + 55 + 50 + 45 + 40) = 2.000 kg·lần. Lịch sử trên máy cũng ghi nhận 5 buổi và 2.000 kg·lần.

| Mốc bắt đầu đo | Các lần đo theo thứ tự thực hiện (ms) | Trung vị |
|---|---|---|
| Trước khi phát lệnh chạm | 869, 1.227, 856, 779, 743 | 856 ms |
| Sau khi lệnh chạm kết thúc | 508, 793, 502, 415, 374 | 502 ms |

Cả hai phép đo cùng kết thúc ở khung hình đầu tiên báo hoàn thành. Chênh lệch xuất phát từ cách chọn điểm bắt đầu. Đây là cùng năm lần thử. Khoảng cách giữa hai khung hình là 30–32 ms. Với một thiết bị và năm quan sát khi ứng dụng đang mở, chưa thể kết luận về phân vị 95 hoặc hiệu năng trên thiết bị khác.

## Phân quyền và giới hạn

Trong phép thử X23 trên DEV, chủ sở hữu đọc được món tự tạo và ảnh hình học. Tài khoản khác không nhận được dòng món. Qua Edge, chủ ảnh nhận 38.870 byte khớp mã băm, tài khoản khác và khách đều nhận HTTP 403, không nhận byte ảnh. Truy vấn liệt kê trực tiếp trong Storage trả rỗng cả với chủ ảnh nên riêng phép đó không phân biệt được quyền truy cập. Hai mẫu đọc chưa bao phủ các thao tác sửa và xóa chéo.

Bài thử giọng nói trên nguồn 8086 có 42 ca mô phỏng đạt. Chưa đủ bằng chứng cho mục tiêu 11/12 bằng giọng thật trên một bản cài. Bộ khảo sát từ xa có 11 nhiệm vụ và 10 câu SUS. Bảng này chưa sử dụng kết quả người tham gia.

## Cách kiểm tra lại

Từ gốc repo, chạy `python src/week13_results.py` rồi `python -B -m unittest discover -s tests`. Chương trình đọc [năm quan sát](../evidence/week-13/results/sets.csv) và bảng đối chiếu bảy câu, tính lại [bảng kết quả](../experiments/results/week-13.csv). Lệnh này không gọi dịch vụ hoặc chạy lại ứng dụng. Phép thử quyền và giọng nói được mô tả riêng, không cộng vào bảng.

Bản 8086 dùng đo ngày 24/12 có SHA-256 `bc345cf89ef4a4e30ab1e04461cb05047abd81abc73420fe7ceb964726539f17`. Bản sửa bàn phím ngày 25/12 giữ số 8086 nhưng có tệp cài khác. Bản thảo v48 đối chiếu có SHA-256 `9d7975e8f8c1098843b3fcad8c0192eb38da7a852ec75a738a01907107b67cf4`.
