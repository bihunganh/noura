# M4 — một lượt chọn goal phase → nguồn module, 11/12/2026

Map lịch sử của lát Workout. Đối chiếu mới nhất và factory M4 snapshot/projection
ở [M4_PROGRESS_CAPTURE_HANDOFF_20261211.md](M4_PROGRESS_CAPTURE_HANDOFF_20261211.md).
M3 hiện đã có gateway SDK/read protocol và snapshot→scope tracking; public result
chưa có receipt observation/completeness cho Review. Lát mới chuẩn bị consumer
cùng state/scope; receipt producer và ghép host vẫn chờ người tích hợp.

Đã đọc gói NOURA_ACCOUNT_HANDOFF_20261211 (00–03 và SOURCE_INDEX), kiểm Git root,
nhánh feat/m4-review-20261210, HEAD baa327057527ba9c3648e0a270e02e3f05b132f7.
14 file code/test khớp checkpoint adapter review v02; không có checkpoint M4 mới
hơn trước lát này. Giữ nguyên dirty/untracked, không dựng lại màn/adapter hiện có.

## Lần theo một thao tác

1. Người dùng bấm phase ở M3 `presentation/widgets/progress_local_panel.dart::_handleSelectPhase` (handler gọi
   `observed.selectPhase(phase.id, phase.version)`).
2. `ProgressController.selectPhase(id, expectedVersion)` lấy phase còn hiệu lực,
   gọi `load(chosen.range)`, kiểm lại epoch/scope/version/range rồi đặt
   `state.selectedPhaseId/selectedPhaseVersion`. Thao tác này clear comparison cũ.
3. **Người tích hợp** clear M4 ngay lúc phase/session thay đổi; sau khi M3 chọn
   thành công, lấy `state.snapshot`, phase đúng ID/version và range. Với hai ngày
   khác nhau, gọi `compareDates(start,end,firstPhotoId,secondPhotoId)` theo lựa chọn
   ảnh explicit trước khi capture projection. Không tự chọn ảnh gần nhất.
4. Tạo `ReviewSelection(owner, phase, expectedPhaseVersion, range, dates, photoIds)`
   và gọi `ReviewController.select`. M4 tạo `ReviewRequest` mới, xóa giá trị cũ,
   đọc ba miền độc lập qua `ModuleReviewSource`. `ReviewModulePorts.capture` phải
   gắn verified owner + current request/session epoch. Cùng owner string chưa đủ.
5. Nối `ProgressReviewPage(controller,choices)` ở route chung do một integrator
   sở hữu. Choices hiện do host cấp; chưa có phase picker/provider/route app thật.

## Đối chiếu trường có/thiếu và người nối

Các đường dẫn module dưới đây được đọc từ checkout M3 active (chỉ đọc) và M4.
M1/M2 reader/gateway được so byte tại hai checkout để tránh dùng giả định từ HEAD.

