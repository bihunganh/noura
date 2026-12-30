import 'dart:async';
import 'package:flutter/material.dart';
import '../../progress/application/progress_draft_submission.dart';
import '../../workout/application/workout_history_controller.dart';
import '../../workout/application/workout_session_controller.dart';
import '../../workout/application/workout_session_draft.dart';
import '../../workout/application/workout_workspace_controller.dart';
import '../../workout/data/supabase_workout_read_gateway.dart'
    show newWorkoutUuid;
import '../../workout/domain/workout.dart';
import '../../workout/data/supabase_workout_host_controller.dart'
    show WorkoutHostPhase;
import '../../progress_review/presentation/review_display.dart';
import '../application/action_coordinator.dart';
import '../application/module_actions.dart';
import '../application/module_request.dart';
import '../application/module_text.dart';
import '../domain/assistant_action.dart';
import '../domain/assistant_intent.dart';

/// A single request, editor and confirmation. M2/M3 own their existing journals.
class ModuleActionEditor extends StatefulWidget {
  const ModuleActionEditor({
    super.key,
    required this.request,
    this.workspace,
    this.workoutPhase,
    this.submission,
  });
  final ModuleRequest request;
  final WorkoutWorkspaceController? workspace;
  final WorkoutHostPhase? workoutPhase;
  final ProgressDraftSubmission? submission;
  @override
  State<ModuleActionEditor> createState() => _ModuleActionEditorState();
}

class _ModuleActionEditorState extends State<ModuleActionEditor> {
  late final request = widget.request;
  late final workspace = widget.workspace;
  late final submission = widget.submission;
  late final TextEditingController field;
  late final ActionCoordinator action;
  final accepted = <int>{};
  WorkoutExerciseDraft? entry;
  WorkoutSavedSession? session;
  bool busy = false, closed = false;
  String? error;
  bool get weight => request.intent == AssistantIntent.weight;
  bool get live =>
      mounted &&
      !closed &&
      request.scope.current &&
      identical(request, widget.request) &&
      identical(workspace, widget.workspace) &&
      identical(submission, widget.submission) &&
      (weight
          ? submission?.isEnabled == true && workspace == null
          : workspace != null && submission == null);
  String get owner => request.scope.selection.owner;

  @override
  void initState() {
    super.initState();
    final text = request.take();
    closed = text == null;
    field = TextEditingController(text: text);
    action = ActionCoordinator(() => live, _prepare);
  }

  @override
  void dispose() {
    closed = true;
    // A stale host may be unmounted while its parent tree is rebuilding.
    // Release only our own unsent draft after that synchronous build.
    scheduleMicrotask(action.revoke);
    field.dispose();
    request.clear();
    super.dispose();
  }

  bool _canChoose(WorkoutWorkspaceState s) =>
      s.phase == WorkoutWorkspacePhase.ready &&
      s.canNavigate &&
      !s.editor.hasUnsavedChanges &&
      s.editor.pending == null &&
      s.editor.preview == null;

  bool _inRange(WorkoutDate date) {
    final range = request.scope.selection.range;
    return date.value.compareTo(range.start.value) >= 0 &&
        date.value.compareTo(range.end.value) <= 0;
  }

  bool _eligible(WorkoutSavedSession saved) =>
      saved.ownerId == owner &&
      _inRange(saved.draft.date) &&
      saved.draft.exercises.isNotEmpty;
  bool get hasEntry {
    final w = workspace, s = session;
    return w != null &&
        s != null &&
        _eligible(s) &&
        identical(w.state.editor.persisted, s) &&
        w.state.tab == WorkoutWorkspaceTab.editor &&
        s.draft.exercises.contains(entry);
  }

