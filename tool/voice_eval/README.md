# M6 · Đánh giá giọng nói tiếng Việt

**Đã đo Vosk Windows với giọng tổng hợp. Chưa đo Gemini hoặc giọng người thật.** [Biên bản 8060](../../docs/m6/M6_8060/README.md). `cases.json` chứa 37 câu tự soạn, gồm 12 ví dụ của đề bài. Nhóm đơn giản đã xác định trước gồm V13–V24. Mục tiêu 90% trên nhóm này cần ít nhất 11/12 bản nháp đúng lần đầu. Không suy rộng sang giọng thật. V36 và V37 phải dừng ở hỏi lại, không tạo bản ghi.

## Phạm vi thử

- Chỉ dùng âm thanh tổng hợp từ câu mẫu, không chèn tên người, hồ sơ, lịch sử, mã tài khoản hay giọng riêng tư. Không ghi nội dung mic hay transcript thật vào tệp. Máy chấm không gửi mạng. Hai bộ thử dùng cùng các WAV theo từng mã câu, với cùng bước tra danh mục cục bộ. SHA-256 được đối chiếu giữa hai báo cáo, không chứng nhận nguồn gốc âm thanh.
- Edge chỉ xét POST `audio/wav` với JWT người thử qua cổng M5 và tiêu đề `x-noura-voice: synthetic-v1`. Dùng RIFF PCM 16-bit little-endian, mono 16 kHz, đầu tệp chuẩn 44 byte, 0,25–20 giây. Không lưu WAV. Chỉ gửi đoạn âm thanh và chỉ dẫn cố định cho Gemini. Không tự thử lại khi có lỗi. Máy chủ giới hạn 15 giây.
- Mặc định đóng. Cần kiểm tra điều khoản, tư cách người thử, dự án chỉ dùng Free Tier, hạn mức thực tế và quyền triển khai riêng trước khi duyệt. Môi trường máy chủ kiểm tra `NOURA_M6_VOICE=approved-synthetic-free-v1` và `NOURA_M6_VOICE_SHA256` gồm 1–100 SHA-256 chữ thường của WAV tổng hợp đã duyệt, ngăn cách bằng dấu phẩy, không khoảng trắng. Cờ chỉ ghi nhận phê duyệt của người vận hành, không phát hiện thay đổi billing. Không thay đổi cấu hình trong lần kiểm thử ngoại tuyến.
- [Gemini 3.5 Flash-Lite](https://ai.google.dev/gemini-api/docs/models/gemini-3.5-flash-lite) hỗ trợ [WAV nội tuyến](https://ai.google.dev/gemini-api/docs/audio) và [kết quả JSON](https://ai.google.dev/gemini-api/docs/structured-output). [Hạn mức](https://ai.google.dev/gemini-api/docs/rate-limits) theo dự án, kiểm tra tại AI Studio. [Điều khoản dịch vụ miễn phí](https://ai.google.dev/gemini-api/terms) cấm gửi thông tin cá nhân, nhạy cảm hoặc bí mật, có thể có người đọc nội dung. [store=false](https://ai.google.dev/gemini-api/docs/interactions) tắt lưu đối tượng tương tác, không thay thế điều khoản đó.

## Chuẩn bị kết quả cho M7

Chạy từ gốc kho với Node 24. Lệnh đầu chỉ kiểm thử hợp đồng và máy chấm. Hai lệnh sau dành cho khi có báo cáo đo độc lập.

```powershell
node --test supabase/functions/noura-assistant/*.test.mjs tool/voice_eval/*.test.mjs
node tool/voice_eval/score.mjs gemini.synthetic.json
node tool/voice_eval/score.mjs gemini.synthetic.json vosk.synthetic.json
```

Mỗi tệp là một object với `engine` bằng `gemini-3.5-flash-lite` hoặc `vosk-model-small-vn-0.4`, `source` bằng `synthetic` và mảng `attempts` có đúng 37 phần tử. Mỗi lần thử bao gồm các trường sau.

- `id` theo bộ câu và `sha256` của toàn bộ WAV tương ứng.
- `ms` đo từ lúc có đủ WAV đến khi nhận bản nháp đầu tiên sau tra danh mục hoặc báo lỗi. Ghi cả thời gian chờ lỗi. Tách ngày chạy, môi trường, bản dựng, phiên bản bộ câu, giọng tổng hợp và tình trạng mạng trong biên bản M7.
- `plan` là kết quả v1 trước khi sửa theo hợp đồng trong `supabase/functions/noura-assistant/voice_plan.mjs`, kể cả các trường null. Khi lỗi, ghi null. Nếu chỉ có transcript thì cung cấp object có transcript để chấm lời, các chỉ số cấu trúc sẽ tính là trượt.
- `catalog` là mảng kết quả **tra cục bộ** theo thứ tự món hoặc bài, dùng `catalog_key` hoặc mã bài chung trong `workout_guide_data.dart`. Mỗi null nghĩa là cần người chọn hoặc chưa có lựa chọn phù hợp. Nếu lỗi toàn bộ thì ghi mảng rỗng. Không đưa các đáp án vào yêu cầu nhận dạng.

Máy chấm in số đúng và tổng ca. Transcript so khớp nguyên câu sau NFC, chữ thường, thu gọn khoảng trắng và bỏ dấu câu thông thường, giữ thanh điệu và cách đọc số. Tên, lượng, đơn vị và dữ liệu tập tính theo vị trí có đáp án khác null. Nhiều món yêu cầu khớp toàn bộ các trường từng món đúng thứ tự. Ánh xạ tính theo câu, gồm cả quyết định để người dùng chọn. Bản nháp đầu cần khớp mọi trường nghiệp vụ, thứ tự, ánh xạ và danh sách cần hỏi lại, cho phép khác lời chép nếu nghĩa trích xuất đúng. Ca lỗi vẫn vào mẫu số. p50 và p95 lấy thứ hạng làm tròn lên. Giữ kết quả giọng thật riêng nếu sau này được phép.
