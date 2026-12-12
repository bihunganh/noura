## M4 · Bàn giao luồng đọc Android DEV 6003 · 12/12/2026

Đã chốt phạm vi R1–R6 cho gói 6003. Có thể dùng bộ ca đã kiểm để chuẩn bị M5 READ/ANALYZE. Trước khi đóng toàn bộ M4 cần hoàn tất phần còn lại của AC-R2 theo quyết định về D3 và kiểm chứng AC-S1/S2 liên quan. Giữ riêng các cổng ACT, voice, ảnh và phát hành.

[Kết luận độc lập và kiểm thử lại](m34/M4_FINAL_REVIEW_6003_20261212.md)

## M4 Progress Review · 12/12/2026

Đã chạy R1–R6 trên [M34 6003](m34/M34_ANDROID_6003_20261212.md). Khi đưa sang nhánh chung cần đối chiếu manifest nguồn, giữ tách biệt cấu hình debug với candidate và kiểm lại bản đích nếu có thay đổi. Theo dõi riêng D3, giới hạn đọc dinh dưỡng 31 ngày và ca đổi phiên bản phase trên thiết bị.

## M3 COMPLETE · Android DEV · 12/12/2026

Đã thực hiện kế hoạch C11 trên cùng APK, đạt 18/18 ca. Giữ cặp ảnh 20 và 26/11 cho bàn giao, giữ nguyên các dữ liệu được bảo vệ và hai cổng ảnh đóng.
Bước kế tiếp ở M4 là kiểm tra nguồn Progress cùng Nutrition và Workout trên cùng khoảng ngày, gồm trường hợp thiếu mốc và đổi tài khoản. Nhập giọng nói cần nghiệm thu riêng.

[Biên nhận Android DEV](m3/PROGRESS_M3_C11_ANDROID_ACCEPTANCE_20261212.receipt.json) · [Kết quả từng ca](m3/PROGRESS_M3_C11_RUNTIME_MATRIX_20261212.json)

### Kế hoạch trước khi chạy C11

M3 — Yêu cầu hoàn tất và nghiệm thu18ca trên C11 · 12/12/2026.

Mục tiêu hiện tại: AC-P1–P3/M3A01–18 trên cùng APK cuối. C11 đã sửa luồng cập nhật
ảnh sau đối soát, có witness Review M3 và QA độc lập với các ID đã cách ly.
Local1846PASS25SKIP/Node29/SQL41/analyze/Web; một build offline, chưa Android.
Đi tiếp: duyệt đúng SHA C11 trong receipt → preflight mới → Pixel_7/noura-dev,
giai đoạn20..26Nov,2mốc/2ảnh mới, toàn bộ ca quyền/pending/restart/race/quota/
projection. Không lấy các APK C2..C10 làm PASS C11 hoặc đổi unknown cũ thành PASS.
Giữ29Nov/07Dec/pending03Dec; cuối lượt đóng cả hai cổng.0đồng. M3 vẫn PARTIAL.
Xem m3/PROGRESS_M3_C11_ACCEPTANCE_PLAN_20261212.md và build receipt cùng ngày.

--- Kế hoạch trước ---

M3 — Tiếp tục C1 sau receipt/review UI — 11/12/2026.

Owner đã duyệt gói C1; build sau khi UI được review.97/98 input C1 khớp;
chỉ widget trong allowlist đang đổi.8/8 pin UI chỉ đọc khớp,2file editable
đang đổi; chưa có báo cáo/receipt AG nên chưa tích hợp hoặc build bản dở.
Đã lưu approval bound manifest và snapshot quan sát; không repin hồ sơ cũ.
Chưa đọc nội dung public config hoặc dùng1get_project đã duyệt; theo thứ tự
gói, làm sau UI review.0DEV/Auth/Storage/SQL/fixture/device/build trong lát này.
Tool build có sẵn, AVD config không đổi; không coi đó là build/runtime PASS.
Không đổi backend gate hoặc source defaults; không replayR1/D2.18case Android
vẫn NOT_RUN;1740PASS cũ không phải test UI mới. Không cần owner duyệt C1 lại.
Sau AG receipt: review/hash/regression, nối1Page argument, required checks,
public config +1scoped project rồi1offline build/inspect exact SHA theo gói.
M3 chưa accepted;15/12 còn phụ thuộc QA thật. Xem
m3/PROGRESS_M3_C1_PREPARATION_CHECKPOINT_20261211.txt.

--- Checkpoint trước C1 preparation approval (giữ nguyên) ---

M3 — Chuyển từ C0 đóng sang C1 smoke có phạm vi — 10/12/2026.

Đích owner chọn: Pixel_7 hiện có/x86_64/API36, mới kiểm local config, chưa chạy.
Đã làm guard HTTP120/process+cleanup, known M2 A/B binding, SDK RPC no-retry và
đường logout Profile. Native/P2/journal/M4/domain/RLS giữ nguyên;0live calls.
Đi tiếp trong phạm vi cần duyệt riêng: đọc2field public configC:/dev/noura/config/
dev.json (không secret/PAT/service_role/userJWT),1get_project noura-dev qua scoped,
review UIcopy rồi build C1 smoke mới với opt-ins riêng, UUID A/B metadata. Không
cài/chạy, Auth/SQL/Storage/fixture hay mở gate backend trong gói chuẩn bị này.
Không xin private key hoặc nâng quyền; không replayR1/D2. Nếu tool/config/pins
không khớp thì dừng, không tự đổi project/token/device hoặc lặp discovery.
Sau C1 có SHA/cert mới mới chuẩn bị approval thật cho SDKruntime enable/closure,
M2idle/Auth A/B và device+synthetic fixture. Không dùng apply_migration để lách
quyền DML/runtime. Phiên QA giới hạn, giữ journal/data và5app/isolate startsmax
nếu được duyệt; không HotRestart để reset budget. Toàn bộ18case vẫn NOT_RUN.
Fixture mới đề xuất29/11–05/12 tránh W1 06–19/12/tombstones,2metrics/2ảnh golden,
quota01/12,unknown02/12,race03/12,negative/delete04/12;freshcontext conflictSTOP,
không tự chọn ngày khác/restore/xóa dữ liệu cũ. Retention chờ owner, không ghi.
Ưu tiên main-flow smoke thật trước; helper negative/fault hiện chưa có interface
trên device nên full acceptance chưa startable. Chỉ thêm invocation/fix nhỏ khi
bằng chứng SDK thật yêu cầu; không xây framework trước. Nếu đổi source/flags,
APK mới cần kiểm lại tất cả acceptance trên cùng exact SHA; không kế thừa PASS.
C1 UIcopy do Antigravity qua owner, Codex review rồi mới wire một Page argument.
Root format . có limitation generated Windows path đã ghi trước, không sửa OS;
current source358PASS. Chưa Android acceptance hoặc cam kết chắc15/12.

--- Kế hoạch trước QA admission offline (giữ nguyên) ---

M3 — Đã có APK C0 đóng; chưa live QA — 10/12/2026.

C0 version5002/x86_64 được ký debug và kiểm packaging đạt. Tất cả compile/native
opt-ins vẫn false; public config và device chưa bound. Không chuyển packaging
PASS thành Auth/Storage/Android acceptance. APK SHA trong báo cáo build mới.
Cần trước live: chốt public DEV config, ABI/device đích và runtime candidate
flags/request/fixture/retention/activation-closure; mọi thay flags/config/source
phải build APK mới và nghiệm thu cùng exact SHA. Không dùng lại claim R1/D2.
Chưa có quyền Auth/Storage/fixture/device/activation ở lượt build này, không xin
key hay tự mở gate. Giữ M2/data/session hiện tại. UI/domain/M4/P2 không sửa.
Native compile đã có bằng chứng, nhưng picker/codec/lưu/restart/quyền A/B/anon/
pending/TTL/delete absence vẫn cần exact APK chạy thật theo gói được duyệt riêng.
Format source đạt355file; root format . có OS path issue trong generated build,
đã ghi FAIL riêng, không nới kiểm tra. Không thêm công cụ/hạ tầng xử lý việc này.
M3 PARTIAL, mục tiêu15/12 còn phụ thuộc QA API/Android, không hứa từ packaging.

--- Kế hoạch trước build APK (giữ nguyên) ---

M3 — Sau wiring offline, chờ gói QA thực tế được bound — 10/12/2026.

Đã làm G1-G4 source wiring mặc định đóng và phần G6 SDK negative/fault helpers;
79focused/1727fullPASS,25SKIP. Không có APK hoặc native compile/runtime proof.
Không build APK/cài/chạy thiết bị trong duyệt hiện tại. Backend SDK gate vẫn
false, legacy false; không R1/D2 replay hoặc thay đổi SQL/Storage/user data.
Tiếp theo chỉ sau review/phạm vi riêng: bound build flags/ABI/config và exact
APK SHA/cert; kiểm Gradle/native trên đúng candidate; chốt request/fixture và
retention, owner A/B, ngày/range/revision, end-of-QA closure. Giữ resource hold.
Không nhầm source policy có khả năng opt-in với quyền activation đã cấp.
Probe có1request/call, nhưng cả phiên Auth/profile/restart và quota/race probes
chưa có tổng budget. Fault helper hiện synthetic-only; live lane phải dùng
boundary/network interruption được review trên cùng exact APK. Không thêm UI
QA hay launcher nhằm lách exact-target guard. Chưa live start/AC accepted.
UI copy local vẫn phản ánh trạng thái đóng; trước candidate bật phải đối chiếu
với Antigravity để phân biệt local preview không save và server confirmation.
M4 projection/P2/journal cũ tái sử dụng; thiếu mốc phải explicit incomplete.
Mục tiêu core15/12 còn phụ thuộc API/device/end-to-end; không hứa từ test offline.

--- Kế hoạch trước wiring (giữ nguyên) ---

M3 — Gói candidate/QA chờ review, không xin start live — 10/12/2026.

Đã harden closed candidate để không Auth startup, minSdk28/cleartextfalse;
đã chuẩn bị inspector packaging và ma trận18case/retention, không framework.
Đề xuất bước kế tiếp: hoàn thiện candidate-only read/write/native policy,
Progress landing/Auth background budget và bounded backend/fault probes,
mọi opt-in mặc địnhfalse; giữ P2/journal/domain/projection hiện có.
Không flip canCommit: local prep không trực tiếp save, submission có gate riêng.
Giữ legacy backendfalse. Activation SDKgate là bước vận hành riêng qua quyền
đúng, không lách DatabaseReadOnly bằng DDL hay nâng scope. Chưa thực thi.
Build/debug APK chỉ sau khi owner hết resource hold và approve cap theo lệnh;
không sửa heap file/system, tải tool, dùng listener target trái isolationguard.
Chưa có APK/SHA nên chưa startQA. Mọi live Auth/Storage/fixture/device cần gói
bound/phạm vi riêng sau review. Giữ dữ liệu cũ, không replay R1/D2 hoặc claims.
Chỉ dùng cùng exact finalAPK cho nghiệm thu;18cases hiện đềuNOT_RUN, core15/12
vẫn còn rủi ro đến khi QA thật đạt. Xem gói ANDROID_CANDIDATE_QA_20261210.

--- Kế hoạch trước candidate/QA offline (giữ nguyên) ---

M3 — sau R1 disabled schema, chuyển về luồng sản phẩm — 10/12/2026.

R1 hoàn tất với 6 requests/1 migration, postflight 19/19, mọi gate đóng.
Không chạy lại R1/D2, không apply lại delta hay tạo lại bucket. Giữ baseline
mới gồm SDK tables/4 RPC/2 trigger; stage0 trước D2 hoặc trước R1 đã lỗi thời.
Ba đầu ra tiếp theo (đề xuất, chưa phải quyền live):
1. Rà candidate-only gate/read/write/canCommit wiring offline, giữ app thường
   mặc định đóng. Không đổi const/gate hay bật runtime trong receipt này.
2. Chuẩn bị exact Android candidate build/QA scope, giữ app/session/data cũ,
   không secret trong APK, tôn trọng giới hạn tài nguyên phiên edit.
3. Gói kiểm JWT/Storage API và cùng exact APK: A/B/anon, phase/metrics/delta,
   JPEG preview/confirm/cancel, upload/reopen/two-photo compare/delete,
   restart/network/session/pending/lost ACK/late writer và RAM TTL.
   Phải chốt dữ liệu giữ lại/cleanup; không hoàn tất pending writer chưa rõ.
Chưa có quyền activation/Auth/fixture/object/device ở gói R1; không tự chạy.
Không thêm deployment framework/VM/relay/worker cho core. M3 PARTIAL,
15/12 còn phụ thuộc kiểm API/native thật; không hứa đạt từ SQL/catalog.
Xem m3/PROGRESS_M3_FREE_DEV_R1_LIVE_REPORT_20261210.txt.

--- Kế hoạch trước khi chạy R1 (giữ nguyên) ---

M3 — Free DEV R1 chờ owner start, cùng quyền migration đã cấp — 10/12/2026.

Lượt cũ2reads/0DDL đã đóng vì guard nhầm observer và hết freshness, không
replay. R1 giữ migration SQL và15pins cũ; đọc project/catalog/observer-executor
trước apply cùng payload, postflight và project: normal/max6requests. Metadata
readonly không phải quyền executor, không nâng scope/đọc key/SET ROLE. Nếu
apply lỗi/unknown thì dùng slotpostflight đọc catalog và dừng, không thêmcall.
Cần start mới với M2 idle đến hếtpostflight; không xin lại chính sách/SQLscope.
UI Antigravity đã review copy-only, controller wording theo phạm vi mới,54test
PASS; layout/logic/privacy/session/P2/DUI-F1 giữ nguyên. Tiếp nhận gói UI xong.
Sau disabled schema thực sự đạt mới chuẩn bị activation/Auth/fixture/object/
exact APK QA riêng. Chưa thực hiện các bước đó; gate đóng và D2khôngreplay.
Không Linux/host/trial/key/device mới.15/12 vẫn có rủi ro do backend chưaapply.
Xem m3/PROGRESS_M3_FREE_DEV_DISABLED_DEPLOY_R1_MANIFEST_20261210.json.

--- Kế hoạch trước read-only preflight (giữ nguyên) ---

M3 — Gói disabled DEV Free chờ duyệt riêng — 10/12/2026; PARTIAL.

Đã review/sửa admission và guard schema USAGE;25 synthetic PG checks đạt.
Gói scoped MCP normal5/max6call, tối đa1migration delta mới, runtimes false;
không cần credential prompt. Pre/post metadata SQL đã kiểm local READ ONLY,
row_security=off; source/ACL/role/count fingerprints bound trong manifest mới.
Bước tiếp theo khi owner duyệt và M2 idle: kiểm pins, project khỏe/fresh và
post-D2 catalog; lệch/missing privilege thì dừng trước DDL, không nâng quyền.
Apply đúng delta mới một lần; ambiguous dừng/giữ claim, chỉ đọc postflight;
không replay D2/apply bundle/bucket create/repair history. Scope không gồm
activation/Auth/fixture/object/Storage HTTP/Android/device. Các bước đó cần
gói kiểm thực tế riêng sau disabled schema được chứng minh. Không tạo host.
Trong khi chờ: nhận/re-review UI copy Antigravity độc lập, giữ P2/SDK/journal/
M4 hiện có; không rewrite ảnh/phase/metrics hoặc mở rộng tooling. Chưa có
exact APK hay Android acceptance;15/12 risk vẫn có. H1/D2 history giữ nguyên.
Xem m3/PROGRESS_M3_FREE_DEV_DISABLED_DEPLOY_MANIFEST_20261210.json.

--- Kế hoạch trước review delta Free (giữ nguyên lịch sử) ---

M3 — Kế hoạch hiện hành: Supabase Free core — 10/12/2026; PARTIAL.

Owner đã cho tiếp tục offline, ngân sách hạ tầng mới 0đ. Không tiếp tục VM,
Edge relay, Python normalizer hoặc worker riêng cho core; H1/D2 lưu lịch sử.
Đã làm: post-D2 delta SQL proposal/4 metadata RPC/operation RLS/immutable
publish fence, direct user-session SDK và SQLite recovery, exact-JPEG native
picker/preview, provider candidate giữ đóng; local PG/SDK tests đã có.
Tiếp theo, theo thứ tự:
1. Chốt source/test/review offline hiện hành và ràng buộc xóa công bố. Không
   thêm framework, host, queue hoặc sửa bộ H1/D2/pins/receipt lịch sử.
2. Chuẩn bị gói delta DEV riêng để owner duyệt: fresh post-D2 read-only
   baseline, actual Storage operation helper, quyền trigger storage.objects,
   private/versioning disabled/5MiB JPEG, 4RPC, runtime mới vẫn false.
   Không coi approval offline hay D2 cũ là quyền thực thi delta mới.
3. Kiểm Storage API bằng A/B/anon và fixture/object được duyệt riêng; kiểm
   one-shot upload, pending remove SELECT không download/list/sign, upsert/
   copy/move/tus/S3 denied, loss ACK/restart/late upload. SQL fixture không
   thay cho phép thử này. Không nhả slot khi writer chưa được xác minh.
4. Exact Android candidate QA riêng: native decoder/orientation/metadata,
   phase/metrics/reopen/compare/delete/M4, owner switch/mất mạng/TTL RAM.
   Hiện chưa APK/SHA/install/device hoặc activation; mặc định gates đóng.
Không Linux local/VM/container/emulator hoặc thay app khi owner edit. Không
credentials thật/DEV/Auth/SQL/Storage/gate trong lượt offline hiện tại.
AC-P3 hiện dùng SDK user session, không signed URL; cửa sổ RAM60s là local
viewer budget, không phải server grant TTL. Chưa nghiệm thu Android/M3.

--- Kế hoạch lịch sử trước quyết định Free (không còn là hướng core) ---

M3 — PAUSED BY OWNER — 10/12/2026; PARTIAL.

Dừng ở source candidate/host options, chờ owner làm rõ. Host chưa chọn, chưa
provision; lựa chọn QA RAM-only có người trực đã chốt, không hỏi lại. Không
Linux local/VM/container/emulator/build nặng khi owner đang edit. Capsule vẫn
UNVERIFIED runtime. Khi được tiếp tục: chốt môi trường/điều kiện miễn phí,
kiểm capsule trên đúng host, gói disabled-deploy delta post-D2, rồi policy
activation scoped/exactAPK QA riêng. Chuẩn bị bootstrap/Gradle candidate đã
có source và15 focused tests/analyze đạt, compile/full mandatory checks còn
chờ tài nguyên. Không mượn bằng chứng H1 cho source mới, không replay D2.
Xem m3/PROGRESS_M3_REMOTE_HOST_NEXT_20261210.txt.

--- Kế hoạch trước owner pause ---

M3 H1 — chuyển từ thiết kế sang tích hợp offline — 10/12/2026; PARTIAL.

