> Cập nhật 30/12/2026 · [Kết quả UAT và SUS](../reports/week-14/report.md) bổ sung NF05 và NF07. Ba người tự báo cáo, SUS 59,17 dưới mục tiêu 68. Chưa xác nhận đủ hiệu năng, quyền riêng tư hay toàn bộ luồng tích hợp qua khảo sát. Các đánh giá cũ dưới đây giữ theo thời điểm ghi nhận.

# Bảng đối chiếu đề cương — DATN-K64-SV105

[Đối chiếu tuần 12 · 20/12/2026](../evidence/week-12/results/compliance.md)

Em lập bảng ngày 09/12/2026 dựa trên đề cương `NOURA_De_cuong_DATN_hoan_chinh.docx` được cung cấp và các receipt đã lưu. [Trích yêu cầu và hash đề cương](../evidence/mvp/data/proposal-requirements.txt) dùng để truy vết. Các trạng thái dưới đây là tự đánh giá theo bằng chứng, không phải xác nhận của GVHD. “Đạt có giới hạn” chỉ áp dụng đúng môi trường/phiên bản được ghi; chưa phải MVP tích hợp đã nghiệm thu.

| Mục đề cương | Cam kết | Kết quả hiện có | Trạng thái / phần còn lại | Minh chứng |
|---|---|---|---|---|
| F01, F04 | Tài khoản, hồ sơ và mục tiêu dinh dưỡng | Nền đăng nhập/onboarding và Nutrition đã có nghiệm thu Android DEV; chưa đủ toàn bộ xuất/xóa tài khoản | Đạt có giới hạn; F14 còn thiếu | [Report M0/M1](M0_M1_NUTRITION_RUNTIME_20261130.md) |
| F02 | Tìm món, định lượng, ghi bữa, tổng ngày | 6 món gram-only; luồng search → preview → confirm → Today/Diary trên APK4003 | Đạt có giới hạn Android DEV; không nhận mọi serving hay Web write đã đạt | [Receipt cuối](ai/evidence/m0-m1-runtime-20261130.final.json) |
| F03 | Món/công thức cá nhân nhiều nguyên liệu | Backend món riêng có kiểm tra giới hạn; chưa có UX tạo công thức hoàn chỉnh | Chưa; cần rà soát phạm vi với GVHD, không coi là đã làm | [Giới hạn Nutrition](M0_M1_NUTRITION_RUNTIME_20261130.md) |
| F05 | Template/lịch tập | M2 core ưu tiên ghi buổi và lịch sử | Điều chỉnh đề xuất về độ sâu; template/lịch nâng cao chưa đạt, không tự coi GVHD đã chấp thuận | [Receipt M2](../evidence/mvp/results/m2-owner-acceptance-20261206.json) |
| F06, F07 | Ghi set/reps/kg, warm-up, lịch sử/PR/volume | M2 đạt bounded Android DEV, app workoutdev APK4008/entrypoint riêng | Đạt có giới hạn cho phần ghi trong receipt; chưa suy ra RPE/RIR/rest timer đầy đủ hoặc cùng APK Nutrition | [Receipt M2](../evidence/mvp/results/m2-owner-acceptance-20261206.json) |
| F08, F15 | Chỉ số cơ thể và goal phase | M3 có source/UI/SDK và một số kiểm chứng DEV riêng | Một phần; gate Progress đóng, chưa nghiệm thu native cuối | [Checkpoint M3](../evidence/mvp/results/m3-diagnosis-report-20261209.txt) |
| F09 | Ảnh trước/nghiêng/sau, căn khung, so sánh, timeline/timelapse | Phần ảnh riêng tư M3 chưa nghiệm thu; gói D1v07 dừng trước apply SQL/bucket-create | Chưa; hai ảnh/so sánh cơ bản là hướng core, timelapse/căn khung chưa làm và cần ghi rõ điều chỉnh | [Lượt D1v07](../evidence/mvp/results/m3-d1v07-run-report-20261209.txt) |
| F10–F12 | AI READ–ANALYZE–ACT nhiều miền | Chưa có nghiệm thu AI trong sản phẩm | Chưa; AI phát triển phần mềm không thay tính năng AI cho người dùng | [Trạng thái tổng hợp](MVP_EVIDENCE_STATUS_20261209.md) |
| F13 | Cảnh báo bất thường trước lưu | Có validation theo từng module; chưa đủ toàn miền và AI | Một phần; cần đối chiếu AC ở bản tích hợp | Các receipt module ở trên |
| F14, NF01–NF03 | Quyền dữ liệu, riêng tư, xuất/xóa và độ tin cậy | Có kiểm Nutrition A/B/anon; M2 có bounded acceptance; chưa kiểm đủ ảnh và xuất/xóa xuyên module | Một phần; không coi một module đạt là toàn đồ án đạt | Report M0/M1, M2 và checkpoint M3 |
| F16 | Progress Review cùng date range/phase | Chưa có nghiệm thu Review chạy cùng dữ liệu Nutrition/Workout/Progress | Chưa; ưu tiên giai đoạn tiếp theo | [Trạng thái tổng hợp](MVP_EVIDENCE_STATUS_20261209.md) |
| NF04, tiêu chí đánh giá | CRUD dưới2s, SUS, người dùng thật và AI groundedness | Chưa có số đo đáp ứng/SUS/benchmark AI hợp lệ trong gói này | Chưa; không dùng số test pass thay số đo hiệu năng hoặc đánh giá người dùng | [Giải thích bảng số đo](../evidence/mvp/results/README.md) |
| NF05, NF07 | Tiếng Việt, UX và kiểm thử | Có UI tiếng Việt trong Nutrition, còn nhãn tiếng Anh; test/log đã có | Một phần; full Flutter M3 ngày09/12 có1FAIL dù chạy riêng file31PASS | [Log và bảng test](../evidence/mvp/results/test-summary.csv) |

Em giữ nguyên nguồn/receipt và ghi rõ phần chưa đạt. Những điều chỉnh phạm vi cần được trao đổi/xác nhận với GVHD; bảng này không thay thế quyết định đó. Mục tiêu chốt app15/12/2026 là kế hoạch của chủ dự án, không phải kết quả nghiệm thu.
