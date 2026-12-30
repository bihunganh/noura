# M4 — bridge snapshot/projection M3, 11/12/2026

Receipt tạo bridge giữ làm lịch sử. Review mới sửa validation/read reentry;
mã, hash và kết quả hiện hành ở
[M4_PROGRESS_CAPTURE_REVIEW_20261211.md](M4_PROGRESS_CAPTURE_REVIEW_20261211.md).
Các số 37/198/1079 và hash bên dưới là checkpoint trước review.

Chuẩn bị seam local bằng fixture/doubles, chưa tích hợp hoặc nghiệm thu M4.
Không sửa M3, M1/M2, route/provider/entrypoint/dependency hoặc docs điều hành
chung; không gọi SDK/DEV/Auth/SQL/Storage, tài khoản, emulator, commit/push.
Contract v03 và D1/D2/D4/D5 giữ nguyên; D3 vẫn tạm chưa tính adherence.

Workspace `C:/Users/naru miner/.codex/worktrees/noura-m4-review-20261210/noura`,
branch `feat/m4-review-20261210`, HEAD `baa327057527ba9c3648e0a270e02e3f05b132f7`.
Giữ mọi dirty/untracked; code M4 chưa nằm đủ trong HEAD. Không chép đè cả cây
nguồn khi ghép. Receipt phiên/phase trước lát này giữ nguyên ở
[M4_SESSION_PHASE_REVIEW_20261211.md](M4_SESSION_PHASE_REVIEW_20261211.md).

## File bàn giao và hành vi

- Thêm `lib/features/progress_review/data/progress_review_capture.dart`:
  `captureReviewProgressProjection<State, Scope>` trả `ReviewProgressLease`
  cho `ReviewModulePorts.progressProjection(parent)` hiện có.
- Thêm `test/features/progress_review/progress_review_capture_test.dart`:
  37 unit test về state/scope/snapshot/projection/receipt/parent, A→B→A,
  strict public projection và toàn bộ expected của sáu fixture.
- Thêm tài liệu này; cập nhật pointer và phần M3 của hai tài liệu M4:
  `M4_INTEGRATION_HANDOFF_20261211.md`, `M4_PHASE_TO_SOURCE_MAP_20261211.md`.
  Không sửa ModuleReviewSource, controller, UI, bridge phiên/phase/Workout cũ.
- Log dùng `M4_PROGRESS_CAPTURE_*_20261211.log`; không ghi đè receipt cũ.

Factory nhận getter của state/scope thật, accessor snapshot/readable/owner và
scope predicate. State chỉ được readable khi host map đúng ready/empty; null,
locked/loading/failed không đủ. `ReviewProgressProjectionBinding` bọc chính
M3 projection.read/isCurrent, gắn identity của state và scope đã capture.

`ReviewProgressReadReceipt` phải đến từ lượt đọc gateway đã được xác minh,
gắn **cùng scope object và cùng snapshot object** được giữ vào state M3.
Không chấp nhận snapshot copy dù owner/range/revision giống nhau, hoặc receipt
của scope khác dù cùng owner string. Parent lease phải còn current; snapshot
owner/range phải trùng request Review. Receipt complete false hoặc timestamp
không UTC bị từ chối trước khi capture projection.

Kiểm identity/current trước/sau capture và read projection. False/throw/đổi
state/scope khiến capture bị thu hồi vĩnh viễn; phục hồi flag hoặc trả về cùng
tham chiếu A không hồi sinh capture đã bị phát hiện hết hiệu lực. Cần capture
mới. Parent lease phiên/phase vẫn bảo vệ A→B→A khi host trả lại cùng tham chiếu
M3: bridge phiên/phase tạo epoch mới và loại mọi request cũ.

Factory giữ đúng typed snapshot và loadedAt của receipt, không tạo lại snapshot
từ JSON, không gán DateTime.now lúc mở Review, không thêm TTL hay server-time
claim. Timestamp là observation của lượt đọc đã ghi nhận; không phải DB
last-modified, độ mới bảo đảm hoặc transaction chung M1/M2/M3.

Không viết lại phép tính/JSON M3 trong production. Factory chuyển tiếp read của
projection hiện có; ModuleReviewSource hiện có tiếp tục so strict schema với
typed snapshot + selection bằng ReviewProgress.calculate, ProgressComparison
và progressPhotoPair. Lệch revision/phase/comparison hoặc thêm private URL đều
unavailable cho Progress, không làm mất miền Nutrition/Workout ready cùng lượt.

## Đối chiếu source M3 — chỉ đọc, không sao chép controller