Đã thực hiện phần độc lập Linux theo duyệt: TLS/10gateway+3worker API, addon
quyền tối thiểu, shared admission, nguồn job cũ/lô xóa hữu hạn, Node entry và
Edge relay sáu route giữ verify_jwt=true. Không xây queue/framework mới.
Code/test và capsule Linux mới đã có; Linux runtime theo yêu cầu owner vẫn chờ.
Tiếp theo cần kiểm Linux decoder/OS/proxy và Edge thật trong scope được duyệt,
chốt host/vendor/region/budget/endpoint/CA rồi gói disabled-deploy nhỏ riêng.
Chưa có quyền provision/deploy/DEV/Auth/SQL/Storage/device hoặc mở gate. D2
đã tiêu thụ, không replay, không apply lại bundle/tạo lại bucket. Activation và
same exact APK QA là scope riêng sau kiểm disabled: reopen/compare/A-B-anon/
TTL/pending/absence/network/session, không nghiệm thu từ offline/Web build.
Quyết định/schema giữ nguyên; private helper grant delta cần review trước DEV.
Xem m3/PROGRESS_M3_HOST_H1_CONTRACT_20261210.txt; các phần cũ không làm lại.

--- Checkpoint trước H1 worker/relay ---

M3 H1 — connector TLS/role checkpoint local — 10/12/2026; PARTIAL.

21localPG/TLS checks PASS,exact10gateway/3worker split. Addon giữfalse/NOLOGIN;
6existing INVOKER wrappers cần exacthelper EXECUTE+schemaUSAGE cho gateway,
khôngtable/unfencedclaim/grantbroad hoặc đổiSECDEF. D2khôngreplay;oldpins nguyên.
Chưa finalH1review/mandatorychecks. Tiếp ngay workerfinitebatch/entry/relay6routes
offline theo owner;Linuxexecution chờ,0DEV/key/host/device/gate. Xem
m3/PROGRESS_M3_HOST_H1_TLS_ROLE_CHECKPOINT_20261210.txt.

--- Checkpoint trước H1 local build ---

M3 — chuẩn bị host/OS/DBTLS để duyệt — 10/12/2026; PARTIAL.

Hướng Linux VM đã chọn vì owner chưa có host;chi tiết vendor/region/budget chưa
chốt. Gói H0design đủ review,không run. Đề xuất H1offline nhỏ:TLS pg connector/
entrypoint/Edge relay,targetOS capsule mới,exact10/3 API roles/helper/bridge,
shared DBadmission và bounded job source từ erasurejobs hiện có. Dùng RAM-only
bounded DEV session;không queue/framework/secretmanager mới hoặc autoschedule.
Giữ P2fixed/SDK/journal/UI/SQL lịch sử,không repin hay replay D2. Sau artifact/
lock/SQL/hostbinding và localproof mới đóng H2disabled-deploy manifest với caps/
pre-postflight/ownergrant riêng. H3activation/Auth/objects/exactAndroidQA riêng.
Không role broad,postgres login,verify_jwt=false,TLSbypass hoặc gateopen để kịp.
0DEV/key/install ở checkpoint này;chưa APK/SHA/AC.10/12 unmet,core15/12 risk.
Xem m3/PROGRESS_M3_PHOTO_HOST_REVIEW_PACKAGE_20261210.json và DEPLOYMENT_PLAN.

--- Checkpoint trước host design ---

M3 — checkpoint local service/P2 trước Android runtime — 10/12/2026; PARTIAL.

Không làm lại D2. Hai P2 đã fix với regression fail-before/pass-after;334Node,
24local PG,1674FlutterPASS+25SKIP và mandatory checks đạt trên source cuối.
Tái dùng host/SDK/journal/picker/provider/UI/read projection đã có; không dựng
framework hay schema public. Prepared Android bindings fixedorigin/cùng SDK,
nhưng vẫn gate đóng và chưa mounted UI APK. Cần chốt realhost/OS/routing, TLS
DB connector authority/shared ingress-admission/job source/provider proof;
chuẩn bị gói post-D2 nhỏ trước deploy/secret/runtime activation được phép.
Sau đó isolated UI debug entry/package/config,exact source/APK SHA và scope
Auth A/B/anon/fixture/object/device riêng. QA cùng APK:phase biên,metric edit/
reopen/delta,ảnh dated pair/restart,A/B/anon/TTL,pending/network/session và
worker absence. Review nhận saved owner/range/revision,null khi thiếu mốc.
Không tự mở gate,Auth,DEV,apply SQL,tạo bucket/fixture/object,install/run thiết
bị hoặc tiêu lại quyền D2.10/12 HIGH RISK;deadline core15/12 không đổi.
Xem m3/PROGRESS_M3_ANDROID_CANDIDATE_PREPARATION_20261210.json và service report.

--- Checkpoint trước service/P2 local ---

M3 D2 — checkpoint sau triển khai hạ tầng, ngày 10/12/2026; M3 PARTIAL.

D2 đã đóng với D2_INFRASTRUCTURE_VERIFIED_DISABLED, 14 caller requests,
6 SQL/27 functions, bucket private rỗng; postflight31 + signoff3 đạt. Không làm
lại deployment đã xong, replay run hoặc repin nguồn cũ; mọi gate vẫn FALSE.
Bước sản phẩm tiếp theo: tái dùng SDK/journal/host/UI hiện có, hoàn thiện real
photo gateway/worker/normalizer và gói tích hợp nhỏ. Ưu tiên Android: phase,
metrics ghi/sửa, ảnh riêng tư và so sánh hai mốc, đầu ra Progress Review.
Kiểm tra offline trước khi xin thêm quyền thực thi; chưa có quyền mới Auth,
fixture/object, mở gate hay cài/chạy thiết bị. Live tiếp theo cần baseline/scope
mới cụ thể, không thêm framework điều phối. Nghiệm thu phải có exact APK,
lưu/mở lại/compare đúng, A xem ảnh A, B/anon bị từ chối, TTL/xóa/absence theo
hợp đồng. Chưa có bằng chứng đó;10/12 HIGH RISK, core15/12 không đổi.
Xem m3/PROGRESS_M3_DEV_D2_LIVE_REPORT_20261210.txt.

--- Checkpoint trước D2 live ---

M3 D2 console/postflight — checkpoint offline ngày 10/12/2026; M3 PARTIAL.

Gói vận hành cụ thể REVIEW READY:14slot giữ nguyên,92Python+7Node PASS,
Flutter1659PASS+25SKIP/format/analyze/WebPASS.86source entries/609fixed inputs;
1376oldinputs/pins/claim/receipt bất biến. Node REPL giữ controller metadata,
provider keys chỉ private child;config full equality RAM-only,không hash secret.
Bước kế tiếp: chủ dự án review packet/runbook và giới hạn; chưa tạo owner grant
hoặc xin key. Chỉ sau duyệt start riêng mới UUID/grant mới,check source/binaries,
M2idle/freshpreflight,console input kín và14calls. Postflight3manual catalog
checks trong cùng budget; unknown khôngPASS. Không replay/drop/repair/tăng quyền.
Gate giữ đóng; chưa DEV/Auth/SQL/Storage/device. Còn host/provider/worker/codec/
actualdeployment/exactAPK QA;10/12 HIGH RISK,15/12 coredeadline giữ nguyên.
Xem m3/PROGRESS_M3_DEV_D2_OPERATING_REPORT_20261210.txt.

--- Checkpoint trước console vận hành D2 ---

M3 D2 channel — checkpoint offline ngày 10/12/2026; M3 PARTIAL.

Binding input/claim/recorder đã nối đúng14slot và bounded author review;
61test PASS gồm2Windows child/pipe với fixtures; Flutter1659PASS+25SKIP,
format/analyze/WebPASS.1367oldinputs,51pins D2 và bằng chứng lịch sử bất biến.
Bước vận hành nhỏ kế tiếp: gắn packet mới với admission của console host hiện
có và owner grant riêng trước input; giữ raw-output/RAM-DPAPI policy, không
thêm coordinator/retry. Exactpostflight catalog/ACL/history/namespace phải
manual review trong14slot; không suy PASS từ recorder hoặc provider success.
Chưa start/key thật/DEV/Auth/SQL/Storage/device; gate giữ đóng. Sau gói vận
hành được review/duyệt riêng mới tiến tới deploy và exactAPK QA được phép.
Còn realhost/provider/worker/codec;10/12 HIGH RISK,15/12 coredeadline không đổi.
Xem m3/PROGRESS_M3_DEV_D2_CHANNEL_REPORT_20261210.txt.

--- Checkpoint trước nối kênh D2 ---

M3 D2 — gói backend offline để review ngày 10/12/2026; M3 PARTIAL.

Đã có compiler 6 SQL/27function, audit RLS visibility và HTTPS binding nhỏ;
25offline tests PASS; format/analyze/full1659PASS+25SKIP/WebPASS. Đề xuất mới
14caller slots, không replay D1; giữ pins/bằng chứng và mọi gate đóng.
Bước nhỏ kế tiếp: nối và review admission/claim/durable recorder/input sẵn có
cho đúng packet D2, không bypass Wire cũ hay thêm framework. Chưa xin key/
start vì NOT LIVE-START READY; guard DB/quyền executor chưa chứng minh.
Sau chuẩn bị và duyệt riêng mới kiểm fresh DEV/apply theo scope; ưu tiên đưa
host/SDK/UI đã có lên app và QA APK cụ thể, không suy nghiệm thu từ offline.
Không quyền DEV/Auth/SQL/Storage/device mới.10/12 HIGH RISK;15/12 giữ nguyên.
Xem m3/PROGRESS_M3_DEV_D2_PREPARATION_REPORT_20261210.txt +manifest/runbook.

--- Checkpoint trước gói D2 offline ---

M3 UI xóa ảnh — checkpoint tích hợp ngày 10/12/2026; M3 PARTIAL.

DUI-F1 bounded fix review PASS,46test gồm5regression nguyên bản. Mount Page qua
provider cũ,gatesFALSE.3app tests mới/49focused/full1659PASS+25SKIP,format340/
analyze0/WebPASS;580finalinputs. Giữ rawbefore/Page delta,oldpins/receipt bất biến.
Dashboard chỉ đọc đang chạy tại http://127.0.0.1:8767/.
Bước tiếp: giữ UI đãintegrate/backend đãtest; hoàn thiện realhost/admission/
authority/worker và package mới trước key/live, rồi exact Android QA được phép.
Không replay D1 cũ/mở gate tự động.0DEV/Auth/SQL/Storage/device ở checkpoint này.
10/12 vẫn HIGH RISK,15/12 coredeadline giữ nguyên.
Xem m3/PROGRESS_M3_PHOTO_DELETION_APP_INTEGRATION_REPORT_20261210.txt.

--- Checkpoint trước mount UI xóa ảnh ---

M3 media host — checkpoint ngày 10/12/2026; offline PASS, M3 PARTIAL.

Đã thêm factory host ghép 6 route hiện có, admission chung cho đọc/cấp quyền và
upload/xóa/status. Permit đọc/cấp quyền giữ tới khi response xong/hủy; HWM0,
budget15s và read-budget còn lại, không gia hạn TTL. Auth đọc/grant vẫn2lần,
không thêm request thứ3. Default host gate đóng, không listener/deploy/SQL mới.
25test mới +271cũ =296Node PASS. Format339/0changed,analyze0,full1656PASS/
25SKIP/0FAIL,WebPASS trên579input cố định. Không PG/APK/device rerun.
Owner đã relay DUI-F1;2UIeditable được Antigravity đổi trước validation,51pins
read-only giữ nguyên.5regression DUI-F1 qua trong full; chưa reviewreceiptfix/
mountUI ở lát backend này. Giữ nguyên bằng chứng FAIL trước, không repin lịch sử.
1335input khác giữ nguyên.0DEV/Auth/key/SQL/Storage/fixture/object/device/ADB,
gateDart/native/host FALSE; không Git mutation. Còn distributedadmission/ingress,
realhost/targetOSnormalizer/providerauthority/worker/deploy và AndroidQA thật.
M3/AC-P/S chưaaccepted,10/12 HIGH RISK;15/12 coredeadline không đổi.
Xem m3/PROGRESS_M3_MEDIA_HOST_REPORT_20261210.txt +RESULTS/receipt.

Bước tiếp: review gói UI fix khi bàn giao, giữ backend composition đãtest; hoàn
thiện authority/host thực tế và package mới trước keys/live. Không replay D1 cũ.

--- Checkpoint trước media host ---

M3 UI xóa ảnh — review ngày 10/12/2026; CHANGES_REQUIRED, M3 PARTIAL.

Đã nhận bàn giao: 4 output, 47 source pins và 25 log khớp SHA-256. Codex chạy
lại bộ widget/controller/app: 38 PASS. Lỗi popup cũ đã được sửa bằng MenuAnchor.
Review bổ sung phát hiện DUI-F1/P2: callback xác nhận của ảnh A có thể gửi xóa
ảnh B vừa chọn; callback cũ vẫn chạy sau unmount hoặc ở phiên thay thế. SDK kiểm
đúng chủ/phiên hiện tại nhưng không biết nội dung xác nhận cũ của UI.
Đã thêm 5 regression chỉ đọc; cả 5 FAIL đúng finding. Full trên 577 input cố định:
1648 PASS / 25 SKIP / 5 FAIL, chỉ 5 regression mới; format339/0changed, analyze0.
Chưa mount UI. Task sửa nhỏ đã sẵn cho owner relay, 53 pins / 51 read-only;
chưa giao hay nhận fix. Không sửa UI/widget test/SDK/Page/SQL/pins/receipt cũ.
1329 input cũ giữ nguyên; gate Dart/native FALSE, không DEV/Auth/key/SQL/Storage/
object/device/ADB hay Git mutation. Backend271Node PASS là checkpoint trước,
không chạy lại ở lát review này. Còn sửa/review/mount UI, real host/admission/
provider authority/deploy và exact Android QA. M3/AC-P/S chưa accepted;
mục tiêu10/12 HIGH RISK, hạn app15/12 không đổi.
Xem m3/CODEX_PROGRESS_PHOTO_DELETION_UI_REVIEW_20261210.txt và
m3/ANTIGRAVITY_PROGRESS_PHOTO_DELETION_UI_FIX_TASK_20261210.txt.

Bước tiếp theo: owner chuyển task fix DUI-F1 cho Antigravity; Codex review fix
và mount khi đạt. Không replay run cũ hoặc mở ô key trước gói/điều kiện hợp lệ.

--- Checkpoint trước review UI xóa ảnh ---

M3 backend write composition — checkpoint10/12/2026; M3 PARTIAL.

Đã ghép4SDK route upload/reconcile/delete/delete-status bằng core/ports hiện có;
upload dùng fencedclaim,Storage2xx→ACK→publish,delete chỉtombstone/actorstatus,
khôngexposeworker. Mandatoryhostadmission,khôngdefaultchoqua;chưa deploy.
25test mới/271Node combined PASS,backendsource cốđịnh. Chỉ2sourcebackend mới,
1317input cũ+47pins UI+522external/214reference/341original giữnguyên.
Ownerđã chuyển taskUIxóa choAntigravity. Trongvalidation,2UI Dartfile đổi:
format338/0changed PASS,analyze2lỗi lúcchạy;full1647PASS/25SKIP/1FAIL tại test
ownedpopup UI đang làm;WebPASS. Giữfailure/log,khôngnhậnglobalfinalUI PASS,
khôngsửaUIhayghépkếtquảcheckpointcũ. Chưa nhận/review/mount UIxóa bàn giao.
KhôngrerunSQL/PG/APK/device;0DEV/Auth/key/hostedSQL/Storage/object/ADB,
gateDart/native FALSE,khôngGitmutation. Còn realadmission/targetOSnormalizer/
host/read-grant/providerauthority/worker/deploy vàexactAndroidQA save/reopen/
compare/A-B-anon/TTL/xóa/absence. KhôngclaimSLA24h;10/12 HIGH RISK.
Xem m3/PROGRESS_M3_PHOTO_WRITE_SERVER_REPORT_20261210.txt +RESULTS/receipt.

Bước tiếp: nhận/review UI hoàn tất; giữ backend integration đãtest, hoàn thiện
realhost/authority cầnthiết và gói deploy mới trước key. Chưa có quyền live mới.

--- Checkpoint trước fenced write server ---

M3 app integration — checkpoint10/12/2026; M3 PARTIAL.

Đã nối delete/pending controller+provider vào Page và mount confirmation UI đã
review (17test PASS). Pending inspection explicit/local, không IO tự động; ảnh
pending bị thu hồi khỏi viewer/Review mà giữ metric/phase draft và comparison.
Late callback/session/form không mở lại ảnh hay ghi đè state mới; SDK vẫn giữ
command bền vững, chỉ verified DELETED mới retire. Gate Dart/native FALSE.
18controller+3app test mới, focused88PASS. Full đầu1630PASS/25SKIP/1FAIL ở fixture
HTTP200ms cũ, giữ nguyên failure. Full chạy lại concurrency2:1631PASS/25SKIP/0FAIL
trên cùng572source/config; không sửa test/timeout để PASS. Format336/0changed,
analyze0,WebPASS (warningfont cũ),246NodePASS. Không chạy lại53localPG cũ.
4source cũ chuyển baseline có rawbackup+SHA;4Dart mới;1301input cũ khác giữ nguyên.
47pins MỚI và task deletion UI sẵn cho chủ dự án chuyển Antigravity, CHƯA giao/
nhận/mount widget xóa. Confirmation widget/test/report/receipt+10logs giữ nguyên.
0DEV/Auth/key/hostedSQL/Storage/object/device/ADB; không Git stage/commit/push.
Còn UIxóa/host/provider authority/deploy và exactAPK+AndroidQA thật: lưu/mở lại,
so sánh/A-B-anon/TTL/xóa/absence. M3/AC-P/S chưaaccepted,10/12 HIGH RISK.
Xem m3/PROGRESS_M3_DELETE_APP_BINDING_REPORT_20261210.txt +RESULTS/receipt.

Bước tiếp: chủ dự án chuyển task UI xóa; Codex review/mount khi nhận, hoàn thiện
provider/host/deploy package cần thiết trước key. Không mở gate/replay run cũ.

--- Checkpoint trước delete app binding ---

M3 SDK xóa ảnh/pending — checkpoint10/12/2026; M3 PARTIAL.

Đã có typed deletion SDK, gateway/native transport và runtime chưa mount; journal
SQLite riêng5field, commit trước1request. TombstoneACK giữpending; chỉ DELETED
expected+2/proofđúng chủ/ảnh/command/version mới CASretire. Reopen/newsameowner
scope đốisoát bằngcommandcũ; null/timeout/lost/expired không clear/rekey/resend.
Facade status chỉ gọi actor-checked lookup SQL MỚI, không lộ worker/read Storage.
50test Dart mới PASS, full1610PASS/25SKIP/0FAIL,246Node PASS,53localPG PASS
(39erasure cũ+14lookup mới). Format332/0changed,analyze0,WebPASS (warning cũ).
568source/config cố định suốt validation;1284input cũ/UI/SQL/pins/receipt giữ nguyên.
Chỉ15source mới; không sửaapp/provider/UI/native haydeps, khôngGitmutation.
0DEV/Auth/key/hostedSQL/Storage/object/device/ADB, gateDart/native vẫn FALSE.
Facade/SQLchưa deploy, runtimechưa mountUI; chưaphysicalabsence/nativeacceptance.
Còn deleteUI/controller+image invalidation,confirmationUI,host/provider authority/
deploy và AndroidAPK QA thật. Crash-before-request/nullstatus giữpending cần
review disposition, không hứaSLA24h. M3/AC-P/S chưaaccepted;10/12 HIGH RISK.
Xem m3/PROGRESS_M3_PHOTO_DELETE_SDK_REPORT_20261210.txt +RESULTS/receipt.

