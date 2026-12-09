# Bảng kết quả tái lập từ minh chứng

Chạy từ repo root:

```powershell
python scripts/reproduce_results.py
python scripts/reproduce_results.py --check
```

Không cần token, Supabase, Flutter, mạng hoặc dữ liệu cá nhân. Script kiểm SHA256 của các input đã công bố, lấy nutrition basis từ manifest dev6, tính bằng Decimal và đối chiếu các snapshot đã quan sát ngày30/11. `--check` chỉ đọc, kiểm CSV hiện có khớp kết quả tính lại.

Hash trong `input-sha256.json` tính trên văn bản chuẩn hóa CRLF→LF để cùng kiểm được trên Windows/GitHub Linux. `copy-provenance.json` giữ SHA256 byte gốc của các tệp copy; các log và receipt bổ sung được cấu hình Git giữ nguyên byte, không thay receipt lịch sử.

- `nutrition-snapshot-check.csv`:2 mẫu gram×4 chỉ tiêu, kỳ vọng theo basis100g, observed lấy từ receipt DB, sai số tuyệt đối theo4chữ số thập phân. Đây là kiểm tra lại phép đối chiếu trên quan sát lịch sử, không phải truy vấn DB mới hoặc test thuật toán đang chạy.
- `test-summary.csv`: số pass/skip/fail ở từng phiên bản/ngày. Không cộng các bộ test thành tổng độc lập hoặc coi số test tăng là chất lượng sản phẩm tăng. M3 full-suite ngày09/12 có1FAIL; file chạy riêng31PASS là lần chạy khác.
- Receipt M2 chỉ xác nhận bounded Android DEV. Report/receipt M3 là bản sao giữ nguyên để truy vết phần còn thiếu; đường dẫn máy gốc trong receipt là provenance, không phải liên kết công khai có thể mở.

Chưa có số đo SUS, completion rate người dùng, p50/p95 CRUD hay groundedness của AI. Không dùng bảng test hoặc snapshot để thay những phép đánh giá này.
