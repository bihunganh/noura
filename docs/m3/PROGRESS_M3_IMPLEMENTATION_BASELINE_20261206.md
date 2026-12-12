# M3 implementation baseline — 06/12/2026

Owner tiếp tục sau khi nhận draft/fixture: **“ok tiếp tục triển khai”**.
Đây là quyền tiếp tục implementation theo phương án khuyến nghị đã trình bày,
không phải bằng chứng owner đã duyệt riêng từng con số/alternative của draft.
Giữ nguyên [draft v0.1](PROGRESS_M3_CONTRACT_DRAFT_20261206.md) và fixture làm
baseline lịch sử; không sửa nhãn proposal của fixture thành owner_approved.

## Quyền và lựa chọn của lượt implementation

| Nhóm | Trạng thái / cách dùng |
|---|---|
| Q5-M3-A/B | OWNER_APPROVED rõ ràng: inclusive no-overlap; một record/owner/day, edit giữ record. |
| Implementation local | OWNER_AUTHORIZED_CONTINUATION qua câu trên; domain/controller/test, SQL proposal kiểm local, task UI để owner chuyển tay. |
| P-DATE/WINDOW/ZONE-HISTORY | IMPLEMENTATION_BASELINE từ phương án khuyến nghị; date1900–2100, metrics≤accounttoday, không365day limit, history timezone giữ nguyên. Chưa có server calendar/SDK integration. |
| P-PHASE/METRIC/WARN/WRITE/COMPARE | IMPLEMENTED_LOCALLY: limits/precision/warnings/patch/CAS/tombstone/comparison như draft. Đây là lựa chọn triển khai đã công bố, không nâng thành phê duyệt nghiệp vụ riêng của owner. |
| P-COMMAND | Chưa làm transport preview/execute/receipt/durable pending. LocalPreview không phải server preview; không có confirm/save. |
| P-PHOTO/ACCESS/DELETE/EXPORT | Chưa triển khai upload/gateway/physical delete/export. Có metadata types và chọn đúng hai ảnh ready khác ngày. Gateway là hướng khuyến nghị; signed URL là alternative chưa chọn. |
| Remote apply/provision/install/write gate | Chưa thực hiện. Chỉ trình scope cụ thể khi đủ exact API/schema/storage package và review. |

## Kết quả slice hiện tại

`lib/features/progress/domain/progress.dart` sở hữu date/range/value/phase/daily
record/photo metadata/snapshot và expected delta. Fixed hundredths không qua
double; grammar input decimal chuẩn dùng dấu chấm, tối đa2decimals. UI không
được tự parse/round/validate hay chọn ngày thay người dùng.

`application/progress_controller.dart` có complete snapshot read interface,
opaque session scope + epoch guards, timeout, calendar freshness wall+monotonic,
read-only khi không có lịch, local preparation và nhãn Việt. Text methods giữ
validation ngoài widgets. Lịch tối đa5phút là guard kỹ thuật local tạm thời;
server witness protocol/TTL chính thức chưa có. `ProgressCalendar` shape không
chứng minh timezone IANA/auth; adapter tương lai phải kiểm server và SDK lease.
Local lifetime lấy remaining TTL tại lúc nhận, không cấp lại full lifetime cho
response chậm. Monotonic budget và timer spent-state chặn clock rollback làm
sống lại lịch đã hết hạn; test dùng Flutter controlled clock, không sleep20ms.

`progressWritesEnabled=false`; không có execute transport hay persistence.
Không nối route/provider/app shell, không fake repository sản phẩm, không tác
động Nutrition/Workout. Local preview không sửa snapshot và không thể commit.
Widget UI tới đây chỉ là component độc lập; chưa là luồng M3 app chính.

## Foundation SQL — NON-APPLIED PROPOSAL

`supabase/proposals/progress_foundation_v01.sql` tạo sáu bảng private, RLS và
revoke toàn bộ quyền client; không public table/RPC/policy SELECT. Không exposed
schema. Daterange inclusive exclusion chống overlap ở DB, UNIQUE(owner,date)
bao gồm tombstone. NUMERIC không typmod + CHECK scale chặn silent3decimal rounding.
Photos giữ key owner/ID và yêu cầu metadata clean khi ready; chưa là byte validation.

Metadata remote08:40:14UTC06/12: không Progress collisions/buckets; `btree_gist`
**chưa cài**. Proposal fail nếu extension không có trong schema extensions.
Không tự cài remote extension: nếu chọn cách này, gói apply sau phải ghi riêng
dependency đó và quyền apply. Local test dùng binary/extension PG17 đã có sẵn.
Tham khảo [range/exclusion PG17](https://www.postgresql.org/docs/17/rangetypes.html)
và [btree_gist PG17](https://www.postgresql.org/docs/17/btree-gist.html).

Owner FK RESTRICT chủ ý chặn account-delete chưa xử lý cleanup module; không
cascade metadata ảnh làm orphan bytes. Future controlled deletion phải xử lý
Storage trước. Foundation không kiểm live auth/session/profile, IANA membership,
today witness, version increment/immutable fields, receipts immutability, quota,
normalization hay physical deletion. Những phần đó cần narrow writer/service và
test riêng trước apply; không coi schema này là package backend hoàn chỉnh.

## Kiểm chứng và giới hạn

Flutter domain/controller tests gồm fixture61ca và các ca lifecycle/reentrancy/
late response/timeout/calendar/version/missing/owner. Local PostgreSQL suite
154checks PASS trong cluster riêng, stopped cuối lượt; roles synthetic và admin
inserts chỉ kiểm constraints/ACL, **không** Supabase Auth/JWT/Storage.
Lượt PG đầu124checks rồi dừng vì test đoán SQLSTATE22000 cho range đảo; actual
CHECK trả23514. Giữ cluster/result cũ, sửa expected23514 và chạy mới đủ154.
Không hạ yêu cầu từ chối range đảo.

M3 vẫn PARTIAL_LOCAL_SLICE; AC-P1–P3/S1/S3 chưa nghiệm thu runtime. Xem
receipt slice cho số kiểm mới và SHA256 nguồn. M2 vẫn accepted theo scope cũ.
Không gọi reviewer phụ khi owner chưa yêu cầu.