Bước offline kế tiếp: Codex bind delete/pending vào controller, xóa local image
selection khi tombstone mà không bỏ metric draft, chuẩn bị task UI owner chuyển
Antigravity; review/mount confirmationUI theo report cũ. Hoàn tất host/authority
và gói backend nhỏ trước khi cần key; không mở gate/replay consumed run để thử.
Chưa có quyền DEV/Auth/SQL/Storage/device mới từ checkpoint này.

--- Checkpoint trước photo deletion SDK offline ---

M3 UI ảnh — checkpoint đầu10/12/2026; M3 PARTIAL.

Đã nhận/review UI photo entry Antigravity:42pins+output/receipt+13log hash khớp;
Codex chạy lại38test PASS. Đã mount section qua provider hiện có vào ProgressPage,
gate đóng.3test app mới PASS:0SDK/native khi đóng, rebindA→B/cùngowner phiên mới
thu hồi preview, không tự submit/reconcile.4output Antigravity giữ nguyên.
FullFlutter1560PASS/25SKIP/0FAIL trên549source cố định; sau đó chỉ dọn1import thừa
trong TEST mới, không đổi app/test logic. Final format322/0changed, analyze0,
3test app PASS; Webbuild PASS với warning CupertinoIcons cũ. Lượt full cũ concurrent
1556PASS/25SKIP/1FAIL vẫn giữ FAILED trong receipt backend, không ghép kết quả.
Source cũ chỉ Page chuyển baseline(+4dòng), backup/rawhash mới;41UIpins còn lại và
1262input cũ khác khớp. Không repin/sửa receipt/claim lịch sử, không Git mutation.
Backend xóa ảnh riêng đã seal offline220Node/39localPG; chưa xóa object thật.
0DEV/Auth/key/hostedSQL/Storage/object/device/ADB; cả gateDart/native FALSE.
Còn confirmationUI,client delete/pending,host/provider authority/SQLdelta được duyệt,
APKAndroid và lưu/mở lại/so sánh/A-B-anon/TTL/xóa thật.10/12 vẫn rủi ro cao;
chưa M3/AC-P/S accepted. Xem m3/PROGRESS_M3_PHOTO_ENTRY_APP_INTEGRATION_REPORT_20261210.txt.

Bước offline tiếp: review/mount confirmation theo báo cáo cũ và nối typed
client delete/pending vào SDK đã có; không mở gate để che phần host chưa sẵn sàng.
Sau đó chốt gói backend nhỏ với authority/deployment thật trước khi cần key.
Chưa có quyền DEV/Auth/SQL/Storage/device mới; không replay D1/claim đã tiêu thụ.

--- Checkpoint trước photo entry app integration ---

M3 xóa ảnh — checkpoint offline09/12/2026; M3 PARTIAL.

Đã có SQL/adapter candidate mới cho tombstone → chặn đọc/thu hồi grant →
writer fence → Storage DELETE một lần → xác minh vắng → deleted/quota/retention.
Upload cũ còn pending/legacy không được coi là đã dừng; timeout/HTTP400 chung/
NoSuchBucket/permission mask/versioning chưa xác minh không nhả quota.
220test Node PASS (40mới),39check PostgreSQL17 local PASS; Storage chỉ RAM.
0DEV/Auth/hostedSQL/Storage/object/device; gateDart/native/runtime vẫn đóng.
1263input cũ,42pins UI,522external/214reference/341original và2receipt gần nhất
khớp;5source backend/test mới, không sửa source cũ. Không stage/commit/push.
Format toàn repo exit1 ở test UI mới đang do Antigravity sửa; analyze exit0;
fullFlutter1556PASS/25SKIP/1FAIL tại test UI concurrent (submitting/pending).
UI source đã đổi giữa lượt chạy: không chứng nhận finalUI/globalPASS từ lượt này.
Webbuild PASS, cảnh báo CupertinoIcons cũ; không native/product photo acceptance.
Còn provider-authority port thật (không có default), host/SQLdelta mới được duyệt,
client delete/pending, UI review/mount, native luồng thật/exactAPK và privacy QA.
Chưa scheduled worker/overdue alert/purge, không tuyên bố SLA24h/erasure mọi bản sao.
Mục tiêu10/12 vẫn rủi ro cao. Xem m3/PROGRESS_M3_PHOTO_ERASURE_REPORT_20261209.txt.

Bước sản phẩm kế tiếp trong scope offline: review báo cáo UI owner chuyển theo
đúng hash; nối entry/confirmation và client delete/pending bằng SDK đã có.
Tích hợp host phải dùng fenced portsFor trước SQL grant delta. Chưa có quyền
mới DEV/Auth/SQL/Storage/device/gate; không replay D1 cũ hay yêu cầu key lúc này.

--- Checkpoint trước photo erasure offline ---

M3 native photo entry — offline checkpoint09/12/2026; M3 PARTIAL.

Đã có picker hệ thống Android, đọc1ảnh contentURI vào RAM, không quyền thư viện/
camera, không cache/file/takePersistable grant. Cả gateDart và native giữ FALSE.
Entry controller/provider nối SDK+journal hiện có; calendar tài khoản/ngày tường
minh, preview local<=1024, xác nhận trước lưu. Scope/ngày/phase/metricdraft mới
thắng callback ảnh cũ; không bỏ metric draft/reload tự động hay gửi lại ảnh.
27testDart mới PASS,21native-policy JVM PASS; full Flutter1546PASS/25SKIP/0FAIL,
format319/0changed, analyze0, WebPASS. Source577file cố định khớp sau run.
APK chẩn đoán .progressm3diag5001 compile+inspect từ bản sao riêng --offline PASS;
không INTERNET/media/camera grants. Chỉ native compile proof, Dartentry chẩn đoán
cũ; chưa phải productAPK/luồng picker thực tế. Không cài/chạy/ADB/device.
Chỉ1source cũ đổi: MainActivity đăng ký plugin gate đóng; rawbackup +transition
before/after đã giữ.1242input cũ khác +522external/214ref/341original giữ nguyên;
không sửa pins/receipt/claim lịch sử. Không stage/commit/push/reset/stash.
Task UI mới ready để owner chuyển: PHOTO_ENTRY_UI_TASK_20261209 +42pins readonly,
allowlist4file mới. Codex review/mount sau báo cáo, không trao quyền SDK/native/gate.
0DEV/Auth/key/SupabaseSQL/Storage/object; còn UI/host/codec/SQLdelta, gate/native
kiểm thực, unclaimed-job/delete/absence/retention/exactAPK.10/12 vẫn rủi ro cao.
Xem m3/PROGRESS_M3_NATIVE_PHOTO_ENTRY_REPORT_20261209.txt và RESULTS/receipt.

--- Checkpoint trước native photo entry ---

M3 photo SDK/journal — offline checkpoint09/12/2026; M3 PARTIAL.

Đã có Android SDK runtime chưa chọn mặc định: confirm -> SQLite metadata commit
->1binary HTTP; cùng ID khi mở lại/đối soát, không tự gửi lại ảnh. Journal6cột
không ảnh/filepath/token; PK/cross-connection admission, FULL sync, rollback theo
scope, retire đúng APPLIED/current context. Gate đóng trước DB/ID/SDK/HTTP.
51testDart mới PASS; có SQLite file thật/two-connection race và native Dart HTTP
->Node adapter liên thông (Auth/admission/usecase giả lập, không DEV/Storage).
Node180PASS (20adaptermới). Full Flutter1519PASS/25SKIP/0FAIL, format313/0changed,
analyze0, WebPASS; source541file cố định khớp sau run. Logs lỗi ban đầu giữ riêng.
14file code/test mới;1196input cũ và26pin readonly UI không đổi. Không sửa source
UI/SDK/SQL cũ, dependency, Android, route/provider; không stage/commit/push.
Candidate HTTP protocol/adapter chưa là quyền deploy; cần host admission/codec,
native picker/UI, xử lý job chưa có intent, delete/absence/retention và exactAPK.
0DEV/Auth/key/SupabaseSQL/Storage/device; app gate/providers vẫn đóng/null.
UI fix mới vẫn cần bounded re-review/mount; không suy nghiệm thu từ testgreen.
Mục tiêu10/12 còn rủi ro cao. Xem m3/PROGRESS_M3_PHOTO_SDK_JOURNAL_REPORT_20261209.txt
và RESULTS/receipt. Quy tắc nghiệp vụ đã duyệt giữ nguyên; không thêm policy mới.

--- Checkpoint trước photo SDK/journal ---

M3 backend photo save/recovery — offline checkpoint09/12/2026; PARTIAL.

Đã nối core lưu ảnh có xác nhận: verifier/decoder pin/reserve/CAS/durable claim/
immutable upload/readback/publish; thêm lookup service-only cho đối soát cùng ID.
Mất phản hồi giữ UNRESOLVED, không upload lại, xóa hay nhả slot. Recovery có thể
publish metadata; không gọi nó là endpoint chỉ đọc. Decoder chỉ RAM/pipe, không
key/ảnh gốc trong argv/file/log. SQL lookup mới NGOÀI D1, chưa được phép deploy.
Node160PASS (27mới), localPG21PASS: actual SQL+codec, Auth/Storage giả lập.
Full Flutter1468PASS/25SKIP/0FAIL, format302/0changed, analyze0, WebPASS. Baseline
lib/test cố định được đối chiếu trước/sau; có bản UI MỚI của Antigravity trong
run này. Review UI cũ11PASS/3FAIL giữ nguyên; receipt/fix mới chưa re-review/mount.
0DEV/Auth/key/applySQL/Storage/object/device; SQL chỉ trong PG local synthetic.
Còn HTTP host/admission/codec server, SDK photo transport+journal, native input,
delete/absence/retention và exact Android acceptance. Gate đóng;10/12 rủi ro cao.
Xem m3/PROGRESS_M3_PHOTO_UPLOAD_USE_CASE_REPORT_20261209.txt và RESULTS/receipt.

--- Checkpoint trước backend photo use case ---

M3 confirmation UI — review 09/12/2026: CHANGES_REQUIRED CUI-F1/P2.

18/18 pins và4hash đầu ra Antigravity khớp;10log tác giả đã đối chiếu.
Codex chạy chung11test gốc +3regression mới:11PASS/3FAIL/0SKIP; analyze0issues.
Lỗi tái hiện: đã lưu71 nhưng form72 chưa lưu vẫn hiện thông báo thành công cũ,
cả confirm/reconcile trong reload và nhập form mới sau khi lưu bình thường.
Không thấy ghi lần hai; đây là lỗi trình bày, chưa mount UI vào app.
Task FIX_TASK +FIX_SOURCE_PINS và3test readonly đã sẵn sàng chuyển thủ công.
1451PASS/25SKIP trước đó thuộc baseline Codex cố định, không bao gồm UI mới;
465ProgressPASS là lượt tác giả, Codex không chạy lại cả suite trong review này.
Giữ source/receipt/pins cũ, gate đóng;0DEV/Auth/key/SQL/Storage/device mới.
M3 PARTIAL, mục tiêu10/12 vẫn rủi ro cao. Xem
m3/CODEX_PROGRESS_CONFIRMATION_UI_REVIEW_20261209.txt.

--- Checkpoint trước review UI xác nhận ---

M3 media/app integration — checkpoint 09/12/2026; M3 PARTIAL.

Đã thêm SDK runtime ảnh Android (chưa bật), backend reservation/quota/CAS/intent
bền vững trước upload, immutable JPEG/readback và publish gắn intent. Page đã nối
binding cùng hai mốc ảnh/chỉ số/Review; không fetch/save tự động, form/mốc mới
thắng phản hồi ảnh cũ. Full source cố định1451PASS/25SKIP/0FAIL, format299/0changed,
analyze0, WebPASS; Node133PASS; localPG67checksPASS (Storage giả lập, không DEV).
Lượt integration khởi chạy trước khi chốt race fix có2fail đã dừng và giữ log;
không gộp focused thành fullPASS. Baseline cố định của lượt sau được kiểm hash.
Có1transition Page (2dòng thêm);1206source cũ còn lại +522external/214reference/
341runtime gốc giữ nguyên. Pins/claim/receipt lịch sử không sửa. UI Antigravity
đang authoring2file ngoài baselineCodex: chưa review, không thuộc PASS trên.
Task hiện hành CURRENT_TASK_20261209 +18pins thay baseline16cũ; allowlist giữ4file.
Owner duyệt riêng2thao tác chỉ đọc: metadata scoped mới +1GETbucket. Lượt mới
HTTP400/semantic404/NoSuchBucket,0Auth/SQL/Storage mutation,claim consumed/không
retry. Không phục dựng body cũ/đổ lỗi key. D1 chưa deploy; validator cần phân biệt
HTTP thật và semantic, không giảHTTP404/chấp nhận mọi400. SQL upload job mới ngoài
scope D1. Gate đóng; native input/upload/delete, hosted worker/API và exact APK
save/reopen/A-B-anon/TTL/delete còn thiếu. Mục tiêu10/12 vẫn rủi ro cao.
Xem m3/PROGRESS_M3_MEDIA_PRODUCT_REPORT_20261209.txt, RESULTS và READ_ONCE receipt.

--- Checkpoint trước media/app integration ---

M3 ưu tiên sản phẩm — checkpoint local — 09/12/2026.

M3 PARTIAL; mục tiêu10/12 rủi ro cao, deadline app15/12 giữ nguyên. Dừng mở rộng
launcher/controller ở checkpoint offline; D1v07 RETRY1 vẫn consumed/HTTP400,
chưa apply media SQL/tạo bucket. Không suy key sai hoặc bucket vắng từ HTTP400.
Đã thêm draft→SDK preview/xác nhận→pending bền vững và provider default-closed;
23test sản phẩm PASS, gồm SQLite file mở lại và lookup không execute lần hai.
Đã thêm nguồn saved-snapshot cho Review: ngày chính xác, missing=null, số nguyên
hundredths, photo IDs; không nhận M4/atomic liên miền. UI xác nhận chưa mount;
task Antigravity +16pins mới sẵn sàng chuyển thủ công, chưa được thực hiện.
Parser/adapter nhỏ tái dùng observer đã12test PASS; cùng response,0request thêm,
không nâng verdict rejection. Hai draft recorder/MCP vẫn dừng/chưa review.
Format295file/0changed, analyze0issues, full Flutter serial1428PASS/25SKIP/0FAIL.
Lượt full trước1404PASS/25SKIP/1FAIL vẫn giữ riêng; không sửa timeout/source pin.
Web build và kiểm bảo toàn cuối xem RESULTS của lát này. Không nghiệm thu Android.
0DEV/Auth/key/SQL/Storage/fixture/object, gate đóng; không reset/stash/stage/commit.
W1 recovery và SR2 thực tế giữ đúng phạm vi cũ, không chạy lại. Còn UI tích hợp,
media backend/gateway và exact-APK save/reopen/A-B-anon/TTL/delete. Chưa có gói
thực thi DEV mới; quan sát nhỏ nhất tiếp theo là1GETbucket được review/duyệt riêng.
Xem m3/PROGRESS_M3_PRODUCT_PRIORITY_REPORT_20261209.txt và RESULTS tương ứng.

--- Checkpoint trước ưu tiên sản phẩm ---

M3 bucket/MCP offline diagnosis V01 — COMPLETE_WITH_LIMITS — 09/12/2026.

Đã tái hiện điểm mất chẩn đoán: HTTP400 bị bỏ body trước parse; bridge báo outcome
unavailable dù đã ghi rejection. MCP serializer chỉ giữ name/message, bỏ status;
403/500 giả lập có thể cho cùng lỗi. NoSuchBucket legacy là khả năng, chưa chứng
minh body/lớp phát lỗi remote. Không quy lỗi key hoặc tự chấp nhận mọi400.
10 Python +10 Node checks PASS; format/analyze/WebPASS. Full Flutter1404PASS/
25SKIP/1FAIL ở test loopback200ms; file đó chạy riêng31PASS. Giữ cả hai kết quả,
không đổi timeout/source pin hoặc gọi full suite PASS.934source/500external/
341original runtime và7ref cũ nguyên hash.0DEV/Auth/key/SQL/Storage/fixture/object.
Đề xuất component mới cho bounded error codes/typed rejected outcome/MCP metadata,
chưa triển khai/live manifest. D1 run verdict giữ nguyên; gate đóng,M3 PARTIAL.
Xem m3/PROGRESS_M3_BUCKET_MCP_OFFLINE_DIAGNOSIS_V01_20261209.txt.

--- Checkpoint trước chẩn đoán offline bucket/MCP ---

M3 D1v07 RETRY1 — D1_STOPPED_OR_UNRESOLVED — 09/12/2026.

Lượt đã chốt sau12/20 slot:6 MCP tool invocations (5 data results,1 PROJECT_POST
MCP auth-status error) và6 HTTPS sent có response. Dừng BUCKET_PRE HTTP400;
0 SQL/apply_migration,0 bucket-create,0 Auth app/fixture/object/elevation/retry.
Postflight: audit stage0, bucket chưa có/media disabled, invariants và config
PRE/POST khớp; namespace34 cùng hash SR2. BUCKET_POST HTTP400, metadata project
cuối chưa xác minh nên không deploy PASS. Worker/controller exit0; console owned
đã đóng. 911source/359external/341original runtime cùng pins/claim/receipt nguyên.
Gate đóng,M3 PARTIAL. Đề xuất chẩn đoán offline; chưa có quyền request/claim mới.
Xem m3/PROGRESS_M3_D1_V07_RETRY1_RUN_REPORT_20261209.txt và receipt tương ứng.

--- Checkpoint trước kết quả live D1v07 RETRY1 ---

M3 D1v07: owner yêu cầu nhập lại key trước backend — 09/12/2026.

Phiên D1v07 cũ đã thoát trước controller/start/DEV: 0 request, 0 mutation;
input claim và mọi bằng chứng giữ nguyên, không replay. Owner đã duyệt phạm vi
20 request và yêu cầu mở terminal mới sau khi dán nhầm key. RETRY1 có ID/namespace
riêng, giữ nguyên 20 slot/SQL guard/timing/credential policy; tổng hai lượt tối đa
20 request vì lượt cũ dùng 0. Không tăng quyền, Auth hoặc fixture/object.
Review tác giả offline: 21 case PASS qua ba log kiểm tra; test process phải gọi
qua module trên Windows, lượt stdin lỗi được giữ. Controller host environment
được bổ sung APPDATA/ProgramData từ allowlist host PowerShell, dry-check PASS;
không chứa provider key. 911 source/359 external/341 original runtime nguyên hash.
Gate đóng, M3 PARTIAL; executor/DB guard vẫn chưa chứng minh. Chỉ xét actual grant
mới theo yêu cầu nhập lại hiện tại, không sử dụng claim D1v07 cũ.
Xem m3/PROGRESS_M3_D1_V07_RETRY1_READINESS_20261209.txt.

