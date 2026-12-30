# M3 Backend/Storage proposal — v0.1, chưa apply

**PROPOSED_ONLY**. Đọc cùng [contract draft](PROGRESS_M3_CONTRACT_DRAFT_20261206.md).
Không có SQL migration, bucket, Edge Function hay credentials được tạo trong đợt này.

## Hiện trạng kiểm tra mới

Read-only MCP tại `noura-dev / wuhxwgbhioooibquvbrt`, PG17.11,
06/12/2026 khoảng15:11 Asia/Saigon: project ACTIVE_HEALTHY; inventory public/
storage và ba schema noura_workout_* không có relations Progress. Storage
buckets rỗng, chưa có policy Storage. `profiles` chỉ có id, nickname,
onboarding_completed_at, created_at, updated_at; không có global timezone field.
Workout preference nằm trong `noura_workout_preferences.account_defaults`
(owner_id, timezone_iana, version, updated_at), không phải public.profile.
Không đọc dữ liệu người dùng hay ảnh; metadata không chứng minh authorization runtime.

Đã đọc source auth/session `supabase_workout_session_source.dart`, timezone
proposal và writer guard. Function remote `noura_workout_writer.owner()` có
auth.uid + session_id thuộc user + not_after + profile complete/nickname, khóa
SHARE. Đây là mẫu nền cần bảo toàn, không phải API Progress đã có. Không gọi
helper Workout trực tiếp từ M3 hay sửa helper chỉ để dùng chung. Vendor Auth
timebox/inactivity/single-session đầy đủ vẫn ngoài bằng chứng đã đo của M2.

## Proposal dữ liệu và concurrency

Tên bảng/schema sau đây là nháp, phải collision/preflight trước khi tạo:

| Relation | Dữ liệu/constraint/index dự kiến |
|---|---|
| progress_goal_phases | UUID, owner FK profiles, inclusive start/end, labels, version, tombstone. CHECK start≤end và bounds khi P-WINDOW được duyệt. Partial exclusion owner equality + daterange overlap cho active phases; xem xét btree_gist extension đã có trước. |
| progress_daily_metrics | UUID, owner FK, date, timezone snapshot, nullable numeric kg/cm, version, tombstone. UNIQUE(owner,date) bao gồm tombstone; CHECK≥1value khi active; kiểm precision/cap exact. Index owner/date phục vụ range. |
| progress_photos | UUID, owner/date, private immutable object key, server-clean metadata, state/version, tombstone. UNIQUE object key; index owner/date/id và owner/state. Không lưu original filename, EXIF, signed URL. |
| private progress preferences | Owner timezone/version; explicit setup. Không ghi Workout preference. |
| private progress commands/previews/receipts | Owner+command UUID unique; canonical payload hash/version, expected version, preview warning set/expiry và exact outcome; không public SELECT. Không lưu raw ảnh/token trong receipt. |
| private photo reservations/deletion jobs | Owner+photo UUID+operation/version, expiry, quota reservation, immutable path, retry state. Không tạo shared public job API. |

Exclusion constraint là phương án ưu tiên cho inclusive overlap, cần kiểm tra
operator class/extension/grants trên target trước SQL. Phương án không extension:
serialize bằng khóa một guard row theo owner rồi check+write trong cùng transaction;
mọi create/update/restore đều bắt buộc qua khóa đó. Không dùng SELECT trước INSERT
không khóa. Race metrics dùng UNIQUE(owner,date) + expected version CAS, không
`ON CONFLICT DO UPDATE` không điều kiện. Race quota3ảnh phải khóa theo owner/date,
tính cả reservation còn hiệu lực, không đếm ở client.

Lock ordering đề xuất: validate session/profile → owner command lock → phase/
day guard → target version → mutation+receipt nguyên tử. Recheck expiry sau khi
chờ khóa; transaction rollback không để partial business row/receipt. Retry
deadlock ở transport không được tự đổi key hay tạo mutation mới. Backend integration
cần kiểm active-session guards với real JWT; synthetic SQL claims chỉ là lớp local.

## Quyền và API nháp

Owner lấy từ server auth; cấm owner parameter do client quyết. Anonymous sign-in,
revoked/deleted/expired session, profile incomplete bị deny theo contract nền.
Mọi table exposed bật RLS; authenticated chỉ owner SELECT với live guards phù hợp,
không direct DML. Private schemas không exposed/client grants. Prefer invoker
wrappers; nếu privileged mutation bắt buộc dùng private definer dispatcher thì
explicit auth guards, search_path rỗng, fully qualified, revoke PUBLIC/anon và
helpers, chỉ grant intended capability. Không service key trong app.

