# NOURA 7102 · Thử nhận dạng tiếng Việt cục bộ

Bản kiểm thiết bị độc lập dành cho Android 13+ ARM64. Gói com.example.noura.m5voskcheck, tạo từ lib/main_m5_voice_check.dart. Thay cầu nối Android trong thư mục dựng riêng dưới build. Giữ nguyên widget nhập tay, bộ phân tích Food của lần chụp nguồn và cơ chế hủy khi vào nền. Không dùng cấu hình DEV, không mở mạng, không ghi nhật ký. Chưa tích hợp Vosk vào APK đầy đủ.

## Dựng lại

Dùng PowerShell 7 tại thư mục gốc M5. Không chạy hai lần vào cùng thư mục. Tệp stage.py kiểm SHA-256 trước khi dùng, không tự tải. Đặt đúng ba tệp trong build/m5-vosk-checked-7102 trước khi dựng.

- [Vosk Android 0.3.75](https://repo.maven.apache.org/maven2/com/alphacephei/vosk-android/0.3.75/vosk-android-0.3.75.aar)
- [JNA 5.18.1 Android](https://repo.maven.apache.org/maven2/net/java/dev/jna/jna/5.18.1/jna-5.18.1.aar)
- [vosk-model-small-vn-0.4](https://alphacephei.com/vosk/models/vosk-model-small-vn-0.4.zip) · [Thông tin giấy phép mô hình](https://alphacephei.com/vosk/models) · [Bản mẫu Android](https://github.com/alphacep/vosk-android-demo/blob/master/app/build.gradle)

SHA-256 là dấu vân tay của tệp thu được. Mã SHA-1 của hai AAR đã đối chiếu với Maven Central. Không có xác nhận chữ ký độc lập của mô hình. Trước phân phối phải kiểm đầy đủ nghĩa vụ giấy phép của thư viện, model và thành phần đi kèm.

```powershell
python -I -B -X utf8 tool/m5_vosk/stage.py 2
./tool/m5_vosk/assemble.ps1 -Attempt 2
python -B -X utf8 tool/m5_vosk/verify.py 2
```

Bản dựng cần sẵn SDK, JBR, Gradle và bộ nhớ đệm Flutter. Nếu đã có build/m5-check-gate/vosk-7102.apk thì verify.py sẽ dừng trước khi ghi đè. Không tái dùng số phiên bản cho một bản khác đã cài. Số lần dựng ở ví dụ cần chọn thư mục chưa tồn tại.

## Khi người thử có mặt

1. Kiểm package, chữ ký, SHA-256 và máy thật duy nhất. Không ghi đè 7101, 7007 hay dữ liệu cá nhân. Nếu có hộp thoại bất thường thì dừng.
2. Người thử chủ động bấm Nói một món ăn và tự quyết định quyền. Sau khi cấp quyền, cần bấm lại. Đợi chỉ báo mic trước khi nói. Lần đầu có thời gian nạp mô hình. Giới hạn 10 giây nghe và 18 giây toàn lượt ở Android. Không thu tệp audio hoặc ghi log nội dung.
3. Thử trước V-02 “Thêm 150 gram cơm gạo trắng nấu chín vào bữa 2 hôm nay”. Kiểm riêng nhận dạng, sửa transcript, phân tích và trạng thái chưa ghi. Vosk có thể trả số bằng chữ. Giữ nguyên kết quả trước sửa để chấm số trường đúng, nếu cần tự sửa thành chữ số trước khi phân tích. Không mặc định chuyển bữa trưa thành Bữa 2.
4. Thử V-01, hủy, im lặng và đưa app xuống nền. Đối chiếu phiếu gốc docs/m5/M5_R0_MIC_WORKSHEET_20261212.json. Chỉ ghi số trường đúng, thời gian, mã lỗi, số lần bấm và sửa. Không lưu âm thanh, lời thật, ID máy hoặc ảnh chứa thông tin riêng.
5. Nếu gặp lỗi thư viện, không mở được mic, im lặng hoặc hết thời gian, quay về nhập tay. Không gửi sang dịch vụ khác. Không tính thử nhập tay là thành công STT, không chấm lưu ACT trên bản 7102.
