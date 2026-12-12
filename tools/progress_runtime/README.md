# M3 R0 BASIC runner

## Chẩn đoán sau login — offline only (06/12)

RETRY1/RETRY2 đều dừng sau A password HTTP200, trước getUser; nguyên nhân lịch sử
vẫn UNDETERMINED, cleanup A NOT_CONFIRMED. Không đọc lại raw output/credentials.
Owner chỉ cho phép bổ sung và kiểm chẩn đoán offline, chưa cho Auth retry mới.

Runner thêm diagnostic v1 gồm đúng version/actor/stage/reason enum cố định.
Phân biệt passwordLogin/currentSession/sessionRegistration/getUser/verifyUser/
lease và bước RPC. Không ghi message/error.code tùy ý, exception.toString,
email, actual UID, token, JWT claims, response body hay stack. Chỉ đối chiếu mã
SDK `invalid_credentials` với literal để xuất enum; mã lạ là sdkAuthFailure.
Cleanup không ghi đè failure stage; cleanup accepted vẫn không là revoke proof.
Full core complete cũng chưa PASS R0: finalizer vẫn cần đủ39requests, cleanup
accepted và admin postflight, đồng thời diagnostic phải là complete/none.

Sau sửa source, mọi manifest của các lượt đã claim cố ý không còn khớp source.
Không regenerate pins hay reset claims của chúng. Dùng package mới **offline-only**:

```powershell
python -B tools/progress_runtime/r0_runner.py --manifest docs/m3/PROGRESS_M3_R0_DIAGNOSTIC_OFFLINE_20261206.json --check
python -B tools/progress_runtime/r0_runner.py --manifest docs/m3/PROGRESS_M3_R0_DIAGNOSTIC_OFFLINE_20261206.json --check-bootstrap
python -B -m unittest discover -s tools/progress_runtime -p test_r0_runner.py -v
```

Package live_permitted=false; --live từ chối trước prompt/claim. Không có RETRY3
run/key/start approval mới. Các lệnh manifest mặc định bên dưới là quy trình
lịch sử, không dùng để vượt source-pin mismatch. Tests chỉ dùng loopback với
synthetic credentials/response, không chứng minh JWT thật hoặc chữa đúng lỗi cũ.

Owner chốt đúng 7 case R01–R06,R10 và chấp nhận ảnh hưởng phiên M2 có thể xảy ra.
Lượt chuẩn bị runner **không chạy Auth/JWT DEV**. Manifest account cũ là lịch sử
trước approval; runner manifest mới ghi việc chốt, không sửa receipt cũ.

Runner dùng SDK v2 hiện có cho login/getUser và ba RPC đọc. HTTP guard chặn host,
route, method, refresh, mutation, Storage và redirect trước dispatch; giới hạn
6 Auth +33 PostgREST attempts, mỗi login tối đa1/account. A lỗi thì chưa thử B.
Token/password chỉ trong RAM. Không đọc credential/cache của M2 hoặc mở queue.
Gate Flutter/SDK mutation giữ false, không provider/route/APK/device activation.

## Kiểm package offline

Từ repo đã xác minh, lệnh mặc định chỉ kiểm hashes/Git/manifest, không mạng/prompt:

```powershell
python -B tools/progress_runtime/r0_runner.py --check
python -B -m unittest discover -s tools/progress_runtime -p test_r0_runner.py -v
C:\flutter\bin\flutter.bat test --no-pub test/features/progress/progress_r0_runner_test.dart
```

File `test/runtime/progress_r0_live_test.dart` luôn SKIP khi chạy suite thông thường.
Test loopback có nhãn synthetic, không thể finalize thành PASS JWT thật.

## Khi owner yêu cầu bắt đầu lượt chạy thực tế

Không dùng metadata đã cũ của lượt chuẩn bị. Lưu fresh `get_project` và kết quả
SELECT [SQL metadata chỉ đọc](r0_metadata.READONLY.sql) từ đúng noura-dev thành
hai JSON raw MCP ở thư mục validation ngoài Git. Không có credential quản trị
trong runner; operator/MCP thực hiện SELECT pre/post. SQL chỉ trả flags/counts/
schema/history, không Auth-session inventory, email/nickname/body values.