M4 hiện chỉ có bản domain Progress đã pin, không có controller/projection M3.
Vì vậy factory dùng generic State/Scope và callback; không copy controller,
gateway hoặc runtime/provider M3 vào M4 chỉ để import. Test là doubles của
boundary và fixture có sẵn, không phải test SDK/controller M3 thực.

Đã đọc bản nguồn hiện tại, phát hiện gateway SDK đã có; bản đồ cũ thiếu cập nhật
ở điểm này. `SupabaseProgressGateway.read` nhận response, kiểm protocol/nonce/
owner, gọi decodeProgressSnapshot (owner/range/revision, bounded sorted lists),
rồi trả ProgressReadResult(scope,snapshot,calendar). Không chạy các hàm đó.
Public result chưa có complete/count/read observation receipt cho Review.
Calendar.observedAtUtc phục vụ ngữ cảnh lịch, không tự thay receipt snapshot.

`ProgressMediaSnapshotBindings.track` hiện ghi provenance snapshot→scope bằng
Expando sau lượt read thành công; `matches(snapshot,scope)` có thể tái sử dụng
tại host. Nó không tự cung cấp timestamp/completeness của Review. Người tích
hợp vẫn phải giữ receipt đúng read result; không suy từ việc widget đã ready.

Hash các file đọc từ checkout M3 active, tại thời điểm đối chiếu (không phải
nguồn copy hoặc quyền sửa M3; phải kiểm lại nếu M3 đang thay đổi):

| File dưới lib/features/progress/ | SHA-256 |
|---|---|
| application/progress_controller.dart | cddf6bebd64f7a3ebfbbd733d0386d5281654a9f2fff9f5721d68eca78f637b5 |
| application/progress_review_projection.dart | cac4d47bf3f33151bf4cc7b084a6125eade987b89552f741fa1ca9d6c96a299a |
| application/progress_media_host_binding.dart | ecf73ab1abdb0e4e8b4fd87bc8cf4941e98388162d501ed29a3c208245be63b1 |
| application/progress_protocol.dart | ddad7a26c43d694e4331d3cabf729a1371030dc6efa03b48eb2353b60c5a3184 |
| data/supabase_progress_gateway.dart | c35876e9de3b321dbb601ada5455a12314fb7b8fd6aa67bf4d10b63c9e88f674 |

## Người tích hợp cần nối

1. **Receipt producer còn chờ.** Tại lượt đọc gateway thực đã xác minh, giữ
   chính result.scope/result.snapshot; ghi UTC observation khi read trả thành
   công sau validation. Chứng minh complete bằng contract/receipt nguồn, gồm
   đủ phases owner và đủ metric/photo trong range; kiểm truncation/budget nếu
   có. Không chỉ set complete=true từ state.phase. Ràng buộc provenance bằng
   tracking hiện có hoặc receipt tracker của host, và thu hồi theo SDK generation.
   Không có receipt hợp lệ thì giữ Progress unavailable. Lát này chỉ chuẩn bị
   consumer; chưa thêm tracker vào gateway, provider hoặc luồng load M3.
2. **Chuẩn bị state M3.** Dùng session/phase bridge: begin phase trước await,
   M3 selectPhase xác nhận exact id/version/range, compareDates theo ngày/photo
   IDs explicit. Capture sau khi comparison đã ổn định. Những thao tác này đổi
   state object; receipt vẫn phải trỏ đúng snapshot giữ trong state mới. Không
   dựng snapshot/range mới hoặc gọi reload từ factory M4 để khớp selection.
3. **Bọc projection tại ports của host**, theo mẫu dưới đây. Đây là recipe
   chưa được nối vào app, không phải đoạn đã gọi API M3 trong checkout M4:

   ```dart
   return captureReviewProgressProjection<ProgressViewState, ProgressSessionScope>(
     lease: parent,
     currentState: () => m3.state,
     currentScope: currentM3Scope,
     snapshotOf: (state) => state.snapshot,
     isReadableState: (state) =>
         state.phase == ProgressViewPhase.ready ||
         state.phase == ProgressViewPhase.empty,
     ownerOf: (scope) => scope.ownerId,
     scopeIsCurrent: (scope) => scope.isCurrent(),
     receipt: verifiedReadReceiptForCurrentSnapshot,
     captureProjection: (state, scope) {
       final p = ProgressReviewProjection.capture(
         controller: m3,
         currentScope: currentM3Scope,
       );
       return ReviewProgressProjectionBinding(
         state: state, scope: scope,
         read: p.read, isCurrent: () => p.isCurrent,
       );
     },
   );
   ```

   Getter phải trả state/scope thực hiện hành, không cache closure luôn trả
   object cũ. Receipt và projection callbacks phải là evidence/lease thật;
   generic type/tag chỉ kiểm identity, không tự xác thực nguồn hay SDK account.