| Miền / M4 cần | File/hàm nguồn thực tế | Đã có | Thiếu / ai cần nối |
|---|---|---|---|
| M1 ngày, owner, kcal/P/C/F snapshot | `features/nutrition_diary/data/nutrition_diary_reader.dart: NutritionDiaryReader.readDay`; `domain/nutrition_diary_read.dart: NutritionDiarySnapshot.fromRow` | Saved `diary_date`, owner, id, saved nutrient totals; reader kiểm paging/duplicate/session | Integrator cấp một NutritionDiarySession cho cả authenticated generation và source mới cho từng ngày |
| M1 count/revision/loaded-at cho day capture | `data/supabase_nutrition_diary_source.dart: _readSnapshot/readPage`; `application/nutrition_diary_controller.dart: reload` | Exact count được kiểm **nội bộ** `_readSnapshot`, decimal text, immutable rows; public `NutritionDiaryPage` chỉ có rows/isComplete | **Chưa có public revision và loaded-at, không public count witness**. Cần người phụ trách M1/người tích hợp expose snapshot metadata hoặc range receipt có nguồn; M4 không đổi module hay tự đặt revision/time để nhận complete |
| M2 identity/session | `features/workout/application/workout_host_providers.dart: workoutSdkSessionSourceProvider/workoutReadGatewayProvider`; `data/supabase_workout_session_source.dart: identity/capture` | WorkoutIdentity + lease.isCurrent cho đúng session; gateway đã có | Integrator cấp identity/gateway + callback SDK lease hiện hành, gắn parent ReviewModuleLease. Không lấy owner/credential từ UI |
| M2 snapshot/count/pages | `application/workout_history_controller.dart: WorkoutHistoryGateway.readPage/WorkoutHistoryController`; `data/supabase_workout_read_gateway.dart: readPage/_read` | Page ownerId/scopeKey/snapshotId/requestCursor/nextCursor/totalSessions, typed sessions. Gateway đọc một snapshot rồi chia trang; reader kiểm count/order/dedup/scope | Có thể capture page đầu trong M4 và replay đúng page đó để lấy expectedSnapshotId, không mở snapshot mới khi reader bắt đầu. Clock chỉ ghi **thời điểm M4 nhận page**, không mạo nhận thời gian DB/freshness |
| M2 tổng/PR/volume | `features/workout/domain/workout_summary.dart: WorkoutSummary.calculate` | Completed working sets, grouped PR, kg×reps, no side multiplier, null volume khi không loaded sets | M4 giữ nguyên phép tính; integrator dùng cùng owner/range để đối chiếu màn Workout |
| M3 phase/snapshot/comparison | `features/progress/application/progress_controller.dart: state/selectPhase/compareDates`; `progress_review_projection.dart: capture/read/isCurrent` | Typed snapshot đủ phase/metrics/photo metadata; public projection owner/revision/selection, exact metrics/comparison, selected ready photo pair; state/scope lease | Integrator capture snapshot và projection đúng **cùng state**, completion witness và thời điểm đọc từ gateway/host chưa được projection công khai. Không dựng snapshot đầy đủ chỉ từ projection JSON |
| M3 ảnh | `progress_host_providers.dart`, `progress_media_providers.dart`, providers entry/deletion; AC-P3 hiện hành tại M3 | Metadata photo.id/date/version/state; chính sách core mới dùng Flutter + Supabase Free SDK user session/private Storage | Chat M3 giữ quyền image/runtime; integrator dùng reader/media path M3 được bàn giao, không legacy worker/signed-URL assumptions, không Storage call từ M4, không ảnh riêng trong fixture |
| Session/UI | `ReviewController.select/clear`; module lease callbacks; M3 `progressHostBindingProvider`; M2 SDK source listeners | M4 xóa toàn bộ giá trị khi select/clear, chặn late result/error; trạng thái từng miền | Integrator nối raw session change, A→A/A→B, phase/range/source invalidation vào clear **đồng bộ**, kể cả dữ liệu đã hiện; route/provider chung chưa nối |

## Lát được chọn sau đối chiếu

Không thể nối M1 day metadata trung thực chỉ trong M4 bằng public source hiện có.
Không thêm field giả hoặc suy count/revision từ một short page. Chuyển sang
Workout: hoàn tất `captureReviewWorkoutHistory` bằng chính WorkoutHistoryGateway,
buffer page đầu và lấy snapshot ID từ response. `loadedAt` được định nghĩa rõ là
client observation sau khi page tới, không phải server timestamp hoặc đảm bảo
DB last-modified. Sau đó reader lịch sử đã có tiếp tục kiểm toàn bộ pagination.
Các test chỉ truyền gateway fixture; không gọi SDK/DEV/Auth/SQL/Storage thật.

Đồng thời sửa nhãn Nutrition ngày rỗng thành “Chưa có dữ liệu để tính trung bình”
như yêu cầu; không đổi expected số liệu hoặc D1/D2/D4/D5/D3.
