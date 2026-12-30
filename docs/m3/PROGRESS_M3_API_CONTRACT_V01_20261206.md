# Progress API v1 — implementation/proposal, chưa apply

Đợt tiếp tục theo owner “ok tiếp tục”. Q5-M3-A/B là hai quyết định nghiệp vụ
đã duyệt riêng; các giới hạn/kiểu wire dưới đây là implementation baseline từ
draft khuyến nghị và lựa chọn kỹ thuật của Codex. Không gọi mọi chi tiết này
là owner đã duyệt riêng. Không triển khai Storage/export/SDK/app wiring ở đây.

## Đích và ranh giới tin cậy

Source: `supabase/proposals/progress_api_v01.sql`, sau foundation v0.1 và
`btree_gist` trong schema extensions. Năm public wrappers SECURITY INVOKER
gọi một private SECURITY DEFINER dispatcher với search_path rỗng; helpers không
client EXECUTE, sáu bảng vẫn private/RLS/deny-client. Không service key trong app.

Caller owner lấy từ auth.uid và verified JWT request context; không owner param.
Guard kiểm auth.users không anonymous/deleted/banned, session_id thuộc owner và
not_after, profile hoàn tất/nickname, JWT exp. SHARE locks bảo vệ user/session/
profile trong transaction; kiểm lại sau chờ owner-lock và cuối dispatch. Kiểm
cuối thất bại rollback cả target+receipt; không cam kết COMMIT/network kết thúc
trước deadline. Không coi synthetic GUC/role tests là proof chữ ký JWT/Auth policy.

Owner-wide advisory transaction lock dùng hash có namespace: shared cho đọc,
exclusive cho preview/execute/lookup. Hash collision chỉ serialize, không đổi
owner predicate. API chỉ hỗ trợ READ COMMITTED, từ chối isolation khác để không
đưa verdict no-write dựa trên snapshot receipt cũ. Không can thiệp M2 helpers.

## Public RPC

| RPC | Input |
|---|---|
| read_progress_context | p_request_nonce UUID |
| read_progress_snapshot | p_from DATE, p_to DATE, p_request_nonce UUID |
| preview_progress_mutation | p_command_key UUID, p_canonical_envelope TEXT, p_request_nonce UUID |
| execute_progress_mutation | các trường preview + p_confirmation JSONB |
| lookup_progress_receipt | các trường preview, không confirmation |

Mỗi response có `protocol=noura-progress-api-v1`, action, owner_id,
request_nonce và body. Mutations/lookup echo command_key và exact envelope.
Nonce là binding response của adapter tương lai, không quyền hạn/backend proof.

Context trả timezone/preference_version và calendar(today,issued_at,valid_until).
Chưa cấu hình: timezone=null, version=0, calendar=null; đọc lịch sử vẫn được,
không đoán UTC/Vietnam/device zone. Calendar tối đa5phút, trước local-date change
ở độ phân giải giây; helper thời gian chỉ private, caller không truyền server clock.
Đổi timezone chỉ đổi mặc định cho bản ghi mới; snapshot date/zone cũ giữ nguyên.

Snapshot trả ALL owner phases (cả tombstone), metrics/photos đúng hai biên range,
sort ổn định date/id, metrics decimal strings2digits và missing=null. Ảnh chỉ
id/owner/date/version/state; không object key/URL/bytes. Revision hash chỉ dữ liệu
range, không bao gồm context/calendar; adapter không được reuse calendar vì
revision không đổi. Shared owner lock giữ tập đọc nhất quán với writer hợp tác.
Technical read bounds:1000phases,5000metrics,5000photos,4MiB JSON. Vượt giới hạn
trả lỗi, không truncate/giả empty. Đây không là business write cap; pagination/
export lớn vẫn cần thiết kế tiếp, đặc biệt khi toàn bộ phase vượt1000.

## Exact mutation envelope

Client tương lai serialize JSON ổn định, giữ nguyên bytes khi pending/replay.
Server không đòi JSONB::text formatting của PostgreSQL. Text tối đa16KiB, JSON
object và unique keys ở mọi cấp; unknown keys bị từ chối. Cùng semantic JSON
nhưng khác bytes với key đã apply cũng trả unknown, không tự normalize thành MATCH.

```json
{
  "contract": "noura-progress-server-v1",
  "operation": "metric_patch",
  "expected_version": 1,
  "context": {"timezone": "Asia/Ho_Chi_Minh", "preference_version": 1},
  "data": {"id": "00000000-0000-0000-0000-000000000099", "date": "2026-12-06", "weight_kg": "71.00"}
}
```