```powershell
python -B tools/progress_runtime/r0_runner.py --pack-metadata --project-result "<project-result.json>" --sql-result "<sql-result.json>" --output "<preflight.json>"
```

Pack chỉ là kiểm dữ liệu/hashes của tool receipts do operator cung cấp; không
là chữ ký server hoặc JWT proof. Metadata phải còn5phút lúc bắt đầu; package
hashes,16migration entries,7schema sections, hai UID/guard flags và0Progress/
Storage phải khớp. Drift thì dừng, không tự regenerate pins/lookup keys/manifest.

Chỉ sau yêu cầu bắt đầu run, M2 đã idle (không Save/ambiguous pending) và fresh
preflight, operator chạy trực tiếp trong terminal local có hidden input:

```powershell
python -B tools/progress_runtime/r0_runner.py --live --run-id ae13db9f-c564-40df-b325-4a4b504e13fb --m2-idle --preflight "<preflight.json>"
```

Nhập client-safe key (`sb_publishable_...` hoặc legacy anon), email/password A/B qua prompt kín;
không truyền secret bằng args/chat/file. Kiểm shape/key role khớp SDK hiện có,
không thay server key verification; không lấy service_role để thay. Launcher không ghi hoặc in child stdout/
stderr (có thể chứa raw SDK exceptions). Child env chỉ có biến hệ thống cần thiết
và input R0, không thừa kế runtime opt-in M2/proxy/admin keys. Raw SDK errors bị
đổi thành trạng thái tĩnh, không đưa vào receipt. Đây không là RAM-zeroization.

Run directory cố định:
`%LOCALAPPDATA%/NouraAI/validation/m3-r0-live/<run_id>/`.
`claim.json` tạo exclusive trước fork; Dart thêm started.json exclusive trước
Auth để chặn cả entrypoint launch trùng. Giữ nguyên cả khi dừng; KHÔNG rerun cùng
run ID sau ambiguity. Không xóa claim, đổi key, reset user hoặc global signout
để vượt lỗi. Metadata hết hạn trong lúc nhập/build có thể dừng trước Auth; vẫn
giữ claim cho operator đối soát. Nếu child timeout, launcher chỉ dừng PID/tree
vừa tạo khi timeout/Ctrl+C, không kill theo tên tiến trình. Cleanup khi đó không được giả là xong.

Cleanup bình thường chỉ local signout phiên mới đã getUser-verified. HTTP200/204
ghi accepted, không chứng minh revoke policy R09. Mạng lỗi/expiry/503 ghi
NOT_CONFIRMED; không retry/global fallback. Không hứa phiên M2 cũ không đổi.

## R10 và chốt evidence

`result.json` là immutable, có R10 NOT_RUN và `AWAITING_ADMIN_POSTFLIGHT` khi
6case HTTP trước đã đạt. R07/R08/R09 luôn NOT_RUN. Postflight phải là fresh
get_project + cùng SELECT metadata SAU finished_at, counts/schema/history không
đổi. Pack thành postflight.json rồi:

```powershell
python -B tools/progress_runtime/r0_runner.py --finalize --result "<run-dir>/result.json" --preflight "<preflight.json>" --postflight "<postflight.json>" --output "<run-dir>/finalized.json"
```

Chỉ live evidence +39attempts đúng budget + cleanup accepted + metadata trước/
sau mới có thể tạo `PASS_R0_BASIC_7_CASES`. Raw result/claim không bị sửa/xóa.
Không nhận synthetic result, snapshot rỗng hoặc source code làm proof R10/JWT.
Empty A/B chưa chứng minh cross-owner isolation với dữ liệu thật phân biệt;
W1 vẫn chưa được phép. Không Progress preview/execute/fixtures, Storage hay
M3/AC-P/S/native acceptance từ R0 BASIC.