--- Checkpoint trước yêu cầu nhập lại D1v07 ---

D1v07 đã chuẩn bị offline để owner duyệt — 09/12/2026.

Gói mới có manifest cụ thể 20 request (17 đọc, 2 guarded SQL, 1 bucket private
rỗng), launcher/worker/controller version riêng và template grant false/null.
21 test v07 + 122 hồi quy PASS; full Flutter/Web PASS. Chưa có actual grant/claim,
nhập key hoặc gọi DEV/Auth/SQL/Storage. Executor chưa pre-proven, guard chưa DB-test;
review tác giả không thay thế bằng chứng thực thi. Giữ pins/claim/receipt D1v06,
gate ghi đóng và M3 PARTIAL. Bước kế tiếp chỉ sau duyệt start MỚI đúng package/
manifest, chấp nhận giới hạn và M2 idle đến hết postflight; không tự dùng duyệt cũ.
Xem m3/PROGRESS_M3_D1_V07_PREPARATION_20261209.txt.

--- Checkpoint trước D1v07 ---

D1 worker/migration offline V01 hoàn tấtbounded authorreview (09/12/2026).
26new+105frozenPASS;actual hidden synthetic worker nốiSession14observations,
6HTTPsimulations/2ACK lost+localrecovery,childexit0;fullFlutter/WebPASS.
Reader callback được unit-test,không nhập thật. Migration2guarded payload proposal
vàscope/catalog/client-modeclassifier đãxây;DEVexecutor/guardDBbehavior chưa kiểm.
879source/288external/341originalruntime giữ;khôngDEV/Auth/key/elevation/SQL/
Storage/fixture/object hoặcD1v06retry. Gateđóng,M3PARTIAL. ĐỀ XUẤT tiếpversion
operational cóownergrant/fresh authority/realentrypoint/visualconsole vàreview
exact guarded manifest trướcstart; không dùngscopeoffline làmquyền chạy.
Xem m3/PROGRESS_M3_D1_WORKER_MIGRATION_OFFLINE_V01_REPORT_20261209.txt.

D1 integration offline V01 đã hoàn tất bounded author review (09/12/2026).
27new+28readonly+51D1v06 tests PASS;2nativeWindows hidden probes,2sealed smoke
14/8observations vàCLIcheckPASS;fullFlutter/WebPASS. SystemDrive/ProgramData fix
ở component mới đã test;frozen launcher/claim/pins vẫn nguyên.867/260/341match.
Không privateconsole/key/DEV/Auth/elevation/hostedSQL/Storage/fixture/object;
3mutation blocked,gateđóng,M3PARTIAL. Cần operational version riêng cho real
credential-worker/fresh authority/durable per-slot beforeACK/executor binding,
rồi reviewmanifest/start nếuownerduyệt. Không coi hiddenprobe lànativeFlutterPASS.
Xem m3/PROGRESS_M3_D1_INTEGRATION_OFFLINE_V01_REPORT_20261209.txt.

D1 readonly fix V01 đã xây/test/review tác giả OFFLINE (09/12/2026).
29 test mới/24 PG check,51 frozen D1v06,8 SDK reader PASS; fullFlutter/WebPASS.
2 suite historical dừng guard baseline trước replan, không repin/bypass.853source/
229external/341original runtime nguyênhash. Actual readonly observer, helper-free
projection, bounded-RAM recorder và POST partial semantics đã kiểm tổng hợp.
M3PARTIAL/gateđóng,khôngDEV/Auth/key/elevation/hostedSQL/Storage/fixture/object.
ĐỀ XUẤT tiếp: operational packet mới tích hợp observer/recorder +sửa SystemDrive/
launcher +execution-role review/manifest; chưa xây hoặc cấpstart từ gói này.
D1v06 claim/receipt đãchốt,không retry. Không suy testlocal thành DEV/nativePASS.
Xem m3/PROGRESS_M3_D1_READONLY_FIX_V01_REPORT_20261209.txt.

D1v06 đã chạy theo duyệt, dừngslot02 NAMESPACE_PRE vì SQL42501/phase_json.
MCP role thực tế supabase_read_only_user; schema match chưa bảo đảm helperEXECUTE.
ĐãPOST/finalize,8actualrequests/0mutation/Auth/fixture/object,workerexit0.
POSTpartial:2configHTTP200/noPREbaseline,bucketHTTP400,namespace bịdeny;
projectACTIVE_HEALTHY. Khôngretry/elevation/repin. Gateđóng,M3PARTIAL.
Bước kế tiếp ĐỀ XUẤT: gói preflight/recorder offline mới phù hợp readonlyMCP,
giữ namespace semantics/guards, rồi review trước xinstart mới. D1v06 claimđãchốt,
không dùng12slotNOT_RUN làmquyền replay. Native/media còn chưa nghiệm thu.
Xem m3/PROGRESS_M3_D1_V06_RESULT_20261209.txt;deadline15/12 giữ, rủi ro cao.

D1v06 đã chuẩn bị/review OFFLINE:adaptervận hành+private launcher+persistent
key-free controller,exact20slot manifest/package/runbook/templatefalse mới.
51v06+51frozenchannel-fix+31frozenRETRY2 testsPASS;fullFlutter/WebPASS.
832pins/100externalfiles cũ nguyên; gateđóng,M3PARTIAL. Bước sau chờownerduyệt
start D1v06 (17read+2SQL+1emptyprivatebucket),timing/failure/keypolicy vàM2idle
đếnhếtPOST. Chưaactualgrant/terminal/key/DEV/Auth/SQL/fixture/Storage/object;
không dùng tiếpapproval/claimRETRY2 hoặc coi deadline là runtimeauthority.
Xem m3/PROGRESS_M3_D1_V06_OPERATIONS_MANIFEST_20261208.json vàrunbook.

D1 channel fix V01 đã PASS offline author review: static source proof +fresh full
hash pass,1full scan trước/1sauHTTP,phase diagnostics và local sealed outcome khi
ACK mất; không replay.51adapter tests+31frozenPASS,Flutter1405PASS/25SKIP/WebPASS.
819pins/100external files giữ nguyên,gates đóng. Chỉ có synthetic offline adapters,
chưa launcher/key entry/live scope. Bước sau chuẩn bị gói vận hành/manifest riêng
để review; chưa DEV/Auth/SQL/Storage/fixture/object hoặc reuseclaim RETRY2.

RETRY2 offline: đã tái hiện 3full source checks53,34s vượt RPC30s (30,09s),
không TLS; baseline nhanh pass.6test mới+31frozen PASS;format/analyze/WebPASS,Flutter1405PASS/25SKIP.
Đề xuất bước sửa offline: giảm kiểm nguồn trùng nhưng xác minh đủ pins/lineage,
chẩn đoán admission/RPC/outcome và kiểm POST backlog/CLOSE/mất ACK. Không tăng
clock/TTL/timeout hoặc đổi guard. Chưa sửa runner;811pins/100evidence giữ nguyên.
Không key entry/DEV/Auth/SQL/Storage từ kết quả chẩn đoán, M3PARTIAL/gate đóng.

D1v05 RETRY2 đã dừngchannel trướcHTTPSsend;6MCPreads/0mutation, postflightcatalog/
namespace34match nhưng3HTTPSPOST unavailable. Worker đãthoát quaownedparentwatchdog;
không reuseclaim/retrykey/Auth/DEV. Tiếp theo offlineprofile nestedsourcechecks/RPC
với syntheticsecrets, bảo toàn800pins/receipts; chưa chỉnhTTL/clock/gate. M3PARTIAL.
Xem m3/PROGRESS_M3_D1_V05_RETRY2_RESULT_20261208.txt.

D1v05 RETRY2: owner yêu cầu nhập PAT thay thế, oldRETRY1 worker/console đóng0DEV.
800pins/31guardsPASS, Flutter1405PASS/25SKIP, Webpending. Dùng operator_retry2,
freshREADY/BIND sau khi fullchecksPASS, rồi20slot đã duyệt; không thêmrequest.
Giữ deadlineinputgốc22:35:50/M2idle/gateclosed, không Auth/fixture/object.

D1v05 RETRY1 đangREADYlocal nhưng giữ trướcBEGIN để đối chiếu scopes của PAT mới
owner tự tạo. Chỉ lấy tên resources/permissions, không giá trị token hay probe ngoài
20scope. Chưa DEV/Auth/SQL/Storage/fixture/object; không rotate/revoke/start tự động
khi chưa rõ quyền. Approval20/M2idle giữ, inputdeadline không gia hạn, gate đóng.

D1v05 owner đã duyệt20scope/timing/failurepolicy/M2idle. Sau nhập nhầm,
manual RETRY1 đã mở console mới bằng ID/root/package riêng, old0DEV/cancel sealed.
Chờ private input -> RETRY1 freshREADY/BIND ->20slotPRE/execute/POST đã duyệt,
không thêmrequest trướcinput. Cùng budget20 qua cả2lượt, hạn input không gia hạn.
31private tests/fullFlutter/WebPASS; chưa backend/gate. M3PARTIAL, target10/12 risk.

Gói vận hành D1v05 đã chuẩn bị/review OFFLINE08/12:782pins/46D1v04files nguyên
hash,20slot/arguments/SQL/body/template deny đã kiểm. Tiếp theo cần owner duyệt
start20request (17đọc+2SQL+1bucketprivate rỗng), metadata sauREADY/BIND, input60min/
READY30sec/exec30min/PRE5min và POSTfailurepolicy, đồng thời giữ M2idle. Chưa tạo
actualgrant hay nhập key/DEV/Auth/SQL/fixture/Storage; không coi 'tiếp tục' là mở
runtime. Gate đóng, M3PARTIAL. Kế hoạch15/12/Review/voice giữ nguyên.

D1v05 code hidden-input+live-adapter đã review OFFLINE08/12:156Python/fullFlutter/
WebPASS. Không chỉ mô hình: getpass guard, READY->permit->BIND/ACK->20slot broker/
recorder đã ghép; actual entrypoint/RPC kiểm bằng readergiả/TLSmock, chưa provider.
Tiếp theo là review gói manifest D1v05 +grant/timing/failure policy mới và approval
riêng trước metadata/key/start thật. Chưa tạo grant/claim thật; không tự chạy DEV/
Auth/SQL/fixture/Storage hoặc mở gate.770pins/46D1v04files giữ nguyên, M3PARTIAL.
Xem m3/CODEX_PROGRESS_M3_D1_V05_TWO_PHASE_OFFLINE_REVIEW_20261208.txt.

Two-phase launcher v01 đã review OFFLINE Windows08/12:40new+71regressions/
fullFlutter/Web đạt. Child/IPC/expiry/orphan/claim-bound FINISH và numericloopback
đã kiểm thực tế local với keygiả.761nguồn/46D1v04files nguyên hash. Tiếp: adapter
realinput-only owner scope/hidden terminal +D1broker/20slot recorder riêng offline,
rồi manifest/approval mới trước live; không reuse v04 hay tự mở gate. Giữ5min/30min;
input60min/READY30sec chưa duyệt live. M3 PARTIAL, kế hoạch15/12 không cấp thêm quyền.

Input/header v01 đã review OFFLINE08/12:42test mới+29hồi quy/fullFlutter/Web đạt.
Mô hình RAM nhập trước rồi mới permit/PRE, giữ5min/30min; input60min/READY30sec
chỉ ĐỀ XUẤT, chưa duyệt nhập key thật. Tiếp theo cần adapter/worker/recorder riêng
và review offline trước manifest mới; không reuse D1v04 hay tự chạy DEV/Auth/
SQL/fixture/Storage.752nguồn/46runfiles nguyên hash. Gate đóng, M3 PARTIAL.
Xem m3/CODEX_PROGRESS_M3_D1_INPUT_STAGE_V01_OFFLINE_REVIEW_20261208.txt.

D1v04 live08/12 đã khóa do PRE/permit hết hạn trước configPRE:9slot/0mutation,
adminPOST34/catalog unchanged. Review đề xuất offline input/header diagnostics
vàstaged input workflow trước lượt mới; không renew/replay hoặc mở gate. M3PARTIAL,
chưa nghiệm thu native/media, deadline15/12 không cấp thêm quyền.

D1v04 diagnostic runner/worker/recorder đã review OFFLINE08/12:83Python,
8localPG/fullFlutter/Web đạt. Gói manifest mới PREPARED, chưa start. Giữ gate,
source/claim/bằng chứng RETRY1. Live cần approval +metadata/preflight hiện hành;
không suy nguyên nhân từ synthetic. M3 PARTIAL, deadline15/12 không cấp quyền.
Xem m3/CODEX_PROGRESS_M3_D1_V04_DIAGNOSTIC_OFFLINE_REVIEW_20261208.txt.

HTTPS diagnosticv01 đã review OFFLINE08/12:29tests/fullFlutter/Web đạt,
không live/secret prompt. Tiếp: tích hợp outcome+sealed recorder ở phiên bản
riêng offline, rồi manifest/owner-start riêng nếu cần quan sát DEV. RETRY1 giữ
nguyên và nguyên nhân chưa rõ; gate đóng, không Auth/SQL/fixture/Storage mới.

D1v03 RETRY1 DEV08/12 dừng ở đọc/kiểm cấu hình HTTPS;10slot/0mutation,
postflight exact34/catalog unchanged. Keys đã qua định dạng nhưng provider/quyền/
network/response-shape chưa phân biệt được; cần offline diagnostic riêng trước
bất kỳ lượt live mới. Run đã khóa, gate đóng. Xem kết quả RETRY1 trong docs/m3.

D1v03 live08/12 đã dừng do PRE hết5phút khi chờ key;6readonly/0mutation,
admin postflight exact34/catalog unchanged. RunID consumed; không tự retry.
Xem m3/PROGRESS_M3_D1_V03_RESULT_20261208.txt; kế hoạch15/12 không đổi gate.

# Kế hoạch triển khai NOURA — bản cốt lõi ngày 29/11/2026

## Điều hành hiện tại — chốt app 15/12/2026

Owner chốt08/12: app cốt lõi **15/12/2026**, sau đó tập trung báo cáo quyển;
bảo vệ bắt đầu tháng01/2027 theo owner, ngày cụ thể chưa rõ. Lịch13tuần/tháng02
hết hiệu lực. [Kế hoạch bàn giao](DELIVERY_PLAN_20261215.md) điều hành lịch,
đầu ra, gate, giả định và buffer. Ưu tiên **Progress Review cùng giai đoạn +
giọng nói qua preview/xác nhận/backend execute**; giữ đủ bốn module, ảnh Progress
và an toàn. M0/M1/M2 accepted chỉ trong scopeAndroidDEV; M3 PARTIAL,
Review/AI/voice PLANNED. Không cấp thêm quyền runtime hoặc bảo đảm hoàn thành.

M3 mục tiêu08–10/12 → Review11/12 → AI/voice12–13/12 → QA/sửa lỗi14/12 →
chốt app15/12. M6-hồ sơ/đánh giá làm song song và tiếp sau15/12, chưa hoàn thành.
Ngày14 là buffer lỗi, không feature mới; blocker nửa ngày chưa có hướng phải báo
owner, cuối10/12 trễ M3 phải reforecast ngay. AC-V1–V3 bổ sung, không giảm AC-P/R/A/S.
Các checkpoint có ngày dưới đây là lịch sử tiến triển, không thay phần điều hành này.

## Checkpoint M3 tiếp nhận kế hoạch — 08/12

D1v03 tích hợp guard/recorder + baseline replan đã kiểm/review OFFLINE (29unit,
8localPG, fullFlutter/Web). Chưa start/DEV; gate đóng. Packet mới tại
[m3/PROGRESS_M3_D1_V03_REPLAN_PACKAGE_20261208.json](m3/PROGRESS_M3_D1_V03_REPLAN_PACKAGE_20261208.json).
Hợp đồng/mock Review6case đã chuẩn bị riêng trong docs/m4; công thức còn đề xuất,
UI task cần allowlist/workspace riêng qua owner. Không coi mock là đã tích hợp.
Ba đầu ra tiếp: D1 hợp lệ → phase/metrics+pending Android → ảnh/compare và Review
provenance. Mốc10/12 chưa bảo đảm; runtime/device/start cần đúng phạm vi riêng.

## Policy guardv04 component reviewed offline — 2026-12-08

Recognizes observed registered sighup/session preload declaration independently
of unknown version; never grants deployment permission. Historical normalized
facts from frozen13file discovery reclassified separately as candidate; old
UNVERIFIED and receipts unchanged. Native owner false and full safety/freshness/
source/start blockers retained.26unit/all required Flutter checks PASS.
No new DEV/Auth/elevation/SQL/fixture/Storage/device action.694prior inputs and
D1/SR2/discovery proofs unchanged. Source reference pinned, not deployed binary.
Next bounded work: new D1 runner/package integration OFFLINE using v04 component
and failure recorder; actual live reads/mutations need new reviewed scope/start.
Keep old consumed runs and gates/config/media unchanged. M3 PARTIAL.


## Owner discovery3reads settled — 2026-12-08

Actual3/3 project/capability/project reads completed/sealed, healthy target.
Declared postgres policy coverage for both Storage tables and session preload
supautils observed; GUC context=sighup/version unavailable on17.11. Frozen
classifier remains UNVERIFIED; no actual policy DDL test, source unchanged.
No Auth/elevation/SQLapply/fixture/Storage/device; gateclosed, M3 PARTIAL.
Preserve13consumed discovery files and691prior inputs plus oldD1/SR2 evidence.
Next offline: review supported policy hook metadata and prepare versioned guard/
classifier revision, without assuming need for owner/grant changes. No retry,
extra query or D1 apply from this run; later scope/start separately reviewed.
Result: m3/PROGRESS_M3_D1_OWNER_DISCOVERY_RESULT_20261208.txt.


## Owner discovery3request launcher prepared offline — 2026-12-08

Exact3request source/owner-admitted broker prepared, immutable query/classifier.
25unit tests PASS including real local DPAPI+CLI/private stdin; full required
Flutter checks PASS(1405PASS/25SKIP). No actual DEV/admission/claim created;
684prior source/doc files and D1/SR2 evidence unchanged. Gate stays closed.
Next: owner review/start of new activation package for projectPRE/capability/
projectPOST only; no credentials/Auth/DDL/Storage. Declarations remain not DDL
permission. After discovery, any D1 deployment needs later new source/manifest/
start; never resume the consumed old run. Packet in m3/OWNER_DISCOVERY_ACTIVATION.


## Minimum-privilege clarification and postflightv3 offline — 2026-12-08