  Future<void> _open(WorkoutSession row) async {
    final w = workspace;
    if (w == null ||
        !live ||
        busy ||
        !_canChoose(w.state) ||
        row.ownerId != owner ||
        !_inRange(row.date) ||
        row.status != WorkoutStatus.completed ||
        !w.state.history.sessions.contains(row) ||
        action.preview != null) {
      return;
    }
    setState(() {
      busy = true;
      entry = null;
      session = null;
      error = null;
    });
    try {
      final opened = await w.openSession(row.id);
      if (!live) return;
      final saved = w.state.editor.persisted;
      if (!opened ||
          saved == null ||
          !_canChoose(w.state) ||
          !_eligible(saved) ||
          saved.draft.id != row.id ||
          saved.status != row.status ||
          saved.draft.date.value != row.date.value ||
          saved.draft.timezoneIana != row.timezoneIana) {
        throw StateError('Changed session');
      }
      session = saved;
    } catch (_) {
      error =
          'Không mở được buổi này hoặc dữ liệu đã đổi. Kiểm tra Lịch sử tập.';
    } finally {
      if (live) setState(() => busy = false);
    }
  }

  Future<PreparedAction> _prepare(AssistantAction input) async {
    if (!live) throw StateError('Expired selection');
    if (weight) {
      final service = submission!;
      return prepareWeight(
        input: input as WeightInput,
        owner: owner,
        controller: service.controller,
        submission: service,
        current: () => live,
      );
    }
    if (!hasEntry || !_canChoose(workspace!.state)) {
      throw StateError('Changed session');
    }
    return prepareWorkingSet(
      input: input as WorkingSetInput,
      owner: owner,
      entryId: entry!.entryId,
      workspace: workspace!,
      current: () => live,
      newId: newWorkoutUuid,
    );
  }

  Future<void> _preview() async {
    if (!live ||
        busy ||
        !action.editable ||
        action.preview != null ||
        (!weight && !hasEntry)) {
      return;
    }
    setState(() {
      busy = true;
      error = null;
      accepted.clear();
    });
    try {
      final input = weight
          ? parseWeightSentence(field.text)
          : parseSetSentence(field.text, entry!.mode);
      await action.review(input);
      if (live && action.preview == null) {
        error = weight
            ? 'Chưa có bản xem trước. Kiểm tra ngày đo, số cũ và yêu cầu đang chờ trong Tiến trình.'
            : 'Chưa có bản xem trước. Mở Tập luyện để kiểm tra lần lưu gần nhất.';
      }
    } on FormatException {
      error = weight
          ? 'Nhập cân nặng bằng kg và ngày đầy đủ như ví dụ.'
          : 'Kiểm tra số lần và mức tạ mỗi lần của bài đã chọn.';
    } catch (_) {
      error = 'Chưa lấy được bản xem trước. Chưa gửi lệnh lưu.';
    } finally {
      if (live) setState(() => busy = false);
    }
  }

