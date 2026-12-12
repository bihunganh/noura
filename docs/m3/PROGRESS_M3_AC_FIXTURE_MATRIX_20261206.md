# M3 AC → fixture → bằng chứng cần thu

Trạng thái **PREPARED_NOT_ACCEPTED**. Fixture synthetic v0.1 nằm ở
[progress_m3_v01.json](fixtures/progress_m3_v01.json). Các case gắn
`owner_approved` chỉ xác nhận expected rule đã chốt; không là code/backend PASS.
`scope_required` là yêu cầu đã giữ; `proposal` phụ thuộc P của contract nháp.
Mọi runtime scenario đều `NOT_RUN`; script chỉ kiểm coherence và oracle offline.

| AC | Fixture/case group | Expected | Lớp kiểm tiếp theo / điều kiện đóng |
|---|---|---|---|
| P1 | PH-* inclusive, containment, adjacency, A/B, same-day, invalid order, edit self | Cùng owner shared endpoint là conflict; ngày kế liền kề hợp lệ; owner khác độc lập | Domain + local PG exclusion/transaction + real API create/edit/delete/reopen; không chỉ widget |
| P1/S1 | RT-PH-RACE, RT-PH-EDIT, RT-PH-DELETE | Race overlap đúng1commit; edit stale0write; delete không rewrite underlying history | Hai DB connections + signed JWT scope; so row versions/fingerprints; native filter |
| P2 | DM-* unique key, patch/update/delete/restore, at-least-one | Cùng owner/date vẫn1record và cùng ID khi sửa; A/B tách; null khác omitted | Oracle cardinality + controller + PG unique/CAS + real CRUD + native restart |
| P2 | CMP-* A70→71,80→79; absent field; one/no row; exact zero; swapped input dates | +1.00kg/−1.00cm; missing=null với lý do; zero chỉ khi hai giá trị có thật | Decimal oracle, Dart/backend expected-actual, compare UI; source IDs/versions |
| P1/P2/R3 | RANGE-* both endpoints, outside, empty, owner B | Chỉ owner/ngày đúng khoảng; không kéo gần nhất ngoài range | Domain/SQL range và native phase selection; M4 integration còn riêng |
| P2/S2 | VAL-* precision/cap/warnings | Null/negative/NaN/3decimals bị xử lý đúng; warning pin vào preview | Sau P-METRIC/P-WARN approval; client/server parity, confirm/cancel0write |
| P1/P2/S1 | RT-AUTH, RT-DIRECT, RT-DAILY-RACE | Deny B/anon/revoked/incomplete; spoof owner; direct DML denied; same-day race1record | Real JWT/PostgREST/backend; no fake claims as live Auth proof |
| P2/S2 | RT-REPLAY, RT-AMBIGUOUS, RT-STALE, RT-SWITCH | Exact replay1mutation; changed key payload denied; pending key preserved; no account leak | Controller+SQLite+real backend/native process death; distinguish injected response loss from radio outage |
| P3 | PHOTO-* zero/one/two ready dated photos, same-day, uploading, failed, tombstone | Only two distinct dated ready photos produce pair; one photo is insufficient; no invented photo | Metadata oracle + actual synthetic image upload and native two-date compare |
| P3/S1 | RT-PHOTO-RIGHTS | A allowed; B/anon deny list/read/sign/upload/update/move/copy/delete; no bypass gateway | Actual Storage/gateway endpoints incl guessed path, signed capability misuse; no real body photos |
| P3 | RT-PHOTO-TTL | t=TTL−1 allowed; t=TTL and TTL+1 denied under selected design, cold/warm/cache | Wall-clock real backend/storage proof + response headers; direct signed URL failure keeps gate OPEN |
| P3/S3 | RT-PHOTO-DELETE | New read denied after tombstone; remove fail=delete_pending; retry same path; no versions/orphans under declared deletion scope | Actual Storage API deletion/read probes, cache propagation and app cache/session switch; no SQL-only delete claim |
| P3/S2 | RT-PHOTO-PARTIAL, RT-PHOTO-CONTENT, RT-PHOTO-QUOTA | Partial upload not ready; invalid MIME/size/EXIF handled; race limit enforced | Server byte/metadata inspection + concurrent reservation + restart/reconcile; synthetic color/test-pattern images only |
| S3 | RT-EXPORT-DELETE | Same-owner/version snapshot+manifest; deny B; deleted data absent; no URL/token leakage | Real export and typed delete evidence; M3-only disclosure, full cross-module S3 still pending |
| E1 | RT-NATIVE | Phase→daily record edit→two photos→compare→restart; safe locked/loading/error/conflict/missing states | Exact source/APK/package/entrypoint/device provenance + preservation plan; no Flutter installer fallback |

## Synthetic baseline

Owner symbols `A` và `B` không phải UID thật và không được tự bind sang tài khoản
DEV. Clock baseline đọc/range là `2026-12-20T17:30:00Z`. Scenario
RT-DATE-WINDOW dùng clock riêng `2026-12-06T17:30:00Z`: tại Asia/Ho_Chi_Minh là
07/12, tại America/Los_Angeles là06/12; kiểm P-DATE, không dùng clock máy
đang chạy. Ngày comparison A01/12 và06/12:70/80→71/79.
Phase A01–12/12 có thể chứa future dates theo P-WINDOW; đó chưa là rule được duyệt.

Mỗi scenario runtime trong JSON có ID, AC IDs, decision status, preconditions,
expected assertions, required layers và `NOT_RUN`. Không gán PASS từ checker.
Ảnh chỉ metadata tổng hợp; fixture không chứa ảnh thật/URL/token/UID live.

## Cách dùng

Chạy từ repo: `python -B tools/progress_contract/validate_m3_fixture.py`.
Checker không network/DB/storage/SDK và không mutate product data. Nó kiểm
ID/decision references, date validity, phase/range/decimal/missing/cardinality
oracle, ảnh ready và expected results. Đây là validation fixture, không phải
Progress implementation hoặc nghiệm thu AC-P/S. Chốt đề xuất trước khi chuyển
các proposal-case thành mandatory executable product tests.

Chưa giao task UI: API chỉ nháp, chưa có typed controller pinned. Khi API được
review, Codex tạo task.txt exact allowlist và owner chuyển Antigravity thủ công.
Antigravity trả file list/SHA/diff/commands/exits/logs/failures/limits; Codex rerun
và review thật. Không lấy số test trong report làm số test Codex chạy mới.