| Nhóm | API ý định | Kiểm bắt buộc |
|---|---|---|
| Read | context/range/phase/metrics/photo metadata/compare | Owner+session, deterministic ordering, pagination complete witness, row versions, no missing-as-zero |
| Write | preview_progress / execute_progress / lookup_receipt | Allowlist op+shape, date+zone witness, exact version+canonical payload, warning confirmation, owner command binding |
| Phase | create/patch/delete/restore | Inclusive exclusion tại commit, own ID, stale phase selection invalid |
| Metrics | create/patch/delete/restore daily record | UNIQUE owner/date, omitted vs null,≥1value active, fixed decimal, no date move implicit |
| Photos | reserve/upload/finalize/read/delete/status | Reservation+quota+version+immutable key, no path spoof, byte validation, denied B/anon |
| Export | explicit snapshot + manifest + authorized media | Scope M3, same owner/version, no bearer URL/token, failure/pending disclosure |

Đổi payload sau preview làm preview stale. Replay chỉ trả immutable receipt sau
auth check; receipt replay không được tạo lại ảnh/bản ghi đã xóa sau đó. Không
gửi business mutation mới để đối soát timeout. Không reuse fixture command keys.

## Vòng đời ảnh và ranh giới quyền

Đề xuất một private bucket riêng, versioning OFF; exact tên sẽ pin sau approval.
Client không được create/update bucket hay move/copy/upsert object. Server tạo
immutable key theo owner/photo UUID; client không chọn đường dẫn của người khác.
Ưu tiên upload qua authenticated gateway có kiểm reservation; không cấp signed
upload capability dài hạn có thể tiếp tục ghi sau logout. Gateway dùng privilege
server cần check explicit owner/session/state trước mọi request; service-role bypass
RLS không phải bằng chứng an toàn. Resource giới hạn phải chặn trước decode lớn.

`reserved → uploading → processing → ready`; chỉ publish ready sau server kiểm
bytes/normalization/EXIF/hash và object tồn tại. Finalize timeout: lookup cùng
reservation/path/version trước retry. Upload success nhưng finalize fail vẫn
không ready; reconcile object tồn tại, không upload path mới. Reservation expired
không cho finalize/compare; cleanup orphan qua Storage API được theo dõi bằng job,
không tự chạy cleanup ở đợt chuẩn bị này. Không log bytes/measurements/URL/key bí mật.

`ready → delete_pending → deleted`: transaction tombstone ngăn read mới trước;
worker remove đúng immutable object, xác minh remove outcome và trạng thái cache
theo thiết kế. Failed remove giữ delete_pending và path để retry đúng object;
UI không báo bytes deleted chỉ vì metadata đã ẩn. Đổi account invalidate response,
memory image/cache và callback; download đang chạy có thể kết thúc nhưng không
publish vào account mới. Không bảo đảm thu hồi bản người dùng đã tải/chụp màn hình.

## Tài liệu Supabase đã kiểm tra 06/12 và tác động

- Private signed URL được kiểm quyền lúc ký; request qua signed URL không kiểm
  lại policy. Không xem logout hay đổi RLS là thu hồi URL cũ.
  [Storage access control](https://supabase.com/docs/guides/storage/security/access-control).
- Token expiry và cache TTL độc lập; theo tài liệu Smart CDN, cached response
  có thể còn phục vụ sau token expiry; xóa object cần thời gian propagate (tài
  liệu nêu tới60s). Gateway authenticated no-store được đề xuất để tránh cam kết
  strict TTL dựa riêng native signed URL. Cần đo target thực tế.
  [Smart CDN](https://supabase.com/docs/guides/storage/cdn/smart-cdn).
- Xóa bằng Storage API, không DELETE SQL metadata. Bucket versioned có thể giữ
  versions sau delete marker; không tự bật tính năng alpha hay nâng SDK.
  [Delete objects](https://supabase.com/docs/guides/storage/management/delete-objects),
  [changelog versioning01/12](https://supabase.com/changelog/object-versioning-lifecycle-policies).

AC-P3 yêu cầu URL hết hạn đúng TTL vẫn giữ nguyên. Nếu owner chọn direct signed
URLs, phải chứng minh cold/warm expiry và cache behavior đủ AC trước acceptance;
thất bại là gate chưa đạt, không đổi expected thành PASS. Gateway TTL proposal
cũng cần real tests (expiry đúng biên, active session và denial), không chỉ mocks.

## Trước apply và trước nghiệm thu

Sau khi contract chốt: viết exact SQL/API/bucket policy files, kiểm dependencies/
extensions và collision, hash source, local PG suite gồm race và RLS, review,
trình scope apply DEV cụ thể. Không `db push`, reapply M2 hoặc history repair.
Postflight pin function bodies/ACL/RLS/schema/migration deltas và bảo toàn miền cũ.
Storage provisioning/gateway deployment và synthetic fixture writes có scope riêng.

Sau apply được duyệt mới đo real JWT A/B/anon (bao gồm guessed IDs/path, direct
table/RPC/Storage/list/sign/move/copy/delete), expiry/cache và delete retry;
native save/reopen và two-date compare. AC-S3 cần export/delete thật trong scope
công bố; account deletion toàn hệ thống vẫn riêng. Receipt phải phân biệt local
oracle/local PG/real backend/native và reported vs fresh rerun.