New observer records failed owner/RLS/client predicates, exact namespace and
unknown outcomes with permanent mutation/deployment=false. Exclusive writer
created only a NEW derived report; old20D1 files/receipts remain immutable.
25unit/9localPG checks and all required Flutter checks PASS; no DEV request.
Correct earlier inference: native owner predicate false does not prove policy
DDL is unavailable on Supabase; provider policy_grants may allow exact policies.
Next proposal:3readonly project/capability/project calls, no Auth/key/DDL probe.
Actual metadata capability unverified; no owner/membership/GUC change proposed.
Discovery live admission/start and later D1 source/manifest/start still separate
reviewed work; old D1 run cannot resume/retry. Keep gates/config/media disabled.
Proposal: m3/PROGRESS_M3_D1_MINIMUM_PRIVILEGE_PROPOSAL_20261208.txt.


## D1v2 stopped before changes; readonly postflight settled — 2026-12-08

Explicit20request start consumed only6reads. Fresh namespace matches SR2 exact34;
audit policy_owner_ok=false under postgres before/after. No SQL/Storage/fixture/
Auth/key input or device action. Catalog unchanged, buckets0, media absent.
No D1 PASS: pinned parser cannot accept owner=false even for readonly postflight;
supplemental assessment binds actual replies/original SDK oracle and6dispatches.
Preserve671prior inputs/20run files; no retry, renewal or same-ID mutation resume.
Next offline: new failed-preflight/postflight recorder and least-privilege owner
verification/deployment proposal. New DEV query/principal/privilege/start scope
requires separate bounded authorization. No automatic owner/role/Storage changes.
Keep gates/config/gateway disabled; M3 PARTIAL. Result: m3/PROGRESS_M3_D1_V2_RESULT_20261208.txt.


## D1 v2 deployment package prepared offline — 2026-12-08

SDK SR2v2 read-only predecessor remains settled. Prepared actual MCP envelopes,
fixed Management/Storage HTTPS adapter, hidden existing-key worker, exact20request
manifest and canonical PG catalog blueprint.24Python/49localPG checks and all
required Flutter checks PASS (1405PASS/25SKIP); old pins/evidence immutable.
PH01–PH08/original design already approved; new request budget and start are NOT
approved by this preparation. No real claim/authorization or DEV operation.
Next: owner review of m3/PROGRESS_M3_D1_ACTIVATION_REVIEW_PACKET_20261208.txt;
after separate explicit start, verify existing key availability/scopes, fresh
namespace/config/capability/role+source audit before exact2SQL+1emptyprivatebucket.
Missing permissions/capability =>STOP, no auto key/role/config repair or retry.
Keep Flutter gates/backend config disabled; D1 alone cannot accept M3/native.


## SDK SR2v2 live read-only settled — 2026-12-08

SR01–SR08 PASS with real pinned SDK/ordinary gateway against noura-dev A/B M2.
Exactly22requests (6Auth/12read-lookup/4admin), no retry; exact34 pre/postflight,
74immutable child events and4sealed admin receipts verified. No Progress write,
SQL apply/fixture/Storage/device; app gateclosed. Conservatively preserve prior
consumed runs, raw child result and102new run files. M3 remains PARTIAL.
SDK-before-media-DDL predecessor is now satisfied for this source/schema scope.
Next: D1-specific hosted capability/owner/bypass audit and exact activation
packet; D1/Storage or new Auth are not authorized by this SR2 result. Recheck
fresh D1 baseline under its separately authorized request budget before change.
Evidence: m3/PROGRESS_M3_SR2_V2_RESULT_20261208.txt and RESULTS JSON/receipt.


## SDK SR2v2 admin and private credentials packet — offline, awaiting review

Prepared actual broker/parser/sealed receipts and private credential helper,
versioned SDKv02 journal/admission/entry, new exact22request manifest.37Python
checks and13new Dart checks PASS;1405Flutter PASS/25SKIP, format/analyze/Web PASS.
Preserve644prior source/doc files, original341runtime/126external/4tools and all
old pins/claims; no old manifest flag toggled. Gate remains closed.
Next: owner review of SR2v2 packet, then separate explicit start +M2 idle before
fresh four-slot admin pre/post and any hidden credentials/Auth. No start file,
real root or real credentials exist. Actual SR2 success still unproved; this
packet does not authorize D1/Storage. Review packet and findings in m3.


## Owner-approved photo policy/D1 design; offline runner reviewed — 2026-12-07

PH01–PH08 and original D1 manifest now approved for design/offline continuation;
new approval record supersedes historical pending status without editing pins.
Built/tested12slot durable controller and real loopback HTTP adapters; exact
new deny SQL and service RPC SQL validated on disposable localPG17.26Python/
43PG checks and1392Flutter PASS(24SKIP), format/analyze/Web PASS.
Next: prepare/review hosted admin receipt/transport/credential binding and exact
live request/query capsule; finish SDK SR2 frozen34/schema before media DDL.
D1 live start still requires owner command and fresh preflight. No Auth/DEV SQL/
fixture/Storage/endpoint/worker activation occurred. Keep app gate closed and
all634old source/doc bytes/old pins/claims unchanged. Review in
m3/CODEX_PROGRESS_M3_D1_RUNNER_SQL_OFFLINE_REVIEW_20261207.txt.


## Photo policy and disabled DEV infrastructure proposal — 2026-12-07

Owner requested preparation only. PH01–PH08 and D1 manifest await review; no
new decision or live authority inferred. D1 proposes restrictive Storage deny
policies, disabled service-only media SQL and one empty private JPEG bucket.
Keep old pins/claims, Flutter gatefalse and all existing media sources unchanged.
Next: owner policy disposition; build/review bounded provision executor and
runtime-review NEW deny SQL offline. Finish actual frozen34/schema SDK SR2 before
DDL, or obtain a separately reviewed/approved baseline. Storage/versioning and
policy-owner/bypass audits are pending. D1 never opens API exposure, runtime
config, endpoint, worker or client writes. No real DEV/Auth/SQL/fixture/Storage
in this preparation. Packet/review in m3/PROGRESS_M3_DEV_RPC_STORAGE_* and
m3/CODEX_PROGRESS_M3_PHOTO_POLICY_DEV_MANIFEST_REVIEW_20261207.txt.


## RPC/grant, normalizer and SDK offline — 2026-12-07

Implemented service-only SQL proposal(defaultdisabled), grant issuer/client,
actual pinned-codec worker and SDK18loopback driver with durable22slot journal.
605prior sources unchanged.395Progress/1392full PASS(24SKIP),106Node/42Python/
38localPG PASS; format/analyze/Web PASS. No hosted Auth/DEV/fixture/Storage/device.
Next:review exact policy and future activation/provision manifests, immutable
Storage writer/readback/readiness integration and real SDK/admin activation.
Do not apply media DDL before frozen34/schema SR2 or silently change old baseline.
M3 remains PARTIAL, write gateclosed. Review in m3/CODEX_PROGRESS_M3_RPC_NORMALIZER_SDK_OFFLINE_REVIEW_20261207.txt.


## Photo app + SDK/backend offline revision — 2026-12-07

Owner authorized source UI integration; now composed in Progress, with strict
snapshot/scope provenance and unchanged reviewed widget. New SDK media/native
transport and server HTTP adapters tested offline; synthetic durable SR2 journal
is not a live operator.32new Dart/358Progress/1355full PASS(24SKIP),105Node/Python
checks PASS, format/analyze/Web PASS. Old pin files preserved; new revision
records2authorized caller hashes. Keep write gate closed and no real Auth/DEV/
fixture/Storage/device. Next: exact real-SR2/admin binding and media grant/DB/
normalizer policy+offline code review; do not activate missing adapters as fakes.
Review: m3/CODEX_PROGRESS_M3_PHOTO_APP_SDK_BACKEND_OFFLINE_REVIEW_20261207.txt.


## Private-photo UI fix re-review — 2026-12-07

F1/P2 CLOSED after independent Codex review; standalone UI is not integrated.
4unchanged Codex regressions,326Progress tests and full Flutter1323PASS/
24SKIP/0FAIL; format/analyze/Web PASS. Preserve all readonly/runtime pins. Keep
write gate closed; no Auth/DEV/fixture/Storage/device. Continue separate offline
SDK/backend implementation/review and plan any caller integration as a new scope.
Review: m3/CODEX_PROGRESS_PRIVATE_PHOTO_UI_FIX_REREVIEW_20261207.txt.
Historical NEEDS_FIX checkpoint below no longer describes current F1 disposition.


## M3 parallel offline work — 2026-12-07

SDK SR2 contract/model and media backend read core prepared without touching
pinned UI/SDK sources.68component tests pass; no real verifier/DB/Storage adapter
or live SDK operator. User already relayed F1/P2 fix; returned report is available
for separate re-review. Keep gate closed and no Auth/DEV/fixture/Storage/device
work. Review: m3/CODEX_PROGRESS_M3_SDK_BACKEND_OFFLINE_PREP_20261207.txt.


## Current M3 UI gate — 2026-12-07

Antigravity private-photo UI returned; Codex review NEEDS_FIX_F1_P2. Old photo
metadata persists in an open popup across session/controller replacement. User
relays new four-file FIX_TASK in integration checkout;61readonly inputs and
unchanged Codex regressions. No integration before passing re-review. Existing
SDK/backend/native work remains pending, Flutter write gate closed. Review and
receipt: m3/CODEX_PROGRESS_PRIVATE_PHOTO_UI_REVIEW_20261207.txt.


## Current M3 execution checkpoint — 2026-12-07

M3 remains PARTIAL. Offline app routing/profile-SDK host and private-media read
controller are implemented in the separate integration checkout, full checks
1303PASS/24SKIP, format/analyze/Web PASS. Original runtime sources/claims
stay frozen. B2 RETRY1 context A and exact34 postflight passed; no automatic retry.
Owner selected authenticated no-store media gateway<=60s for offline build only.
Next:USER relays private-photo UI task (55pins/four new files) to Antigravity;
Codex reviews returned artifacts, prepares full SDK read continuation and builds
writer/media backend contracts/proposals. Each new Auth/DEV/Storage/device/write
gate scope still requires concrete reviewed authorization. Do not mark M3 accepted.
See m3/PROGRESS_M3_APP_MEDIA_OFFLINE_REVIEW_20261207.txt and the completion plan
in the integration checkout. Historical roadmap/status narrative below is retained.


## Quyền điều hành và trạng thái kế hoạch

Theo [phạm vi hiện hành](THESIS_SCOPE_V2.md), giữ đủ **Nutrition, Workout,
Progress và AI**, với Progress Review tích hợp bắt buộc. Chi tiết nghiệm thu
ở [ACCEPTANCE_CRITERIA.md](ACCEPTANCE_CRITERIA.md). Đây là roadmap/tiêu chí
được cập nhật bằng tài liệu; không phải nghiệm thu tính năng hay quyền tự động
chạy DB/thiết bị/import/deploy. Các mốc cũ sau ranh giới lịch sử không còn active.

Baseline đợt chốt scope: `cd3d1d0a98e88d2257e62b73ef036f1a9605cb90`, Git sạch
trước đợt đó; khi làm adapter đã có thay đổi kế hoạch/UI chưa commit và được giữ. Đã có workflow/dashboard với bằng chứng riêng, nền auth/onboarding,
pilot offline và reader REVIEWED. M0/M1 Androidcore/dev6 đã nghiệm thu;
Workout/M2 accepted boundedAndroidDEV; M3 đang PARTIAL có local/DEV evidence;
Review và AI sản phẩm/voice chưa triển khai. Xem [STATUS.md](STATUS.md) và
[deadline15/12](DELIVERY_PLAN_20261215.md). ChatM3 đang triển khai, không bắt đầu lại.

## Tiến độ thực hiện sau khi chốt scope

M0/M1 runtime đã được kiểm chứng trên Pixel_7/4003 và noura-dev/dev6:
search→preview-confirm→log→Today/Diary, A→B→A, app restart/cold boot/update,
exact snapshots4decimals, RLS/anonymous-denied và replay/stale/private-source
probe hoàn tác đều PASS. 416tests/format/analyze/Web/Androidbuild/source review
PASS; verdict độc lập PASS_CORE_DEV_ANDROID đã đóng M0/M1. [Ma trận và giới hạn](M0_M1_NUTRITION_RUNTIME_20261130.md).
M0/M1 ACCEPTED_CORE_DEV_ANDROID; M2 accepted boundedAndroidDEV với D1/D2/D3 evidence giới hạn;
M3 PARTIAL; M4/M5 và tổng nghiệm thuM6 còn kế hoạch. Q3/Q4 và Q5Workout W1–W5 đã chốt.
Hai ca bổ sung do phản biện yêu cầu đã PASS backend: alias dương tính có quyền,
snapshot cũ giữ nguyên sau đổi nguồn/explicit edit mới resnapshot. V3 và
postflight hoàn tác sạch, không đổi dev6; đã được phản biện cuối chấp nhận.

## Phụ thuộc và đường găng

```mermaid
flowchart LR
  M0["M0 Android/backend và hợp đồng"] --> M1["M1 Nutrition app chính"]
  M1 --> M2["M2 Workout cốt lõi"]
  M1 --> M3["M3 Progress cốt lõi"]
  M2 --> M4["M4 Progress Review"]
  M3 --> M4
  M4 --> M5["M5 AI READ–ANALYZE–ACT"]
  M5 --> M6["M6 Đánh giá và hồ sơ"]
```

Trước M2/M3 phải ổn định nền owner/session/date và luồng Nutrition đầu tiên
trong app chính; không cần đợi đủ 100 món. Mũi tên M1 → M2/M3 là điều kiện bàn
giao nền đó, không bắt các module độc lập chờ đủ độ phủ catalog. Nếu còn riêng
gate dữ liệu món, sau khi nền/quyền liên quan đã xác minh có thể làm Workout/
Progress trên nguồn được phép; M1 vẫn PARTIAL cho tới khi đủ AC-N1–AC-N3,
M4/M6 không được miễn kiểm chứng Nutrition tích hợp. M2/M3 có thể chuẩn bị
thiết kế/fixture song song; một người không được tính hai lần giờ code/integration. Review
backend chạy trên miền đã đủ dữ liệu; AI ANALYZE phụ thuộc bản tổng hợp nghiệp vụ.
An toàn/kiểm thử/hồ sơ bắt đầu mỗi mốc, không dồn toàn bộ đến M6.

## Các milestone hiện hành

### M0 — Xác minh Android/backend và chốt hợp đồng còn mở

- **Trạng thái:** ACCEPTED_CORE_DEV_ANDROID; nền cho đường Nutrition được duyệt.
  Metadata/RPC/ngày/snapshot/dev6/Androidprovenance và các ca quyền đã kiểm chứng;
  không coi đây là nghiệm thu mọi miền hoặc mọi migration lịch sử.
- **Mục tiêu:** đích kiểm thử, quyền truy cập và hợp đồng đủ rõ để tích hợp an toàn.
- **Phạm vi:** đối chiếu đúng Supabase project/schema/RLS/RPC; Android package,
  entrypoint/build/APK; kế hoạch bảo toàn dữ liệu; Q3 snapshot/ngày/timezone,
  Q4 nguồn món/môi trường được phép; không tự áp dụng migration/import.
- **Đầu ra:** biên bản metadata có thời điểm/đích, decision hợp đồng, kế hoạch update
  app không mất dữ liệu, ma trận phần đã biết/chưa biết và task M1 có scope.
- **Hoàn thành:** các điều kiện liên quan AC-S1/AC-S2/AC-E1 được chứng minh cho
  nền tích hợp; không còn mâu thuẫn chặn đường đọc/ghi đang chọn. Thiếu quyền
  hoặc contract thì gate tương ứng vẫn PENDING, không coi HTTP200 là đủ.
- **Phụ thuộc:** chủ dự án cung cấp truy cập quản trị/đích và quyết định Q3/Q4;
  mọi thao tác thực tế có phạm vi/phê duyệt phù hợp, tách khỏi đợt sửa tài liệu này.
- **Rủi ro:** tài liệu applied-state mâu thuẫn, catalog chưa published, app cũ chưa
  gắn SHA, dữ liệu không được xóa để test; chậm >3 ngày làm việc thì lập lại lịch.
- **Minh chứng:** metadata đã che bí mật, nguồn/phiên bản, biên bản bảo toàn và
  kết quả quyền thực tế đúng scope; không raw token/ảnh/nhật ký cá nhân.

### M1 — Nutrition cốt lõi trong app chính

- **Trạng thái:** ACCEPTED_CORE_DEV_ANDROID cho dev6; Web write còn chặn, không là production.
- **Mục tiêu:** tìm món → nhập lượng → lưu → xem ngày/bữa trong phiên thật.
- **Phạm vi:** adapter/provider/UI Today/Diary, search tập được phép, gram/serving
  có sẵn, snapshot/calories/macros, lỗi/retry/session; đọc trước rồi ghi sau gate.
  Không recipe nhiều nguyên liệu hay mở rộng catalog chỉ để đủ con số.
- **Đầu ra:** luồng app chính dùng chung tổng ngày; giữ pilot offline độc lập;
  test deterministic, widget/integration và demo native có nhãn dữ liệu.
- **Hoàn thành:** AC-N1–AC-N3 và các gate an toàn liên quan đạt trên phiên bản/
  môi trường được phép, có persist/restart. Reader REVIEWED chỉ là nền; không
  đủ nguồn món authenticated hợp lệ thì M1 vẫn PARTIAL, không đổi nhãn fixture.
- **Phụ thuộc:** M0; đường ghi cần Q3, nguồn món cần Q4. Tập nhỏ được phép là đủ;
  số lượng 100 không phải điều kiện tiến sang thiết kế module khác.
- **Rủi ro:** snapshot/source-refresh lệch, ngày/owner leak, row caps, catalog gate
  chưa qua; không bypass bằng gán owner offline hay xuất bản dữ liệu chưa duyệt.
- **Minh chứng:** fixture expected/actual, build SHA/APK, quyền A/B, retry/restart,
  manifest/version/môi trường và giới hạn demo, report/review gắn đúng nguồn.

### M2 — Workout cốt lõi

- **Trạng thái:** ACCEPTED_BOUNDED_ANDROID_DEV — owner chốt06/12.
  [Nghiệm thu](m2/WORKOUT_M2_OWNER_ACCEPTANCE_20261206.json) giữ exact APK/scope/
  giới hạn và ngoại lệ lịch sử. Không production/Web/normal4003 activation.
- **Mục tiêu:** tạo buổi, ghi kg/reps/sets và đọc lịch sử/PR cơ bản.
- **Phạm vi:** buổi/bài/working-warm-up, lịch sử, PR và volume/working sets cho
  Progress Review; không giáo án tự động, lịch/template nâng cao hay rest timer.
- **Đầu ra:** luồng lưu/đọc buổi tập, hợp đồng PR có version, bộ fixture và quyền.
- **Hoàn thành:** AC-W1–AC-W3, AC-S1/S2 liên quan đạt; dữ liệu lưu lại sau mở app,
  phép tính đúng cả warm-up/border/date/rename, không dựa vào LLM.
- **Phụ thuộc:** nền M0/M1, Q5 định nghĩa PR/đơn vị/ngưỡng; thiết kế/fixture có thể
  chuẩn bị khi chờ review M1, nhưng chưa tính đó là hoàn thành runtime.