  Future<void> _confirm(PreparedAction ticket) async {
    if (!live ||
        busy ||
        !identical(ticket, action.preview) ||
        accepted.length != ticket.warnings.length) {
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    await action.confirm(ticket, warningsAccepted: true);
    if (!live) return;
    if (action.stage == ActionStage.applied) {
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      if (ModalRoute.of(context)?.isCurrent == true) {
        closed = true;
        Navigator.of(context).pop(true);
        messenger?.showSnackBar(
          SnackBar(
            content: Text(
              weight ? 'Đã lưu cân nặng.' : 'Đã thêm một hiệp chính.',
            ),
          ),
        );
        return;
      }
    }
    setState(() {
      busy = false;
      if (action.stage == ActionStage.idle) {
        error = weight
            ? 'Bản xem trước đã đổi. Quay lại Tiến trình, bấm Tải lại rồi kiểm tra ngày đo trước khi nhập lại.'
            : 'Bản xem trước đã đổi. Kiểm tra Lịch sử tập rồi chọn lại buổi tập.';
      }
    });
  }

  void _cancel() {
    if (busy || !mounted) return;
    action.cancel();
    closed = true;
    field.clear();
    Navigator.of(context).pop(false);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      request.scope.controller,
      workspace,
      submission?.controller,
    ]),
    builder: (context, _) => _body(context),
  );

  Widget _body(BuildContext context) {
    if (!live) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('Yêu cầu đã hết hiệu lực.')),
      );
    }
    final ticket = action.preview;
    final unknown = action.stage == ActionStage.unknown;
    final done = action.stage == ActionStage.applied;
    final range = request.scope.selection.range;
    return PopScope<bool>(
      canPop: !busy && ticket == null,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: Text(weight ? 'Ghi cân nặng' : 'Thêm một hiệp chính'),
          leading: IconButton(
            onPressed: busy ? null : _cancel,
            tooltip: 'Đóng',
            icon: const Icon(Icons.close),
          ),
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Tổng kết · ${reviewPeriod(range.start.value, range.end.value)}',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const SizedBox(height: 14),
                if (unknown || done) ...[
                  Text(
                    done
                        ? 'Đã lưu. Kiểm tra lại Tổng kết.'
                        : 'Chưa xác minh được kết quả. Không gửi lại. Mở ${weight ? "Tiến trình" : "Tập luyện"} để kiểm tra lần lưu trước.',
                  ),
                  OutlinedButton(
                    onPressed: _cancel,
                    child: const Text('Quay lại'),
                  ),
                ] else if (ticket != null) ...[
                  Text(
                    'Kiểm tra trước khi lưu',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    weight
                        ? reviewDetails(ticket.summary).replaceFirst(
                            RegExp(r'Chưa có cm$'),
                            'Chưa có số đo vòng eo',
                          )
                        : ticket.summary
                              .replaceFirstMapped(
                                RegExp(r'^\d{4}-\d{2}-\d{2}'),
                                (m) => reviewDate(m[0]!),
                              )
                              .replaceFirstMapped(
                                RegExp(r'(\d+\.\d+) kg × (\d+) lần$'),
                                (m) =>
                                    '${reviewDecimal(m[1]!)} kg × ${m[2]} lần',
                              ),
                  ),
                  if (ticket.input case WeightInput(
                    :final day,
                  ) when !range.contains(day))
                    const Text(
                      'Ngày đo nằm ngoài khoảng đang chọn. Hãy đổi khoảng Tổng kết để xem kết quả sau khi lưu.',
                    ),
                  for (final w in ticket.warnings.indexed)
                    CheckboxListTile(
                      value: accepted.contains(w.$1),
                      title: Text(w.$2),
                      onChanged: busy
                          ? null
                          : (checked) => setState(() {
                              if (checked == true) {
                                accepted.add(w.$1);
                              } else {
                                accepted.remove(w.$1);
                              }
                            }),
                    ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: busy || accepted.length != ticket.warnings.length
                        ? null
                        : () => _confirm(ticket),
                    child: const Text('Xác nhận lưu'),
                  ),
                  OutlinedButton(
                    onPressed: busy
                        ? null
                        : () => setState(() {
                            action.cancel();
                            accepted.clear();
                            error = null;
                          }),
                    child: const Text('Sửa yêu cầu'),
                  ),
                  TextButton(
                    onPressed: busy ? null : _cancel,
                    child: const Text('Hủy'),
                  ),
                ] else ...[
                  TextField(
                    controller: field,
                    enabled: !busy,
                    autocorrect: false,
                    hintLocales: const [Locale('vi', 'VN')],
                    enableIMEPersonalizedLearning: false,
                    maxLength: 160,
                    minLines: 1,
                    maxLines: 3,
                    onChanged: (_) => setState(() => error = null),
                    decoration: const InputDecoration(
                      labelText: 'Yêu cầu từ Tổng kết',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  Text(
                    weight
                        ? 'Ví dụ “Ghi cân nặng 70,5 kg ngày 02/12/2026”. Nếu đã có số đo, chỉ cập nhật cân nặng.'
                        : 'Chọn buổi đã lưu, rồi chọn bài và bên tập. Ví dụ “Thêm hiệp chính 60 kg x 8 lần”.',
                  ),
                  if (!weight) ..._choices(),
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(error!),
                    ),
                  const SizedBox(height: 14),
                  FilledButton(
                    onPressed: busy || (!weight && !hasEntry) ? null : _preview,
                    child: const Text('Xem trước'),
                  ),
                  TextButton(
                    onPressed: busy ? null : _cancel,
                    child: const Text('Hủy'),
                  ),
                ],
                if (busy) const LinearProgressIndicator(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _choices() {
    final w = workspace!, state = w.state;
    if (busy) return const [];
    if (widget.workoutPhase == WorkoutHostPhase.needsTimezone) {
      return const [Text('Mở Tập luyện và lưu múi giờ trước khi thêm hiệp.')];
    }
    if (widget.workoutPhase == WorkoutHostPhase.loading ||
        state.phase == WorkoutWorkspacePhase.restoring ||
        state.history.phase == WorkoutHistoryPhase.loading ||
        state.editor.phase == WorkoutSessionPhase.restoring ||
        state.editor.phase == WorkoutSessionPhase.loading) {
      return [
        const SizedBox(height: 12),
        const LinearProgressIndicator(),
        const SizedBox(height: 8),
        Semantics(
          liveRegion: true,
          child: const Text(
            'Đang tải lịch sử tập. Khi tải xong, hãy chọn buổi tập và bài tập.',
          ),
        ),
      ];
    }
    if (widget.workoutPhase == WorkoutHostPhase.unavailable ||
        state.phase == WorkoutWorkspacePhase.unavailable) {
      return const [
        Text('Chưa tải được dữ liệu tập luyện. Hãy mở Tập luyện và thử lại.'),
      ];
    }
    if (state.editor.pending != null) {
      return const [
        Text(
          'Cần mở Tập luyện để kiểm tra yêu cầu đang chờ trước khi thêm hiệp.',
        ),
      ];
    }
    if (state.editor.hasUnsavedChanges || state.editor.preview != null) {
      return const [
        Text('Cần mở Tập luyện để hoàn tất hoặc hủy các thay đổi chưa lưu.'),
      ];
    }
    if (!_canChoose(state)) {
      return const [
        Text(
          'Cần mở Tập luyện để kiểm tra trạng thái buổi tập trước khi thêm hiệp.',
        ),
      ];
    }
    final saved = state.editor.persisted;
    final selected = session;
    if (selected != null &&
        identical(selected, saved) &&
        _eligible(selected) &&
        state.tab == WorkoutWorkspaceTab.editor) {
      final draft = selected.draft;
      return [
        const Divider(),
        Text(
          '${reviewDate(draft.date.value)} · ${draft.title.isEmpty ? "Buổi tập" : draft.title}',
        ),
        for (final e in draft.exercises.indexed)
          ListTile(
            title: Text('${e.$1 + 1}. ${e.$2.displayName}'),
            subtitle: Text(
              '${switch (e.$2.side) {
                WorkoutSide.left => "Bên trái",
                WorkoutSide.right => "Bên phải",
                _ => "Hai bên",
              }} · ${e.$2.mode == WorkoutLoadMode.repsOnly ? "Chỉ ghi số lần" : "Mức tạ mỗi lần (kg)"}',
            ),
            selected: identical(entry, e.$2),
            trailing: identical(entry, e.$2)
                ? const Icon(Icons.check_circle)
                : null,
            onTap: () => setState(() {
              entry = e.$2;
              error = null;
            }),
          ),
        TextButton(
          onPressed: () => setState(() {
            entry = null;
            session = null;
          }),
          child: const Text('Đổi buổi tập'),
        ),
      ];
    }
    final rows = state.history.sessions
        .where(
          (s) =>
              s.ownerId == owner &&
              _inRange(s.date) &&
              s.status == WorkoutStatus.completed &&
              s.exercises.isNotEmpty,
        )
        .toList();
    return [
      if (saved != null &&
          state.tab == WorkoutWorkspaceTab.editor &&
          _eligible(saved))
        OutlinedButton(
          onPressed: () => setState(() {
            session = saved;
            entry = null;
            error = null;
          }),
          child: Text(
            'Dùng buổi đang mở · ${reviewDate(saved.draft.date.value)}',
          ),
        ),
      if (state.history.phase != WorkoutHistoryPhase.ready)
        const Text('Chưa đọc đủ Lịch sử tập. Kiểm tra trong Tập luyện.')
      else if (rows.isEmpty)
        const Text('Chưa thấy buổi đã hoàn thành trong khoảng này.')
      else
        for (final r in rows.indexed)
          ListTile(
            title: Text('${r.$1 + 1}. ${reviewDate(r.$2.date.value)}'),
            subtitle: Text(r.$2.exercises.map((e) => e.displayName).join(', ')),
            onTap: () => _open(r.$2),
          ),
    ];
  }
}
