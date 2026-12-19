import '../../progress/application/progress_controller.dart';
import '../../progress/application/progress_draft_submission.dart';
import '../../progress/application/progress_protocol.dart';
import '../../progress/domain/progress.dart';
import '../../workout/application/workout_draft_editor.dart';
import '../../workout/application/workout_session_draft.dart';
import '../../workout/application/workout_workspace_controller.dart';
import '../../workout/domain/workout.dart';
import '../domain/assistant_action.dart';
import 'action_coordinator.dart';

WorkoutSessionDraft appendWorkingSet(
  WorkoutSessionDraft draft,
  String entryId,
  WorkingSetInput input,
  WorkoutDraftEditor editor,
) {
  final entry = draft.exercises.singleWhere((e) => e.entryId == entryId);
  if (entry.mode != input.mode) {
    throw const FormatException('Kiểm tra loại tải.');
  }
  final expanded = editor.addSet(draft, entryId);
  final row = expanded.exercises
      .singleWhere((e) => e.entryId == entryId)
      .sets
      .last;
  return editor.updateSet(
    expanded,
    entryId,
    row.id,
    loadText: input.load?.decimal,
    repsText: input.reps.toString(),
    kind: WorkoutSetKind.working,
    performed: true,
  );
}

/// Bind to a clean persisted session selected by the user in M2.
/// Never discard a different user's editor or a later manual edit.
Future<PreparedAction> prepareWorkingSet({
  required WorkingSetInput input,
  required String owner,
  required String entryId,
  required WorkoutWorkspaceController workspace,
  required bool Function() current,
  required String Function() newId,
}) async {
  final editor = workspace.state.editor, saved = editor.persisted;
  if (!current() ||
      saved == null ||
      saved.ownerId != owner ||
      editor.pending != null ||
      editor.preview != null ||
      editor.hasUnsavedChanges) {
    throw StateError('Chọn buổi đã lưu.');
  }
  final draft = appendWorkingSet(
    saved.draft,
    entryId,
    input,
    WorkoutDraftEditor(newId: newId),
  );
  if (!current() ||
      !identical(workspace.state.editor.persisted, saved) ||
      workspace.state.editor.hasUnsavedChanges ||
      !workspace.edit(draft)) {
    throw StateError('Buổi đã đổi.');
  }
  bool owned() =>
      identical(workspace.state.editor.persisted, saved) &&
      identical(workspace.state.editor.draft, draft);
  bool same() => current() && owned();
  void discard() {
    if (owned() && workspace.state.editor.pending == null) {
      workspace.cancelPreview();
      if (owned() && workspace.state.editor.pending == null) {
        workspace.discardEditorChanges();
      }
    }
  }

  try {
    final p = await workspace.prepareSave(target: saved.status);
    if (p == null ||
        p.confirmation == null ||
        !same() ||
        p.command.expectedVersion != saved.version ||
        p.command.status != saved.status ||
        p.command.draft.editFingerprint != draft.editFingerprint) {
      throw StateError('Không có preview hợp lệ.');
    }
    final exercise = draft.exercises.singleWhere((e) => e.entryId == entryId);
    final side = switch (exercise.side) {
      WorkoutSide.left => 'bên trái',
      WorkoutSide.right => 'bên phải',
      WorkoutSide.bilateral => 'hai bên',
    };
    final status = saved.status == WorkoutStatus.completed
        ? 'đã hoàn thành'
        : 'bản nháp';
    return PreparedAction(
      input: input,
      summary:
          '${draft.date.value} · ${draft.title} · ${exercise.displayName} ($side) · giữ trạng thái $status · thêm 1 hiệp chính · ${input.load == null ? "" : "${input.load!.decimal} kg × "}${input.reps} lần',
      warnings: p.warnings.map((e) => e.message),
      valid: () => same() && identical(workspace.state.editor.preview, p),
      discard: discard,
      submit: () async {
        if (!same() || !await workspace.confirm(p) || !current()) return false;
        final receipt = workspace.state.editor.result;
        return receipt?.commandKey == p.command.key &&
            receipt?.saved.draft.id == saved.draft.id &&
            receipt?.saved.status == saved.status &&
            receipt?.saved.ownerId == owner &&
            receipt?.saved.version == saved.version + 1;
      },
    );
  } catch (_) {
    discard();
    rethrow;
  }
}

Future<PreparedAction> prepareWeight({
  required WeightInput input,
  required String owner,
  required ProgressController controller,
  required ProgressDraftSubmission submission,
  required bool Function() current,
}) async {
  final s = controller.state, snapshot = s.snapshot;
  if (!current() ||
      snapshot == null ||
      snapshot.ownerId != owner ||
      s.preview != null ||
      !s.canPrepare) {
    throw StateError('Tải lại chỉ số.');
  }
  final old = snapshot.metricOn(input.day);
  if (old?.deleted == true ||
      old?.weight == input.weight ||
      !controller.prepareMetric(
        date: input.day,
        operation: old == null
            ? ProgressMetricOperation.create
            : ProgressMetricOperation.patch,
        expectedVersion: old?.version ?? 0,
        weight: ProgressFieldInput.set(input.weight.decimal),
        waist: const ProgressFieldInput.unchanged(),
      )) {
    throw StateError('Kiểm tra cân nặng và ngày.');
  }
  final local = controller.state.preview;
  bool owned() =>
      identical(snapshot, controller.state.snapshot) &&
      identical(controller.state.preview, local);
  bool same() => current() && owned();
  void discard() {
    if (owned()) controller.cancelPreview();
  }

  try {
    if (local == null ||
        !same() ||
        local.metric?.date != input.day ||
        local.metric?.weight != input.weight ||
        local.metric?.waist != old?.waist) {
      throw StateError('Chỉ số đã đổi.');
    }
    final ticket = await submission.prepare();
    if (!same()) throw StateError('Preview đã đổi.');
    return PreparedAction(
      input: input,
      summary:
          '${old?.weight == null ? "Thêm cân nặng" : "Cân nặng cũ ${old!.weight!.decimal} kg"} · ${ticket.summary}',
      warnings: {
        ...local.warningLabels,
        for (final code in ticket.warningCodes)
          switch (code) {
            'weight_check' => 'Kiểm tra lại cân nặng đã nhập.',
            'waist_check' => 'Kiểm tra lại vòng eo đã nhập.',
            _ => throw const FormatException('Cảnh báo chưa được hỗ trợ.'),
          },
      },
      valid: () =>
          same() && submission.isEnabled && controller.state.canPrepare,
      discard: discard,
      submit: () async {
        if (!same()) return false;
        final result = await submission.confirm(
          ticket,
          userConfirmed: true,
          acknowledgedWarnings: ticket.warningCodes,
        );
        return current() && result?.outcome == ProgressOutcome.applied;
      },
    );
  } catch (_) {
    discard();
    rethrow;
  }
}