- **Rủi ro:** PR không rõ nghĩa, gộp nhầm bài, số set/volume sai, schema/quyền mới
  cần review/apply riêng; không thay bảo mật để rút ngắn thời gian.
- **Minh chứng:** hợp đồng/ERD/API, dataset expected như 1865 kg ở AC-W3, owner
  isolation, video hoặc checklist native và receipt phiên bản đã kiểm thử.

### M3 — Progress cốt lõi

- **Trạng thái:** PARTIAL_DEV_API — domain/controller/UI local đã review và
  nền SQL/API đã apply DEV, SDK/pending kiểm local; chưa composition/storage/runtime M3.
  Hai Q5 đã chốt: không chồng phase inclusive, một metrics record/ngày.
  Intake chat mới06/12 đã xác minh source/Git và chuẩn bị
  [contract/fixtures nháp](m3/PROGRESS_M3_CONTRACT_DRAFT_20261206.md);
  Sau lệnh tiếp tục, dùng defaults khuyến nghị làm implementation baseline;
  không đổi mọi P-* thành quyết định owner đã duyệt riêng. Baseline local giữ
  write gate đóng; UI đã chuyển tay và review đóng F1/P2, chưa composition. Xem
  [baseline slice](m3/PROGRESS_M3_IMPLEMENTATION_BASELINE_20261206.md).
  UI component đã trả về và F1/P2 được Codex review đóng;107Progress và
  1005Flutter PASS+2runtimeSKIP. [Re-review](m3/CODEX_PROGRESS_LOCAL_UI_F1_REREVIEW_20261206.txt)
  chỉ xác nhận component local, chưa composition/backend/storage/native.
  Backend read/calendar + protected writer/receipt local130PG checks PASS.
  Owner đã duyệt [gói DEV apply cụ thể](m3/PROGRESS_M3_DEV_APPLY_PROPOSAL_20261206.txt);
  3SQL apply thành công, metadata7nhóm khớp fixture,6bảng trống và legacy giữ
  nguyên. [Apply receipt](m3/PROGRESS_M3_DEV_APPLY_20261206.txt) chỉ xác nhận
  DEV schema/ACL self-postflight. SDK/pending đã triển khai local,67test mới PASS;
  [slice SDK](m3/PROGRESS_M3_SDK_PENDING_20261206.txt) không nối UI, gate đóng.
  [Kế hoạch JWT/PostgREST](m3/PROGRESS_M3_JWT_POSTGREST_PLAN_20261206.txt)
  tách Auth/read và fixture writes,28case NOT_RUN; media/native/composition còn lại.
  Owner chọn tái dùng A/B M2 để chuẩn bị [scope R0 cụ thể](m3/PROGRESS_M3_R0_ACCOUNT_SCOPE_20261206.txt);
  metadata flags/counts đã kiểm chỉ đọc, chưa login. Đề xuất basic7case, hoãn
  R07-R09 và nêu rõ single-session có thể ảnh hưởng phiên M2 trước khi chốt.
  Owner đã chốt BASIC7case/A-B M2 và rủi ro phiên. [Runner đã chuẩn bị offline](m3/PROGRESS_M3_R0_RUNNER_20261206.txt)
  với transport guard/one-shot claims và R10 admin postflight; chưa chạy live,
  cần fresh metadata/M2 idle/input local kín khi bắt đầu. Không hỏi lại scope.
  Lượt đầu dừng trước Dart do child env thiếu ProgramFiles(x86); đã sửa/kiểm
  bootstrap offline, không retry Auth. [Repair/disposition](m3/PROGRESS_M3_R0_LAUNCH_REPAIR_20261206.txt)
  giữ claim cũ. Sau đó owner đã duyệt RETRY1, thực tế dừng sau A login HTTP200,
  chưa getUser/REST/B; cleanup A chưa xác nhận, không tự retry. Admin postflight
  khớp schema/history/flags/counts0 nhưng R0/R10 chưa PASS. Xem
  [kết quả RETRY1](m3/PROGRESS_M3_R0_RETRY1_RESULT_20261206.txt).
  Owner yêu cầu thêm đúng1lượt RETRY2; kết quả vẫn chỉ A password HTTP200 rồi
  dừng trước getUser/REST/B/logout, cleanup chưa xác nhận. Postflight khớp,
  R0 chưa PASS; không tự retry. Cần chẩn đoán stage offline trước Auth mới.
  [Kết quả RETRY2](m3/PROGRESS_M3_R0_RETRY2_RESULT_20261206.txt).
  Chẩn đoán offline đã bổ sung: fixed stage/reason enums và23loopback tests,
  phân biệt response/session/owner/JWT/getUser. Nhiều lỗi giả có cùng trace200
  rồi dừng; nguyên nhân thật của2lượt cũ chưa xác định. [Báo cáo chẩn đoán](m3/PROGRESS_M3_R0_OFFLINE_DIAGNOSTICS_20261206.txt)
  dùng manifest live_permitted=false; không tự mở Auth/RETRY3 hay repin claim cũ.
  Sau đó owner duyệt RETRY3 với chẩn đoán mới: xác định điểm dừng là SDK session
  UID khác A đã chốt (sessionUserMismatch), chưa getUser/REST/B, cleanup chưa
  xác nhận. Postflight khớp nhưng R0 chưa PASS; cần đối chiếu email↔UID A/B
  trước start scope tiếp theo. Không tự đổi tài khoản hoặc thử Auth lại.
  [Kết quả RETRY3](m3/PROGRESS_M3_R0_RETRY3_RESULT_20261207.txt).
  Owner xác nhận đã nhập đảo A/B; RETRY4 mới sau đối chiếu email↔UID đã PASS
  R0 BASIC7case với39requests và admin postflight độc lập. [Kết quả RETRY4](m3/PROGRESS_M3_R0_RETRY4_RESULT_20261207.txt),
  [ledger hiện tại](m3/PROGRESS_M3_R0_BASIC_RESULTS_20261207.json):7PASS/21NOT_RUN;
  template cũ giữ nguyên. Local cleanup204 không là revoke proof/dọn phiên cũ.
  Gate vẫn đóng, W1/R07-R09 chưa chạy; chuẩn bị manifest W1 cụ thể trước quyền
  ghi fixture riêng. Không Storage/media/native/M3 acceptance từ R0 BASIC.
  Owner yêu cầu chuẩn bị W1; [đề xuất cụ thể](m3/PROGRESS_M3_W1_PROPOSAL_20261207.txt)
  và [manifest](m3/PROGRESS_M3_W1_MANIFEST_20261207.json) đã có exact18command/
  envelope/ID/key/hash và73request.13mutation A10/B3; disposition giữ UTCprefs,
  tombstones/14previews/13receipts, không baseline rỗng. Chờ owner duyệt scope;
  chưa runner/Auth/fixture/Storage, gate đóng. Sau scope mới xây/review/pin
  diagnostic rawHTTP trước actual start; không dùng loopback hook lách SDK gate.
  Owner đã duyệt manifest/retention và cho xây/test/review, chưa start Auth/ghi.
  [Runner review](m3/PROGRESS_M3_W1_RUNNER_REVIEW_20261207.txt):52pins,
  70Python/1095FlutterPASS+3liveSKIP và8isolatedPG checks PASS; exact73HTTP->SQL/
  33row footprint với Auth/expiry tổng hợp. Chưa live W1/SDK writer E2E/native.
  [Execution wrapper](m3/PROGRESS_M3_W1_RUNNER_20261207.json) ready/self-reviewed,
  live/start=false; approval scope giữ nguyên, chờ explicit start + fresh metadata
  và local hidden input. Gate Flutter đóng, không fixture/Storage tự động.
  W1 thực tế sau explicit start đã dừng ở A passwordHTTP400, trước B/getUser/
  PostgREST; postflight baseline vẫn rỗng/Storage0. Bằng chứng và53pins giữ nguyên.
  Owner duyệt chẩn đoán offline rồi tích hợp vào RETRY1 riêng: thêm Auth error_code/
  code/OAuth classifier, own run6e4a8306-5fba-447a-bd8a-87cf374cd286,67pins,
  giữ exact scope/retention/A,B M2. [RETRY1 review](m3/PROGRESS_M3_W1_RETRY1_RUNNER_REVIEW_20261207.txt)
  phân biệt approved build với live start chưa duyệt: live/auth=false, chưa Auth/
  fixture/Storage, gate Flutter đóng.110Python PASS gồm22test RETRY1; không suy
  diễn nguyên nhân thật từ body cũ đã bỏ. Lần start sau cần metadata mới/M2 idle/
  credentials kín và RETRY1 authorization riêng; không reset/retry claim W1 cũ.
  RETRY1 sau explicit start: A/B verified, W01–W15PASS; W16TRANSPORT sau302s,
  recovery/logout chưa xác nhận, D01/D02NOT_RUN. [Kết quả/postflight](m3/PROGRESS_M3_W1_RETRY1_RESULT_20261207.txt)
  khớp exact25rows/9receipts, fixture còn active; không final33rows. Ledger mới
  [22PASS/1FAIL/5NOT_RUN](m3/PROGRESS_M3_W1_RETRY1_RESULTS_20261207.json),
  W16fail là transport/incomplete, không chứng minh backend defect. Wi-Fi đã
  ngắt/nối trong wait nhưng nguyên nhân Q053 chưa chắc. Không chạy lại fromzero;
  cần continuation manifest riêng để đối soát key/version và disposition. Giữ
  nguyên bằng chứng/key/gate, không tự Auth/ghi/cleanup/Storage.
  Owner yêu cầu chuẩn bị [manifest phục hồi](m3/PROGRESS_M3_W1_RECOVERY_MANIFEST_20261207.json)
  và [bản duyệt scope](m3/PROGRESS_M3_W1_RECOVERY_PROPOSAL_20261207.txt):
 31requests(6Auth/25RPC), same5keys/envelopes, chưa cấp quyền build/live/start.
  Cần duyệt1fresh preview cùng key A_EXPIRED/proof mới, carry W01–W15 và
  final34rows thay33 vì append thêm preview, không overwrite/xóa ledger cũ.
  Chuẩn bị chỉ read metadata khớp25rows; chưa Auth/fixture/Storage/runner recovery.
  Future start cần runner riêng đã review +fresh25row preflight/M2idle/input kín;
  gate đóng, oldFAIL/claims/results/key giữ nguyên, không coi not_found là clear.
  Owner đã duyệt scope31/samekey/34rows và yêu cầu triển khai. [Recovery runner](m3/PROGRESS_M3_W1_RECOVERY_RUNNER_REVIEW_20261207.txt)
  built/self-reviewed offline:154PythonPASS(31mới),87pins,31HTTPloopback/append-only
  modelPASS, typed transport+journals+25->34metadata+strict finalizer. Flutter1078
  PASS+20SKIP,format/analyze/WebPASS. Separate approval giữ manifestproposal nguyên.
  Auth/start=false; chưa recovery claim/Auth/fixture/Storage,gate đóng. Chưa live/
  native/SDKwriter proof; explicit start còn cần fresh25row metadata/M2idle/input kín.
  Sau explicit start: [kết quả phục hồi](m3/PROGRESS_M3_W1_RECOVERY_RESULT_20261207.txt)
  và fresh admin postflight PASS đúng31request/34rows, W16fresh recheck+D01/D02
  PASS;4soft-deletes/5resolvedjournals,15previews13receipts,Storage0. [Ledger mới](m3/PROGRESS_M3_W1_RECOVERY_RESULTS_20261207.json)
  25PASS/3NOT_RUN gồm prior R0/W01–W15; R07–R09 chưa chạy. Giữ immutable W16FAIL
  cũ và oldambiguous key, không suy not_found thành clear/abandon. Logout204 chỉ
  accepted, không revocation proof. Flutter/ordinary SDK gate vẫn đóng,M3PARTIAL;
  bước tiếp là scoped SDK/session/composition/native evidence, chưa tự Auth/ghi/
  Storage/media hay mở gate từ kết quả rawHTTP này.
  Đã chuẩn bị [kế hoạch SDK/native để duyệt](m3/PROGRESS_M3_SDK_NATIVE_PLAN_20261207.txt):
  SR18request đọc/lookup0newrows, NP8ca Android sqflite/process thật nhưng gateway
  tổng hợp/offline/package riêng; NW5writes/final46rows chỉ đề xuất sau này.
  Tất cả21ca mới NOT_RUN; chưa Auth/device build/install/queue/fixture/Storage.
  Đề nghị duyệt xây/review offline SR+NP trước; start Auth/device và capability/
  writer retention riêng. Gate Flutter đóng, current25PASS/3NOT_RUN/M3PARTIAL giữ.
  Owner đã duyệt và [xây/review offline SDK/native](m3/PROGRESS_M3_SDK_NATIVE_BUILD_REVIEW_20261207.txt):
  SR18request runner/one-shot/finalizer mới, NP headless/defaultsqflite/barriers,
  APK5001/progressm3diag/x86_64 build+inspectPASS (noInternet/backupfalse/signature).
  245pins,format240/0changed,analyze0,Flutter1099PASS+21SKIP,Python162PASS,WebPASS.
  Chỉ Gradle isolation là edit source cũ; old108=107MATCH+1approvedchange,old88/
  evidence nguyên. SR/NP runtime vẫn NOT_RUN, Auth/start/install/run false,target
  chưa chốt. Chưa có native/plugin/process-kill live proof hoặc SDK writer mở.
  Start SR cần metadata34 mới/M2idle/input kín và lệnh riêng; NP cần pin target/
  APK rồi duyệt install/run. Gate đóng, không tự Auth/device/fixture/Storage.
  SR sau explicit start: [dừng tại contextHTTP200 chưa validated](m3/PROGRESS_M3_SDK_READ_RESULT_20261207.txt),
  đúng A/B/password/getUser,7requests (6Auth/1RPC),11RPC còn lại không chạy;
  own logout204accepted/adminexact34unchanged. SR01PASS/SR02incompleteFAIL/6NOT_RUN,
  chưa rootcause; không Authretry tự động. Gate đóng, oldledger25/3 giữ nguyên.
  Native có oracle offline35events/12tests/174PythonPASS; [targetAPI35 đề xuất](m3/PROGRESS_M3_NATIVE_TARGET_PROPOSAL_20261207.json)
  chưa tạo AVD/capture driver/install/run. Model validation không là NP runtimePASS.
  Đã xây [chẩn đoán context offline](m3/PROGRESS_M3_CONTEXT_DIAGNOSTICS_20261207.txt):
  31 test synthetic qua SDK thật/loopback; enum-only phân biệt wire/calendar,
  scope/dispose và runner UTC/version/expiry. Chưa tích hợp live; không Auth lại.
  Source246 và bằng chứng SR cũ giữ nguyên; nguyên nhân cũ chưa xác định. Bước
  tiếp theo: tích hợp/review trong runner/capsule riêng offline trước khi xin
  duyệt start Auth mới. Gate đóng, không fixture/Storage/device, M3PARTIAL.
  Đã [tích hợp runner chẩn đoán riêng offline](m3/PROGRESS_M3_SDK_READ_DIAGNOSTIC_REVIEW_20261207.txt):
  cùng A/B M2 và18request; thêm quan sát trên2response context, không RPC phụ.
  Parent kiểm schema/binding và giữ strict finalizer; synthetic không là livePASS.
  Manifest riêng live/start=false; parent/child fail trước input/marker/Auth.
  Chưa Auth lại/fixture/Storage/device; oldsource246/SR/ledger giữ nguyên. Muốn
  start thật cần owner duyệt riêng, M2idle, metadata34 mới và input kín tại local.
  Owner đã [duyệt one-shot diagnostic start](m3/PROGRESS_M3_SDK_READ_DIAGNOSTIC_START_20261207.json),
  xác nhận M2idle; metadata mới exact34/Storage0 đạt, terminal nhập kín đã mở.
  Chờ kết quả rồi admin postflight; không tự retry, không fixture/Storage/device,
  gate Flutter đóng. Không coi việc mở terminal là livePASS hay nghiệm thu M3.
  One-shot diagnostic đã [dừng SRQ05 với issuedAfterObserverClock](m3/PROGRESS_M3_SDK_READ_DIAGNOSTIC_RESULT_20261207.txt):
  đúng A/B200,contextHTTP200/SDKrejected,7requests/11RPC chưa gửi; ownlogout204.
  Admin postflight exact34/Storage0 giữ nguyên. Chưa đo clock offset, không áp
  chẩn đoán mới cho SR cũ. Chưa có PASS, chưa retry/clock/TTL/JWT/gate changes.
  Bước tiếp theo chỉ là đề xuất chẩn đoán thời gian có giới hạn, cần chốt riêng.
  Đã chuẩn bị [đề xuất đo lệch thời gian](m3/PROGRESS_M3_CLOCK_DIAGNOSTIC_PROPOSAL_20261207.txt)
  và [manifest](m3/PROGRESS_M3_CLOCK_DIAGNOSTIC_MANIFEST_20261207.json) chờ owner duyệt:
  tối đa3clockSELECT+2snapshot metadata+2project reads; không AppAuth/SDK RPC.
  Cùng Windows/Dart host, bracket wall/monotonic, báo khoảng có tính độ trễ;
  chứa0 => chưa kết luận.18case synthetic đạt; helper/controller chưa xây,
  chưa live probe, chưa chỉnh clock/TTL/fixture/Storage/gate. Giữ source262/246,
  các run đã tiêu thụ và ledger cũ; không suy nguyên nhân SR cũ từ probe sau.
  Owner đã duyệt kế hoạch và [build helper/controller offline](m3/PROGRESS_M3_CLOCK_BUILD_REVIEW_20261207.txt),
  vẫn cấm đo DEV/Auth. Helper DartVM local ghi flush/ACK và giữ PID/instance/ticks;
  controller/bridge kiểm thứ tự/ngân sách, timeout mơ hồ không tự hậu kiểm/retry.
  11Dart+20Python+10bridge mới đạt; fullFlutter1165PASS/22SKIP,Python213PASS,
  Node10PASS,format/analyze/Web đạt; capture local mang nhãn synthetic, chưa đo
  server. Capsule riêng282pin, approved271/consumed262/246 nguyên; gate false,
  measurement/start=false, run_id null. Cần owner duyệt start đo riêng mới được
  lấy metadata mới/đo 3mẫu; không mở Auth/clock/TTL/fixture/Storage/device scope.
  Owner đã duyệt clock start nhưng [lượt dừng trước CP01 dispatch](m3/PROGRESS_M3_CLOCK_RESULT_20261207.txt):
  adapter host đưa CRLF, controller LF nên exact SQL guard chặn; không có clock
  query/sample nào.0Auth,2metadataSELECT+2project reads; external postflight
  exact34/Storage0 giữ nguyên. Raw POSTFLIGHT_PENDING được giữ, assessment riêng
  công khai hậu kiểm ngoài controller/concurrent. Chưa đo offset, không tự retry.
  Đề xuất tiếp: sửa/review adapter chuẩn hóa cùng controller offline rồi mới
  duyệt run mới; giữ consumed283 và old271/262/246/gate, không clock/TTL/fixture/Storage.
  Đã [sửa/review adapter riêng offline](m3/PROGRESS_M3_CLOCK_ADAPTER_REVIEW_20261207.txt):
  loader Node .mjs ghim raw hash rồi đổi CRLF/CR->LF đúng Python, giữ nguyên file
  SQL/guard/clock. Kiểm host thật bắt và sửa byte-view khác realm; regression
  dùng Node loader thật xuyên bridge/controller/Dart IPC, không lấy expected
  query từ Python.16Node+5Python mới đạt; fullFlutter1165/22,Python218,Node26PASS.
  Capsule294 giữ consumed283 và old271/262/246; entry mới live/start=false,run_id
  null, không dùng lại claim/BEFORE cũ. Chưa DEV/Auth/clock/TTL/fixture/Storage;
  cần start mới được owner duyệt riêng trước phép đo, gate Flutter vẫn đóng.
  Lượt mới [đã đo3mẫu và hậu kiểm bình thường](m3/PROGRESS_M3_CLOCK_ADAPTER_RESULT_20261207.txt):
  7call đúng thứ tự/ngân sách,exit0,exact34/Storage0 giữ nguyên. Các khoảng có
  pad100ms đều chứa0 => INCONCLUSIVE; không phải kết luận clock đồng bộ hay offset
  chính xác. Source295 và mọi claim cũ giữ nguyên; không đo thêm/auto retry, không
  Auth/clock/TTL/fixture/Storage/gate change. M3/SDK/SR chưa được nghiệm thu thêm.
  Đã [phân tích issued-time offline](m3/PROGRESS_M3_ISSUED_TIME_PROPOSAL_20261207.txt):
  14ca SDK/parser đạt; candidate observer chưa chỉ ra clock/nhánh riêng của SDK.
  Không đo DEV/Auth lại hay sửa clock/TTL/gate; ba mẫu cũ vẫn INCONCLUSIVE.
  [Manifest mới chỉ là đề xuất](m3/PROGRESS_M3_ISSUED_TIME_MANIFEST_20261207.json):
  owner đã duyệt B1; giữ nguyên manifest đề xuất và ghi quyết định ở hồ sơ mới.
  Đã [xây/review B1 offline](m3/PROGRESS_M3_ISSUED_TIME_BUILD_REVIEW_20261207.txt):
  38ca mới, fullFlutter1203/22,Python248,Node26 đạt; launcher xuyên SDK/validator/
  controller5bước với admin giả lập đạt.311source/92bằng chứng/3tool giữ nguyên.
  B2 cần gói production entry/start/metadata/credentials kín riêng để duyệt,
  dự kiến chỉ A/3Auth+1context và4admin reads, giữ B/M2; không chỉ bật flag cũ.
  Đã [chuẩn bị/review gói B2 riêng](m3/PROGRESS_M3_ISSUED_TIME_B2_REVIEW_20261207.txt),
  [manifest chờ duyệt](m3/PROGRESS_M3_ISSUED_TIME_B2_MANIFEST_20261207.json): private
  permit/own-PID/one-shot, ledger4admin slots, đề xuất thêm bool emailA↔UIDA trong
  chính2SELECT, không trả email thật. Full serialFlutter1242/23,Python273,Node26,
  format/analyze/Web đạt;325pin/122bằng chứng/4tool khớp. Lượt song song timeout600s
  còn chưa rõ nguyên nhân, widget cô lập17PASS; giữ nguyên UI và mọi bằng chứng.
  Chưa có B2_START/live root/claim; owner phải duyệt manifest/M2 idle trước khi
  lấy metadata DEV mới và mở terminal nhập kín. B2 và M3 chưa nghiệm thu thêm.
  Owner đã duyệt start/M2 idle nhưng [lượt B2 dừng vì ghi frame local lỗi](m3/PROGRESS_M3_ISSUED_TIME_B2_PREFLIGHT_STOP_20261207.txt):
  1project read,0SQL/0Auth; Node writer reset chưa được kiểm tra trước accept nên
  guard khóa root. Phản hồi project đã phục hồi từ audit local, không gọi lại DEV.
  Chưa terminal/credentials/Auth claim; giữ nguyên khóa và bằng chứng. Cần packet
  phục hồi/lượt mới được review và owner duyệt riêng; không tự thử lại.
  Chưa live activation/claim/terminal hay Auth/DEV/settings/fixture/Storage;
  gate đóng, nguyên nhân cũ chưa chốt, M3 vẫn PARTIAL.
  [Handoff](handoff/NOURA_M3_HANDOFF_20261206.txt) giữ baseline lịch sử.