| Operation | Data / phiên bản |
|---|---|
| preference_set | timezone IANA; expected_version hiện có,0lần đầu. Context hiện tại (null/0 nếu chưa có). Cũng phải preview/confirm; không auto-save. |
| phase_create / phase_patch / phase_restore | id,start_date,end_date,name,objective,note đầy đủ; create expected0, khác exact current version. |
| phase_delete | id; tombstone cùng ID/version mới, không sửa metrics/ảnh. |
| metric_create / metric_patch / metric_restore | id,date; optional weight_kg/waist_cm. Omitted giữ giá trị cũ, explicit null clear. Active target≥1value; restore same tombstone ID/day. |
| metric_delete | id,date; tombstone giữ ID/day/zone nhưng clear hai giá trị ở active table. |

UUID wire lowercase chuẩn; dates canonical Gregorian1900–2100; numeric wire
string đúng2decimals (`70.00`), >0 và≤1000.00. UI raw input có thể≤2decimals nhưng
adapter phải canonicalize từ typed values, không round3digits. Giá trị thiếu
không đổi thành0. Phase date inclusive, không overlap cùng owner tại commit;
future phase được phép. Metrics active date≤today của account preference hiện tại,
không365day rule. Khi đổi zone làm ngày cũ tạm thành future, không sửa active
values/restore cho tới accounttoday tới ngày đó; delete vẫn cho bản ghi hiện có.
Không chuyển date/owner/zone qua patch và không update Nutrition targets.

Name/objective/note trim và code-point bounds80/500/1000; label trim set explicit
Unicode whitespace/BOM, không dựa locale trim của client. Warnings target: kg<30
hoặc>350, waist<30 hoặc>250, thứ tự weight_check rồi waist_check; ngưỡng chống
nhập nhầm, không chẩn đoán. Server tính lại trên target, không tin warning từ UI.

## Preview / execute / receipt

Preview không ghi business record. Challenge lưu owner/session/key/exact envelope,
expected version/warning set, random id+secret, TTL5phút. Cùng challenge còn hạn
được reuse; explicit preview mới sau expiry có ID khác. Confirmation chỉ gồm
preview_id và secret, không raw JWT/password. Chưa apply thì challenge không
được dùng từ session khác, kể cả cùng owner. Scope client/SDK lease vẫn cần làm.

Execute giữ owner lock, kiểm context/CAS/overlap/date/warnings/proof/expiry, kiểm
lại sau chờ, rồi mutate+readback target+receipt trong cùng transaction. Stored
target phải khớp confirmed target; drift/receipt fault abort, không trả receipt giả.
Giữ immutable result snapshot và confirmation hash trong receipt, không log proof.

| Outcome | Nghĩa và hành vi client tương lai |
|---|---|
| preview | Chưa apply; UI explicit confirm/cancel còn cần được nối qua controller. |
| applied,replayed=false | Một mutation và receipt cùng transaction. |
| applied,replayed=true | Receipt cũ bất biến, không mutate lại; được reconcile sau preview expiry/current context đổi khi phiên hiện tại hợp lệ. |
| rejected,known_not_applied=true | Dispatch hiện tại rollback domain/conflict effects, không phải lời hứa mọi request khác sẽ không tới server sau đó. Giữ đúng key cho reconciliation. |
| unknown,known_not_applied=false | Key đã có receipt nhưng envelope/proof không khớp; không suy là chưa ghi, không đổi key. |
| not_found,known_not_applied=false | Chưa thấy receipt dưới lock tại thời điểm lookup; request transport cũ có thể chưa tới. Không tự retire/regenerate/resend mới. |

Auth/serialization/lock timeout/internal SQL errors không bị biến thành safe
rejection. HTTP failure/timeout phải giữ durable command và reconcile. Replay
execute đòi proof hash đúng; lookup authenticated owner đọc receipt không cần
proof. Replay trả historical receipt, không hồi sinh bản ghi đã bị xóa/sửa sau đó.

## Chưa được triển khai bởi gói này

SDK transport/lease decoder, durable pending DB, command controller/explicit
confirm UI, preference settings UI, app composition và mọi media/export. Metadata
photo table/read không là Storage permissions/byte validation. Không tự cleanup
previews/tombstones/receipts hoặc hứa retention30ngày khi scheduler chưa có. Các
ledger vẫn có thể chứa snapshot cũ sau delete record; không là erase/export toàn
tài khoản. DEV apply chỉ là nền tích hợp tiếp, chưa production hay M3 acceptance.
