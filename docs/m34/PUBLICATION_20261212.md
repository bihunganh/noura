# Bản công bố mã nguồn tuần 11

M3 C11 đạt 18/18 trên Android DEV 5002. Bản tích hợp 6003 đạt R1–R6 cho luồng đọc M4. Chưa đóng D3 và toàn bộ AC-R2, AC-S1/S2. Xem [kết luận](M4_FINAL_REVIEW_6003_20261212.md).

Các biên nhận ghi lại nguồn cục bộ trước khi commit trên nền baa3270. Đã đối chiếu 445 đầu vào 6003 tại máy gốc. Mã ứng dụng giữ nguyên. Bản công bố thay địa chỉ email tài khoản thử B bằng dev-b@example.test trong các tệp dưới đây. Ba tệp Dart kiểm thử vì vậy khác mã băm ban đầu. Biên nhận và mã băm lịch sử vẫn mô tả bản gốc. Không dùng các kịch bản vận hành đã ẩn địa chỉ để chạy trên dịch vụ thật. Tệp bằng chứng riêng trên máy và APK không được đưa lên GitHub.

- `docs/m3/PROGRESS_M3_D1_INTEGRATION_OFFLINE_V01_MANIFEST_20261209.json`
- `docs/m3/PROGRESS_M3_ISSUED_TIME_B2_MANIFEST_20261207.json`
- `docs/m3/PROGRESS_M3_ISSUED_TIME_B2_RETRY1_MANIFEST_20261207.json`
- `docs/m3/PROGRESS_M3_SDK_NATIVE_PLAN_20261207.txt`
- `docs/m3/PROGRESS_M3_SR2_ACTIVATION_REVIEW_PACKET_20261207.txt`
- `docs/m3/PROGRESS_M3_SR2_OFFLINE_PROPOSAL_20261207.json`
- `test/runtime/progress_issued_time_b2_offline_test.dart`
- `test/runtime/progress_issued_time_b2_retry1_offline_test.dart`
- `test/runtime/progress_issued_time_offline_test.dart`
- `tools/progress_runtime/d1_readonly_namespace_v01.READONLY.sql`
- `tools/progress_runtime/sr2_activation_v2.py`
- `tools/progress_runtime/sr2_offline_contract.py`
- `tools/progress_runtime/sr2_v2_metadata.READONLY.sql`
- `tools/progress_runtime/test_d1_readonly_preflight_postgres_v01.py`
- `tools/progress_runtime/test_issued_time_b2_retry1_runner.py`
- `tools/progress_runtime/test_issued_time_b2_runner.py`
- `tools/progress_runtime/test_sr2_activation_v2.py`

Các chuỗi khóa giả dài trong bộ kiểm thử Python được thay bằng giá trị FAKE ngắn. Mã băm công cụ trong biên nhận trước đó chỉ áp dụng cho bản gốc.