- **Mục tiêu:** goal phase, cân nặng/một số đo, ảnh riêng tư và so sánh hai mốc.
- **Phạm vi:** phase theo ngày, cân nặng/vòng eo đề xuất, sửa/xóa, upload/chọn hai
  ảnh có ngày và quyền owner; không phân tích cơ/mỡ, căn khung nâng cao/timelapse.
- **Đầu ra:** luồng progress liên kết date/phase và private storage có quyền/hạn URL.
- **Hoàn thành:** AC-P1–AC-P3 cùng AC-S1/S3 liên quan đạt; thiếu ảnh/một mốc không
  sinh delta giả; denied B/anon và TTL/xóa ảnh được kiểm chứng thực tế.
- **Phụ thuộc:** nền M0/M1 và Q5 số đo/phase/timezone; có thể song song chuẩn bị
  thiết kế/fixture với M2, tích hợp storage sau review/phạm vi thao tác thích hợp.
- **Rủi ro:** lộ ảnh/URL, ngày/phase lệch, dữ liệu cũ bị thay; ảnh là dữ liệu riêng
  tư nên không cắt gate quyền/xóa để giữ lịch.
- **Minh chứng:** expected delta, metadata ảnh tổng hợp, quyền owner/anon/TTL/xóa,
  native compare hai mốc và danh mục dữ liệu/retention công bố; không lưu ảnh thật
  vào repo/log để làm chứng cứ.

### M4 — Progress Review xuyên Nutrition/Workout/Progress

- **Trạng thái:** PLANNED, không phải dashboard workflow AI đã có.
- **Mục tiêu:** một bộ lọc cho bản tổng hợp đa chiều có thể tái hiện.
- **Phạm vi:** tổng/coverage nutrition, workout/PR/volume, đầu-cuối metrics và
  ảnh đúng phase/date range, dữ liệu thiếu và giới hạn diễn giải; backend xác định.
- **Đầu ra:** read model/API và màn Review thống nhất, fixture đủ/thiếu dữ liệu
  có đáp án, bảng truy vết từng con số về nguồn và denominator.
- **Hoàn thành:** AC-R1–AC-R3 và AC-S1/S2 liên quan đạt; cả 6 kịch bản xuyên miền
  khớp expected. Không cần AI chạy hay timelapse để chứng minh bản tổng hợp này.
- **Phụ thuộc:** M1, M2, M3 đủ hợp đồng/dữ liệu và Q5 ranh giới ngày/phase.
- **Rủi ro:** trộn owner/ngày, trung bình có mẫu số sai, coi missing là zero hoặc
  suy ra nhân quả; giải quyết trong nghiệp vụ, không nhờ prompt LLM che sai số.
- **Minh chứng:** dataset/version, query/filter/expected/actual, ảnh tổng hợp đúng
  khoảng, test missing/cross-user và đối chiếu Review với từng màn module.

### M5 — AI READ–ANALYZE–ACT tích hợp

- **Trạng thái:** PLANNED; workflow developer/reviewer không phải AI sản phẩm.
- **Mục tiêu:** hỏi dữ liệu thật, hiểu Review và thực hiện một số thao tác có xác nhận.
- **Phạm vi:** công cụ đọc owner-scoped; giải thích M4; ba ACT đề xuất ở AC-A3,
  preview/chỉnh/xác nhận/hủy, backend validation/idempotency/receipt và fallback.
- **Đầu ra:** allowlist/tool schemas, luồng UI xác nhận, benchmark/log đã che dữ
  liệu nhạy cảm, ma trận kết quả/an toàn theo loại ACT.
- **Hoàn thành:** AC-A1–AC-A3 và AC-S1/S2 liên quan đạt trên bộ benchmark công bố;
  0 mutation trước confirm/cancel, đúng 1 khi confirm hợp lệ, không ghi trùng.
  LLM không tính/kiểm quyền/lưu, ghi tay vẫn hoạt động khi AI lỗi/quota.
- **Phụ thuộc:** M4 và đường ghi đã xác minh ở M1–M3, Q5 tập ACT/Q6 protocol,
  endpoint LLM server-side và ngân sách/truy cập được chốt cho tác vụ tương lai.
- **Rủi ro:** thiếu quota/API, hallucination, stale preview, timeout không rõ kết
  quả; giới hạn tool, hỏi lại/từ chối an toàn, không tự mua credits hoặc đổi quyền.
- **Minh chứng:** model/prompt/tool version, input→tool output→answer đã che dữ
  liệu, benchmark READ/ANALYZE, ledger/receipt và ca edit/cancel/duplicate/denied.

### M6 — Kiểm thử, đánh giá và hoàn thiện hồ sơ

- **Trạng thái:** PLANNED; hồ sơ được viết dần từ M0, chưa có kết quả đánh giá mới.
- **Mục tiêu:** chứng minh đúng/tách quyền/dùng được và bảo vệ đóng góp xuyên miền.
- **Phạm vi:** regression, native end-to-end/restart, permission/storage/AI safety,
  performance/usability, sửa lỗi, báo cáo/hướng dẫn/demo/slide và giới hạn rõ.
- **Đầu ra:** release candidate có provenance, ma trận AC→test→bằng chứng,
  báo cáo đo thực tế, tài liệu triển khai/người dùng và hồ sơ bảo vệ.
- **Hoàn thành:** AC-S1–AC-S3 và AC-E1–AC-E3 đạt theo scope/version đã chốt;
  lỗi chưa đạt có quyết định xử lý, không sửa lịch sử test để gắn PASS.
- **Phụ thuộc:** M1–M5 đủ luồng, Q1 deadline/capacity, Q2 độ bao phủ học thuật,
  Q6 người đánh giá; release/apply thật là thao tác riêng, không do roadmap cấp quyền.
- **Rủi ro:** tuyển người muộn, thiếu thời gian sửa lỗi, lời hứa hoàn thành giả;
  dành ít nhất 2 tuần validation/hồ sơ cộng buffer, viết/test theo từng milestone.
- **Minh chứng:** version/build/environment, test reports, measured p50/p95/SUS,
  consent/ẩn danh người thử, danh sách giới hạn và demo 3 miền+Review+AI xác nhận.

## Khung thời gian hiện hành — 08–15/12/2026

Dùng bảng ngày/đầu ra/phụ thuộc tại [DELIVERY_PLAN_20261215.md](DELIVERY_PLAN_20261215.md).
Giờ làm thực/ngày chưa xác nhận;7ngày rủi ro cao, không phải cam kết chắc chắn.
Review contract/fixture/UI và hồ sơ có thể chuẩn bị song song M3; nghiệm thu thật
vẫn phụ thuộc app/backend. Không dùng giả định18–22h/tuần của lịch cũ cho hạn mới.

<details>
<summary>Lịch 13 tuần cũ — hết hiệu lực theo quyết định08/12, giữ để truy vết</summary>

## Khung thời gian dự kiến và năng lực

**Giả định chưa được xác nhận:** bắt đầu tuần 30/11/2026, một người phụ trách
có 18–22 giờ tập trung/tuần, AI hỗ trợ nhưng review và tích hợp vẫn tốn thời gian;
truy cập và Q3/Q4 giải quyết trong tuần M0, không phải xây lại auth/DB từ đầu.
Tới30/11, Q3/Q4 và tập dev6 đã được giải quyết; phần quyền hai tài khoản và
ma trận runtime còn đang đóng, không tự chuyển thời gian tiết kiệm thành cam kết.
Lịch học/ngày nghỉ và thời lượng thực chưa đo. Khung 13 tuần (~234–286 giờ,
gồm buffer) là ước lượng, không phải lịch nộp chắc chắn hay cam kết hoàn thành.
Đây là dự báo phần còn lại từ baseline đã có, không sửa lịch 14 tuần tương đối
trong đề cương gốc hay tuyên bố các tuần học thuật trước đó đã hoàn thành.

| Mốc | Cửa sổ giả định | Ghi chú năng lực/phụ thuộc |
|---|---|---|
| M0 | 30/11–06/12/2026 | Xác minh/chốt gate; thiết kế/fixture/hồ sơ có thể làm lúc chờ truy cập |
| M1 | 07–20/12/2026 | Nutrition app chính, đọc rồi ghi theo gate |
| M2 | 21/12/2026–03/01/2027 | Workout cơ bản trên nền M1 |
| M3 | 28/12/2026–17/01/2027 | Tuần đầu chỉ thiết kế/fixture song song M2 trong cùng quỹ giờ; runtime chính 04–17/01 |
| M4 | 18–24/01/2027 | Review sau đủ dữ liệu/hợp đồng M1–M3 |
| M5 | 25/01–07/02/2027 | AI tích hợp và ca an toàn trên Review/đường ghi đã có |
| M6 | 08–21/02/2027 | 2 tuần đo/kiểm thử/sửa lỗi/hồ sơ; tài liệu/permission tests đã làm dần trước đó |
| Buffer | 22–28/02/2027 | 1 tuần cho gate trễ, lỗi tích hợp, bảo vệ; không gán feature mới vào buffer |

Khung này chỉ phù hợp nếu hạn thật ở **cuối tháng 2**. Nếu hạn trước 21/02,
hoặc trước khi buffer kết thúc, không coi khung hiện tại là khả thi mặc định:
chốt ngày ngay với GVHD, tính ngược ≥2 tuần đánh giá và buffer, đo lại capacity,
giảm độ sâu/tập ACT/số chỉ số theo Q2/Q5; **không tự bỏ Nutrition, Workout,
Progress, AI hay Progress Review**. Không hứa ngày xong khi thiếu đầu vào.

Đường găng là truy cập/hợp đồng M0 → M1 → phần dài hơn của M2/M3 → M4 → M5 → M6.
Song song an toàn: thiết kế ERD/tool schema/fixture không phụ thuộc dữ liệu thật,
viết báo cáo/test case, review dữ liệu theo gate và tuyển người thử sớm. Không
coi thêm phiên AI là thêm một lập trình viên độc lập với giờ tích hợp miễn phí.


</details>

## Blocker và cách cập nhật tiến độ

- NativeA/B/exactsnapshots/RLS/replay/alias/changed-source đã qua phản biện đóng
  M0/M1core. M6 vẫn cần resilience native thật, ảnh/xuất-xóa và đo hiệu năng.
- Q3 đã chốt hợp đồng SQL/SQLite riêng; metadata/food RPC body đã đối chiếu.
  Mâu thuẫn applied-state cũ không chứng minh mọi migration đã đồng nhất.
- Q4 dev6 đã duyệt/import/postflight; canonical40 giữ nguyên, không suy ra quyền
  dữ liệu khác/production. Không chờ catalog lớn để chuẩn bị module khác.
- Lượt audit CLI cuối được ghi BLOCKED do role/quota; trạng thái quota hiện tại
  chưa kiểm tra trong tác vụ tài liệu. Có phản biện riêng REVIEWED cho reader,
  không đổi verdict cũ hay mở lại hardening controller không liên quan.
- Q1 hạn app15/12 đã chốt; ngày bảo vệ/quyển/capacity và Q2/Q6 còn cần xác nhận.
  Q5 đọc approval M3 mới nhất, không đưa rule đã duyệt về nháp. Hằng ngày ghi
  actual/remaining/risk và reforecast; không đổi kế hoạch thành thành tích.

Mỗi mốc lưu source/version, scope dữ liệu, check/reviewer và giới hạn riêng;
dashboard chỉ phản ánh các trạng thái đó. Đợt đối chiếu phạm vi trước chỉ sửa tài liệu: không
code, SQL/migration, data/catalog, runtime config, thiết bị, controller/dependency,
remote state; không commit/push/PR/merge.

<!-- NOURA_HISTORY_START: docs/PLAN.md -->
<details>
<summary>Bản trước đối chiếu phạm vi ngày 29/11/2026 — lưu nguyên văn để truy vết, không điều hành kế hoạch hiện tại</summary>

# Implementation Plan

## Completed: read-only workflow dashboard (requested 2026-11-28, accepted 2026-11-29)

Owner requested the proposed live dashboard. Add a separate local, read-only
observer with project milestones, task/round details, check outcomes and review
feedback from existing records. No runner/protocol change, action endpoint,
dependency installation or cloud publication. Project facts are explicitly
curated and dated in docs/AI_PROJECT_BOARD.json; task execution comes from logs.
Use a dedicated NOURA run directory for future managed tasks so fixture/other
project runs cannot be confused with product progress. Then resume the Android
and backend workstream below. Unchanged controller acceptance remains valid.

## Active next workstream: Android/backend evidence and main-app read slice

Update 2026-11-29: diary read foundation is REVIEWED (five host checks plus an
independent in-chat review), not controller ACCEPTED: final CLI audits remain
BLOCKED on role binding/usage quota. See NUTRITION_DIARY_READ_FOUNDATION_20261129.md.
Owner-selected Pixel_7 API36 is online; existing APK/data preserved, source
provenance unverified. Supabase admin login is needed for live read-only schema
and ACL verification. Next: main-app adapter/provider/Today/Diary UI after the
relevant contract checks, then fresh Android acceptance. Do not redo unchanged
reader/workflow/dashboard work to conceal blocked automation.

Workflow v2 and its first real project document task are ACCEPTED. Follow
[the source-based preflight](ANDROID_BACKEND_PREFLIGHT_20261128.md); the actual
read-only inventory is in docs/ai/evidence/environment-readonly-20261128.json.
The configured remote Auth endpoint responds; live schema/permission evidence
and preservation/provenance for a subsequent Android app update remain unverified. Resolve those relevant
prerequisites, then implement a bounded Today/Diary read slice under the owner's
current project direction. Keep quantity-edit source/snapshot and date-policy
decisions separate from reading existing diary entries. No schema/data mutation,
catalog publication, dependency upgrade or remote delivery is included.
Reopen workflow hardening only on a concrete regression or controller change.
Older completed/historical milestone headings below are not active tasks.

## Completed: AI workflow v2 and thesis reconciliation (2026-11-28)

Owner accepted the takeover audit and authorized starting work. Implement a
bounded developer/reviewer workflow and align plans with the approved
[graduation scope](THESIS_SCOPE_V2.md), approximately February 2027. Preserve the
existing app, calculation/catalog contracts, backend and emulator data. Use a
separate task branch from pilot checkpoint `0f19d0b`.

Deliver strict machine-readable task/report binding, mode/approval/base/scope
checks, separate sessions, deterministic check outcomes, bounded fix rounds,
exclusive writer locking and external checkpoints. Validate negative paths and
exercise a real read-only two-session task. No automatic backlog progression,
merge/push, migrations/import/publication or AVD mutation in this task.