4. **Lifecycle.** Ports.capture chuyển sang bridge phiên/phase.capture. Host
   gửi raw session/phase/range/photo/source-revoke events ngay vào bridge để
   clear dữ liệu đã render, kể cả khi không còn reads. Factory không subscribe/
   poll hoặc tự clear UI. Parent session false/throw có cơ chế thu hồi đã review;
   source M3 riêng false không thay event invalidation của host. Scope/state A→B→A
   thật phải dùng generation/immutable state mới, không tái sử dụng lease cũ.
5. **Phần còn lại.** Người tích hợp duy nhất nối routes/providers/ports thật,
   giữ lifecycle các module. M1 receipt vẫn thiếu; M2 bridge giữ nguyên. Ảnh
   private do path SDK session M3 phụ trách, factory chỉ đọc metadata. Sau khi
   đủ nguồn thật mới kiểm R01–R06/phase/A→B→A trên cùng APK với màn nguồn và
   ghi build/source pins/actual. Local PASS không phải nghiệm thu M4 hoặc dữ
   liệu thật; không mở scope adherence D3.

## Kiểm thử và hash gói local

37 unit test trực tiếp: same parent/state/scope/snapshot; owner/range/readable;
receipt identity/time/complete; binding tag lệch; thay state/scope lúc capture
hoặc read; false/throw + latch; parent host A→B→A; strict schema errors không
ảnh hưởng siblings; tất cả expected R01–R06. Không sửa fixture JSON hay expected.

| File mới | SHA-256 |
|---|---|
| lib/features/progress_review/data/progress_review_capture.dart | 06b9d0bd900d51dea6b74043b54251912737e143d267bc3b29ca3f0687c08746 |
| test/features/progress_review/progress_review_capture_test.dart | 78330ec9000a0fef0a5579182faac228014fa6ff1d369ff6716b6c3083273fd1 |

| Lệnh thực sự chạy | Kết quả | Log trong docs/m4 |
|---|---|---|
| `flutter test --no-pub test/features/progress_review/progress_review_capture_test.dart --reporter expanded` | 37 PASS, unit | M4_PROGRESS_CAPTURE_DIRECT_20261211.log |
| `flutter test --no-pub test/features/progress_review --reporter expanded` | 198 PASS: 182 unit + 16 widget | M4_PROGRESS_CAPTURE_FOCUSED_20261211.log |
| `dart format --set-exit-if-changed .` | 237 files / 0 changed | M4_PROGRESS_CAPTURE_FORMAT_20261211.log |
| `flutter analyze --no-pub` | No issues | M4_PROGRESS_CAPTURE_ANALYZE_20261211.log |
| `flutter test --no-pub --concurrency=2 --reporter expanded` | 1079 PASS / 19 SKIP, 0 FAIL | M4_PROGRESS_CAPTURE_FULL_20261211.log |
| `flutter build web --no-pub` | Built build/web; Wasm dry run pass | M4_PROGRESS_CAPTURE_WEB_20261211.log |

19 SKIP giữ nguyên: hai live runtime opt-in disabled trong process test, 17 ca
cần SQL fixture không bật. Không chạy live test, query, migration hoặc service.
Full-test chỉ là checkout M4; đây là tự kiểm trong cùng chat, không phải review
độc lập. Web build còn cảnh báo font CupertinoIcons cũ; không sửa dependency.
Entrypoint app chưa mount Review không chứng minh native UI/dữ liệu thật/acceptance.

Kiểm hash: 10/10 source pin v00 và 8/8 owning-source M1/M2 khớp; chi tiết
`M4_PROGRESS_CAPTURE_SOURCE_CHECK_20261211.log`. Fixture JSON giữ SHA-256
`5ffe52cd0f3bffa0b2b6ee390fef5e49ab6bc553f777063ca61f2520aafcf30e`.
629 file Git-visible ngoài feature/test/docs/m4 khớp hash trước/sau, không
thêm/xóa file trong vùng bảo vệ; common dirty docs và Progress M3 copy giữ
nguyên. M3 active chỉ được đọc nguồn; không có thao tác ghi ở checkout đó.
Domain Progress ở M4 và M3 active cùng hash
`0c12eb739984d8aa1a1a792b06105fea4040e2ccae38c01f7c4f695ea5e966f2`;
không sao chép hoặc ghi đè source mới giữa hai checkout.