The local catalog pilot below is implemented at `0f19d0b`; its manual Android
acceptance remains pending. Older headings below record previous work, not
additional active tasks. `docs/ai/CURRENT_TASK.json` governs runner execution;
the owner's latest direct scope decision remains the source of authorization.

Workflow acceptance is recorded in docs/ai/QA_WORKFLOW_V2_20261128.md.
Next bounded workstream: verify the existing emulator target and live/backend
contract evidence before nutrition integration in the main app. No migration,
reset, catalog import/publication or remote delivery is implied.

## Current task: local catalog pilot v1 (2026-11-07)

Owner approved the versioned [local debug contract](FOOD_CATALOG_LOCAL_PILOT_V1.md)
for exactly c01-c40 / `4d3c-reviewed-v1`. Connect only the Android debug SQLite
host; preserve the six-fixture A prototype and saved diary snapshots. Keep
manifest/evidence/lifecycle unchanged. C-import and E remain separate approvals;
no SQL, Supabase, migration execution, publication or production integration.
Earlier pending local-pilot statements below are historical, not this scope.
Owner additionally authorized catalog failure/retry hardening, fresh validation
and one local commit on `feat/local-catalog-pilot-v1`; no remote delivery.
Manual Android pilot acceptance remains a separate gate on a safe target.

## Current correction: checkout-verification v2.1 (2026-11-06)

Owner approved a versioned checkout compatibility contract after PR #28 at
`3cf0c7947bf939b7cebd6fdbf3ce5c27f7746771`. Branch:
`fix/food-baseline-checkout-v2-1`. Keep baseline v2/raw pins and all data intact;
explicitly select v2.1 using a reference-bound sidecar, compare exact LF/CRLF
representations, and retain binary exact-only behavior. Add production CLI
regressions and raw before/after observations; preserve legacy v2 default.
Implementation and validation are recorded in STATUS; independent audit must
precede any delivery. No push/PR/merge, import, Supabase or Android actions.
The Android date correction below is retained as historical milestone context.

## Current correction: Android B date picker (2026-10-29)

Fix independent audit blocker from `e59e30f` without changing the approved
creation/move window or snapshot/storage contract. Explain an invalid historical
new-log date, require user confirmation of a valid date, preserve historical
edits, and cover the 365-day boundaries. See [correction report](FOOD_LOGGING_ANDROID_B_DATE_CORRECTION.md).
A new independent audit is required before B acceptance. No Android app data
may be cleared/replaced to run validation; C/E remain separate unauthorized gates.

## Current acceptance target: Android food logging B (2026-10-29)

Owner now requires Android for vertical slice B. Web remains a development and
regression tool and cannot establish B acceptance. Preserve prototype A at
`d774f6d`; do not redo A or expand dataset research. See the concise
[Android inventory/approval plan](FOOD_LOGGING_ANDROID_B_PLAN.md).

Owner approved the exact SQLite stack (including sqlite3 3.5.2 compatibility
pin) and one fixed offline development profile. Implementation isolates the
SQLite adapter from domain/catalog; schema/snapshot v1 preserve historical basis.
Actual Pixel_7 API36 UI create/restart/edit/restart evidence exists in the
[B report](FOOD_LOGGING_ANDROID_B_REPORT.md). Existing tools sufficed; no Android
tooling installation/upgrade/license acceptance or machine change authorized.

A remains the original memory prototype. B is the approved single-profile
Android development slice; real authenticated accounts remain out of scope.
C/catalog import and E/production release require separate approval and gates.
Older Web/storage proposals below are historical, not the current implementation.

## Active task: food logging development A/B (2026-10-29)

Start a separate local branch at strategy-v2 checkpoint `85e1565`; that dataset
milestone is finished and its tools are preserved outside the critical path.
The user now authorizes a development-only food logging prototype and, subject
to storage approval and actual restart verification, a local durable vertical
slice. [Gate audit](FOOD_LOGGING_DEV_GATE_AUDIT.md) precedes UI work.

A uses six historical starter fixture records with explicit raw/cooked identity,
exact per-100-g calculation, meal/date, snapshot diary CRUD, confirmation,
loading/empty/error and injected catalog/diary boundaries. Normal main.dart and
production catalog remain untouched. B is not complete: storage dependency /
privacy decision is pending owner approval, and actual browser interaction was
blocked by unavailable browser access and Chrome app approval timeout. No local
persistence, real account security or restart durability is claimed for A.
See [development report](FOOD_LOGGING_DEV_REPORT.md) for validation and blockers.
C (catalog pilot/import) and production release E remain separately gated;
this task authorizes neither. Historical strategy-v2 entries below remain
checkpoint history, not additional active dataset work.

## Active milestone: food dataset strategy v2 (2026-10-29)

Implement `food-data-v2.0` draft preparation and exception screening under
[FOOD_DATA_POLICY_V2.md](FOOD_DATA_POLICY_V2.md). Preserve 4C5 HEAD `83eee3c`
and its nine unmerged commits above remote master `cd0141b`; this branch is a
new descendant, not evidence that 4C5 merged. Historical 4C1?4C5 entries below
retain their milestone context. Future sequential research of c51?c60 is not
the active milestone.

Propose superseding the six-batch/exact-60 population prerequisite with an
owner-selected useful snapshot; activation remains PENDING owner. Retain
atomic approved snapshots, evidence integrity, ID non-reuse, full-catalog
normalized/semantic audit and independent publication/import gates. Existing
v1 batch validators and accepted records remain unchanged. Draft A/B/C never
approves a manifest item. Gram-only and selectable B require a separately
approved versioned next contract; default-portion policy remains binding.

Deliver policy diff, 23-file immutable baseline, explicit-path offline pipeline,
TEST ONLY and 50-record shadow comparison, c51?c60 shortlist and approximate
100-item priority hypotheses. See [FOOD_DATA_PRIORITY_V2.md](FOOD_DATA_PRIORITY_V2.md).
No population, review promotion, UI, SQL, import, Supabase, push or merge.

Timeline assumes one developer through November 2026. Do not advance until the
active milestone's acceptance criteria and validation pass. Unless explicitly
expanded, validation is `dart format --set-exit-if-changed .`, `flutter analyze`,
`flutter test`, and `flutter build web`.

## 0. Repository and specification foundation

- **Goal:** Establish a safe, reproducible Flutter baseline and authoritative scope.
- **Status:** Completed.

## 1. Design system, reusable components, and app shell

- **Goal:** Implement approved tokens, accessible reusable UI, responsive frame, and shell navigation.
- **Status:** Completed.

## 2. Nutrition MVP onboarding and Daily Plan Calculator v2

- **Goal:** Implement Welcome, two-family nutrition goals, Body, Activity/resistance context, deterministic Daily Plan v2, and presentation-only email auth routes.
- **Boundaries:** Local in-memory state only; no guest completion, Supabase, credential handling, food logging, workout tracking, or future-module runtime placeholders.
- **Status:** Completed on `feat/milestone-2-onboarding` after the Product Model Review Patch.

## 3. Supabase authentication and profile/plan persistence

- **Goal:** Connect Email Sign Up/Sign In, securely persist profile and Daily Plan, and mark onboarding complete only after successful authenticated persistence.
- **3A project provisioning:** Completed outside the app; `noura-dev` exists in Singapore with Email and Confirm Email enabled. No key is stored in Git.
- **3B schema and RLS design:** Implemented on `feat/milestone-3-supabase-schema`. The canonical migration, constraints, triggers, RLS policies, grants, and manual security plan are review artifacts only.
- **3B review/apply/runtime RLS verification:** Completed manually. Trigger creation, 21/21 postflight checks, two-user isolation, and cascade cleanup passed.
- **3C Flutter authentication/persistence integration:** Completed on `feat/milestone-3-auth-persistence`: email/password auth, signup OTP, session routing, gateway abstractions, and transactional RPC client. The initial RPC application passed 9/9 preflight and 12/12 postflight; the hardening migration passed 10/10 preflight, applied successfully, and passed 10/10 postflight. Transaction-based runtime idempotency verification passed and rolled back its test changes. The real development Flutter/Mailtrap signup, OTP, atomic persistence, Today navigation, plan/database match, and session-restoration run passed without a Welcome flash or Flutter exception.
- **Boundaries:** No automated/CLI remote SQL execution, Supabase CLI link, account reset/deletion, password reset, social/magic-link auth, production SMTP/domain claim, or future activity modules in 3C.

## 4. Food logging and nutrition database

- **Goal:** Add verified/curated food search, servings, user-created foods, diary CRUD, and deterministic summaries.
- **Dependencies:** Milestone 3 ownership/security and approved data sources.
- **4A product and data design:** Completed on
  `feat/milestone-4-food-logging`. Defines meal/date policy, separate catalog and
  private-food domains, immutable snapshots, search/logging flows, provenance,
  security/write boundaries, draft contracts, and 4B-4D acceptance gates. The
  product review finalizes the 365-day/timezone envelope, `consumed_time`,
  Vietnamese-source licensing, pre-4C manifest, and confirmation-only delete
  policies. No runtime, migration, dependency, or catalog import is included.
- **4B1 schema foundation:** Implemented on
  `feat/milestone-4b-food-schema` as one forward-only, applied and verified
  migration with
  eight empty tables, constraints, indexes, normalization/updated-at triggers,
  SELECT-only grants/RLS, a server-only idempotency ledger, and static tests. No
  client mutation path, catalog seed, remote apply, or runtime claim is included.
- **4B2a search and custom-food lifecycle:** Implemented on
  `feat/milestone-4b-food-rpcs` as an applied and verified migration with
  authenticated
  bounded search, owner-only custom-food save/archive, optimistic versions,
  semantic no-ops, pre-lock normalized-text validation, source-neutral ranking,
  and receipt-backed replay. Its corrective stale-conflict migration, sequential
  and concurrency runtime scopes, and cleanup were separately verified.
- **4B2b food-log mutations and runtime security:** Completed, applied, and
  verified. The trusted create/update/delete RPCs enforce authoritative snapshots,
  date/meal validation, owner isolation, idempotency, and optimistic versions.
  Sequential and concurrency runtime scopes passed and cleanup was verified.
- **4C curated catalog and search:** Local curation is in progress. The
  versioned Git manifest is the authoritative curation/audit record and now
  contains 40 reviewed but unpublished starter items in
  `4d3c-reviewed-v1`; catalog status remains `curation`. It is structurally
  valid but not approved, import-ready, or release-ready. The broader
  approximate 100-item 40/30/30 targets, reviewed aliases and portions, import
  tooling, and deterministic search fixtures remain future work. Each
  source/review outcome is an import gate; NIN/FAO remain cross-check candidates
  unless explicit reuse permission is confirmed. Only a future release-ready
  manifest may reach a separately reviewed renderer.
- **4C1 coverage taxonomy and evidence contract:** Implemented locally on
  `feat/milestone-4c1-coverage-contract`. It prospectively defines objective
  coverage semantics, preserves the current 40 assignments, and freezes a
  six-batch `c41`-`c100` research allocation of 7 fitness/basic, 23 Western,
  and 30 Vietnamese candidates. Closed candidate, source-selection, recipe,
  and manufacturer-label schemas define future evidence without selecting any
  food, source record, nutrient, alias, portion, recipe instance, or product.
  Further evidence population, the final global collision audit, atomic manifest population,
  owner review, aliases, portions, approval/publication, renderer/SQL, Supabase,
  and Flutter remain separately gated.
- **4C2a expansion candidate batch 01:** The owner accepted ten candidate
  identities and discovery groups for research progression only: `c41`-`c47`
  fitness/basic and `c48`-`c50` Western. The candidate-only ledger records
  full-current-catalog name and semantic review and separate cultural evidence
  for cheddar, butter croissant, and plain commercial shortbread. At that
  candidate-only stage, source selection, nutrient curation, aliases, portions,
  recipes/products, manifest population, publication, import, and release
  remained later gates.
- **4C2b source-selection evidence contract:** Version the historical v1
  source schema as a preserved contract and require v2 for future expansion
  selections. V2 makes candidate/key bindings, rejected alternatives,
  nutrient-identifier presence without amounts, preparation/edible-basis
  dispositions, risks, and separate source/batch reviews executable. This
  historical contract-only slice selected no real source: batch-01 source
  coverage was 0/10 at that stage;
  nutrient curation and manifest population remain later gates.
- **4C2c expansion source research batch 01:** Ten of ten candidate identities
  are accepted; source research for `c41`-`c50` is complete against the pinned
  Foundation and SR Legacy archives under v2. The ten selected USDA records,
  archive/provenance evidence, 30 rejected alternatives, nutrient-ID presence,
  preparation/edible-basis dispositions, and unresolved risks are recorded.
  All ten source reviews and the batch review were accepted by `project_owner`
  at `2026-10-11T17:40:00Z`: accepted source coverage is 10/10. All ten
  dispositions remain `acceptable_unspecified`; source acceptance does not
  approve nutrient amounts, canonical energy selection (including the `c44`/
  `c45` dual 2047/2048 evidence), aliases, portions, unresolved material or
  formulation details, or manifest population. After merge, the next logical
  stage is separately reviewed nutrient-amount curation for `c41`-`c50`, not
  another source acceptance or manifest population. The 40 reviewed manifest
  items and 23/10/7 coverage are unchanged; `c41`-`c50` are not manifest
  foods and release remains NOT_READY. Publication/import readiness, SQL or
  migrations, database import, deployment, Supabase access, and Flutter food
  implementation remain separately gated.
- **4C3 expansion nutrient-curation contract:** Define a separate closed
  `noura.expansion_nutrient_curation.v1` schema, validator, and explicit-path
  CLI for the complete c41-c50 batch. Bind the 10/10 accepted candidates and
  10/10 accepted source-v2 entries, preserve unresolved source constraints,
  and test exact decimals and the explicitly extended energy/zero policies
  with TEST ONLY amounts. At that contract-only stage, production nutrient
  curation was 0/10 and expansion manifest population was 0. The following
  stage was a separately audited production nutrient batch, not immediate
  manifest population; no import, deployment, or Supabase access was authorized.
- **4C4 expansion nutrient evidence batch 01:** Record all ten c41-c50
  per-100-g nutrient entries from the pinned USDA archives under the merged
  4C3.v1 contract. Candidate identities and source selections remain 10/10
  accepted; all 10 nutrient entries and 42 retained rows are independently
  audited and accepted by `project_owner`. Unresolved source risks and
  `acceptable_unspecified` dispositions carry forward. Expansion manifest
  items remain 0, the original 40-item curation manifest remains NOT_READY,
  and aliases, portions, publication, import, and Supabase deployment remain
  unapproved. Manifest-entry preparation and review remain gated by all six
  accepted expansion evidence batches and a global collision audit.
- **4C5 lean expansion evidence workflow:** Provide an archive-pinned,
  read-only draft and exception report for later accepted source batches.
  Record c51-c60 Western identities, cultural support, preparation/edible
  boundaries and collision judgments in an owner-reviewed candidate-only
  ledger and owner decision matrix. Reverify the generator against the
  accepted c41-c50 batch; c51-c60 nutrient output is blocked until accepted source-v2
  evidence exists. Screen source-v2 leads against the pinned Foundation
  and SR Legacy archives, including competing records, pastry/salt
  uncertainty and recipe ingredient/yield gaps, without accepting a source.
  The owner accepted all ten bilingual identities and preparation/edible
  boundaries for research, renamed c56 without a topping-absence claim,
  required a governed recipe for c55 pastry, and left c58 surface salt
  unspecified. The read-only archive screen records exact identity and
  nutrient/row identifiers for 22 screened records but creates zero
  source-v2 proposals. The narrow v2 amendment now binds the key from
  structured candidate fields without changing the schema or accepted
  c41-c50 evidence. The existing pending recipe representation still
  needs genuine governed recipe identities, hashes and license reviews.
  The batch-02 evidence matrix finds two conditional generic research leads
  (c56 and c58), no exact archive substitute for the eight governed-recipe
  routes, and no production-valid partial source batch under ten-candidate
  closure.
  Obtain accepted ingredient pins and measured batch yields before
  recipe evidence can be finalized. Candidate acceptance does not approve
  any source, nutrient, portion or manifest item.
  Keep the canonical 40-item manifest unchanged, with
  expansion population deferred to a separate atomic 60-item milestone after
  all six accepted batches and global collision clearance.
- **4D Flutter manual logging and diary:** Not started. Implement catalog/custom
  search, portion/grams selection, Meal 1-8/Snack, diary CRUD, snapshot totals,
  failure states, accessibility, responsiveness, and offline-safe retry behavior.
- **4D3a-c USDA evidence and starter-manifest curation:** 4D3a established the
  approved policy and closed local validator; 4D3b captured exact evidence from
  the two pinned USDA archives; 4D3c records 40/40 nutrient entries as
  reviewed/accepted and atomically populated 40 manifest items. The separate 4C
  owner review now marks all 40 items reviewed without publishing them. Coverage
  is 23 fitness/basic, 10 Vietnamese, and 7 Western discovery labels, with all
  three below target. Aliases and household/default portions remain empty;
  direct gram logging is technically supported by the backend contract. The
  manifest has three expected soft-target warnings and
  `releaseReady == false`. Coverage completion, alias and portion review,
  catalog approval, publication/import readiness, renderer/SQL/import work,
  Flutter integration, and Supabase work remain separately gated.
- **Boundaries:** AI image recognition, barcode scanning, recipes, restaurant
  integration, activity-calorie adjustment, and production food API integration
  remain outside Milestone 4.

## 5. AI food recognition

- **Goal:** Add private image upload, server-side Gemini integration, schema validation, food matching, editable review, quotas, and manual fallback.
- **Boundaries:** No client provider key; unconfirmed estimates never enter the diary.
- **Status:** Not started.

## 6. Body progress

- **Goal:** Add weight logging, accessible trends, goal history, and profile recalculation previews.
- **Status:** Not started.

## 7. Activity tracking

- **Goal:** Later add walking/running/cycling records and activity goals as a module separate from nutrition activity level.
- **Status:** Not started; not part of the current MVP patch.

## 8. Strength tracking

- **Goal:** Later add workout logging, training focus, exercise records, personal records, and appropriate progress views.
- **Architecture:** Training focus (general fitness, strength, hypertrophy, muscular endurance) remains distinct from nutrition focus, body-composition subgoal, activity level, and resistance-frequency context.
- **Status:** Not started; not part of the current MVP patch.

## 9. Achievements and progress media

- **Goal:** Later evaluate achievements, progress photos, transformation video, and related privacy/retention requirements.
- **Status:** Not started; no runtime model or storage exists.

## 10. Android tooling, device testing, and release build

- **Goal:** Install/approve Android tooling only at the planned stage, finalize application ID/signing, and validate critical flows on target devices.
- **Status:** Not started; Android tooling intentionally deferred.

## 11. Final QA, accessibility, performance, AI evaluation, and demo

- **Goal:** Complete end-to-end QA, accessibility/performance audits, AI benchmark reporting, privacy review, release notes, and graduation demo preparation.
- **Status:** Not started.

</details>
