import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/noura_buttons.dart';
import '../../../../core/widgets/noura_empty_state.dart';
import '../../../../core/widgets/noura_inline_message.dart';
import '../../../../core/widgets/noura_section_header.dart';
import '../../../../core/widgets/noura_surface.dart';
import '../../application/workout_catalog_option.dart';
import '../../application/workout_session_controller.dart';
import '../../application/workout_session_draft.dart';
import '../../application/workout_workspace_controller.dart';
import '../../domain/workout.dart';
import '../../domain/workout_summary.dart';
import 'workout_exercise_card.dart';
import 'workout_review_warning_dialog.dart';

typedef WorkoutDateChooser =
    Future<WorkoutDate?> Function(WorkoutDate currentDate);

typedef WorkoutCatalogOptionKey = ({
  String exerciseId,
  String basisId,
  String catalogVersion,
  WorkoutLoadMode mode,
});

/// Bounded session-editor body for [WorkoutWorkspaceFrame] (or standalone use).
///
/// Consumes caller-owned [controller], authorized read-only [catalog], and
/// [chooseDate] without inventing IDs/dates/timezones, computing validation/
/// PR/volume math, or mutating backend state outside explicit confirmation.
class WorkoutSessionEditorPanel extends StatefulWidget {
  const WorkoutSessionEditorPanel({
    required this.controller,
    required this.catalog,
    required this.chooseDate,
    this.saveAvailable = true,
    super.key,
  });

  final WorkoutWorkspaceController controller;
  final bool saveAvailable;
  final List<WorkoutCatalogOption> catalog;
  final WorkoutDateChooser chooseDate;

  static const maskedStateKey = Key('workout-editor-masked');
  static const emptyDraftKey = Key('workout-editor-empty-draft');
  static const standaloneStatusKey = Key('workout-editor-standalone-status');
  static const titleFieldKey = Key('workout-editor-title');
  static const dateButtonKey = Key('workout-editor-date-button');
  static const actionMessageKey = Key('workout-editor-action-message');
  static const validationErrorsKey = Key('workout-editor-validation-errors');
  static const emptyCatalogKey = Key('workout-editor-empty-catalog');
  static const addExerciseButtonKey = Key('workout-editor-add-exercise');
  static const exerciseCapNoticeKey = Key('workout-editor-exercise-cap');
  static const discardEditsButtonKey = Key('workout-editor-discard-edits');
  static const saveDraftButtonKey = Key('workout-editor-save-draft');
  static const completeSessionButtonKey = Key('workout-editor-complete');
  static const guardDialogCancelKey = Key('workout-editor-dialog-cancel');
  static const guardDialogApproveKey = Key('workout-editor-dialog-approve');
  static const saveConfirmDialogKey = Key('workout-editor-save-confirm-dialog');

  static Key catalogOptionKey(WorkoutCatalogOption option) =>
      ValueKey<WorkoutCatalogOptionKey>(_optionKey(option));

  static Key catalogSideKey(WorkoutSide side) =>
      ValueKey('workout-editor-catalog-side-${side.name}');

  static Key exerciseEntryKey(String entryId) =>
      ValueKey('workout-editor-entry-$entryId');

  static Key removeExerciseButtonKey(String entryId) =>
      ValueKey('workout-editor-remove-entry-$entryId');

  static Key missingEntryFieldsKey(String entryId) =>
      ValueKey('workout-editor-missing-fields-$entryId');

  static Key setCapNoticeKey(String entryId) =>
      ValueKey('workout-editor-set-cap-$entryId');

  static WorkoutCatalogOptionKey _optionKey(WorkoutCatalogOption option) => (
    exerciseId: option.exerciseId,
    basisId: option.basisId,
    catalogVersion: option.catalogVersion,
    mode: option.mode,
  );

  @override
  State<WorkoutSessionEditorPanel> createState() =>
      _WorkoutSessionEditorPanelState();
}

class _WorkoutSessionEditorPanelState extends State<WorkoutSessionEditorPanel> {
  late final TextEditingController _titleController;
  int _controllerSwapEpoch = 0;
  bool _awaitingAsyncAction = false;
  String? _lastDraftId;
  WorkoutSavedSession? _lastPersisted;
  WorkoutWorkspacePhase? _lastGlobalPhase;
  WorkoutCatalogOptionKey? _selectedCatalogKey;
  WorkoutSide? _selectedSide;
  VoidCallback? _cleanupActiveGuard;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController();
    widget.controller.addListener(_onControllerNotification);
    _syncLocalStateFromController(forceResetSelection: true);
  }

  @override
  void didUpdateWidget(covariant WorkoutSessionEditorPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.saveAvailable != widget.saveAvailable) {
      _controllerSwapEpoch++;
      _cleanupActiveGuard?.call();
      _cleanupActiveGuard = null;
      _awaitingAsyncAction = false;
    }
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller.removeListener(_onControllerNotification);
      _controllerSwapEpoch++;
      _cleanupActiveGuard?.call();
      _cleanupActiveGuard = null;
      _awaitingAsyncAction = false;
      widget.controller.addListener(_onControllerNotification);
      _syncLocalStateFromController(forceResetSelection: true);
    } else {
      _reconcileCatalogSelection();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerNotification);
    _cleanupActiveGuard?.call();
    _cleanupActiveGuard = null;
    _titleController.dispose();
    super.dispose();
  }

  void _onControllerNotification() {
    if (!mounted) return;
    _syncLocalStateFromController(forceResetSelection: false);
    setState(() {});
  }

  void _syncLocalStateFromController({required bool forceResetSelection}) {
    final state = widget.controller.state;
    final globalMasked = state.phase != WorkoutWorkspacePhase.ready;
    final draft = globalMasked ? null : state.editor.draft;
    final persisted = globalMasked ? null : state.editor.persisted;
    final contextReset =
        forceResetSelection ||
        globalMasked ||
        _lastGlobalPhase != state.phase ||
        draft == null ||
        draft.id != _lastDraftId ||
        !identical(persisted, _lastPersisted);

    _lastGlobalPhase = state.phase;
    _lastDraftId = draft?.id;
    _lastPersisted = persisted;

    if (draft == null) {
      if (_titleController.text.isNotEmpty) {
        _titleController.value = TextEditingValue.empty;
      }
      _selectedCatalogKey = null;
      _selectedSide = null;
      return;
    }

    if (contextReset) {
      _selectedCatalogKey = null;
      _selectedSide = null;
    } else {
      _reconcileCatalogSelection();
    }

    // Preserve cursor on field-only rebuilds where raw title text is unchanged.
    if (_titleController.text != draft.title) {
      _titleController.value = TextEditingValue(
        text: draft.title,
        selection: TextSelection.collapsed(offset: draft.title.length),
      );
    } else if (contextReset &&
        _titleController.selection !=
            TextSelection.collapsed(offset: draft.title.length)) {
      _titleController.selection = TextSelection.collapsed(
        offset: draft.title.length,
      );
    }
  }

  List<WorkoutCatalogOption> get _activeCatalog =>
      widget.catalog.where((option) => !option.retired).toList(growable: false);

  WorkoutCatalogOption? get _selectedOption {
    final key = _selectedCatalogKey;
    if (key == null) return null;
    for (final option in _activeCatalog) {
      if (WorkoutSessionEditorPanel._optionKey(option) == key) {
        return option;
      }
    }
    return null;
  }

  void _reconcileCatalogSelection() {
    final option = _selectedOption;
    if (option == null) {
      _selectedCatalogKey = null;
      _selectedSide = null;
      return;
    }
    if (_selectedSide == null || !option.allowedSides.contains(_selectedSide)) {
      _selectedSide = option.allowedSides.length == 1
          ? option.allowedSides.single
          : null;
    }
  }

  static bool _isBusyOrLockedEditor(WorkoutWorkspaceState state) {
    if (state.phase != WorkoutWorkspacePhase.ready ||
        !state.canNavigate ||
        state.tab != WorkoutWorkspaceTab.editor) {
      return true;
    }
    final editor = state.editor;
    if (editor.pending != null) return true;
    return const {
      WorkoutSessionPhase.locked,
      WorkoutSessionPhase.unavailable,
      WorkoutSessionPhase.restoring,
      WorkoutSessionPhase.loading,
      WorkoutSessionPhase.reviewing,
      WorkoutSessionPhase.saving,
      WorkoutSessionPhase.ambiguous,
      WorkoutSessionPhase.queueFailed,
      WorkoutSessionPhase.cleanupFailed,
      WorkoutSessionPhase.legacyPending,
      WorkoutSessionPhase.conflict,
    }.contains(editor.phase);
  }

  bool _isInteractive(WorkoutWorkspaceState state) =>
      !_awaitingAsyncAction &&
      state.editor.draft != null &&
      !_isBusyOrLockedEditor(state);

  String _resolveBasisLabel(WorkoutExerciseDraft entry) {
    if (entry.catalogVersion != null) {
      for (final option in widget.catalog) {
        if (option.exerciseId == entry.exerciseId &&
            option.basisId == entry.basisId &&
            option.mode == entry.mode &&
            option.catalogVersion == entry.catalogVersion) {
          return option.basisLabel;
        }
      }
    }
    return 'Cơ sở lưu trữ: ${entry.basisId}';
  }

  Future<void> _handleChooseDate(WorkoutDate currentDate) async {
    if (_awaitingAsyncAction) return;
    final observed = widget.controller;
    final swapEpoch = _controllerSwapEpoch;
    final startDraftId = observed.state.editor.draft?.id;
    if (startDraftId == null || _isBusyOrLockedEditor(observed.state)) return;

    var invalidated = false;
    void onChanged() => invalidated = true;
    void detach() => observed.removeListener(onChanged);

    observed.addListener(onChanged);
    _cleanupActiveGuard = detach;
    setState(() => _awaitingAsyncAction = true);
    try {
      final picked = await widget.chooseDate(currentDate);
      if (picked == null ||
          !mounted ||
          invalidated ||
          swapEpoch != _controllerSwapEpoch ||
          !identical(widget.controller, observed)) {
        return;
      }
      final latest = observed.state;
      if (_isBusyOrLockedEditor(latest) ||
          latest.editor.draft?.id != startDraftId) {
        return;
      }
      observed.setDate(picked);
    } finally {
      detach();
      if (identical(_cleanupActiveGuard, detach)) {
        _cleanupActiveGuard = null;
      }
      if (mounted &&
          swapEpoch == _controllerSwapEpoch &&
          identical(widget.controller, observed)) {
        setState(() => _awaitingAsyncAction = false);
      }
    }
  }

  /// Pushes an owned [DialogRoute] while observing [observed]. Any controller
  /// notification, controller swap, or widget disposal invalidates the action
  /// and removes ONLY the owned route without blindly popping unrelated routes.
  Future<({bool approved, bool invalidated})> _awaitOwnedDialog({
    required WorkoutWorkspaceController observed,
    required Widget Function(
      BuildContext dialogContext,
      void Function(bool result) closeWith,
    )
    builder,
  }) async {
    final swapEpoch = _controllerSwapEpoch;
    final navigator = Navigator.of(context);
    final completer = Completer<bool?>();
    var invalidated = false;
    late final DialogRoute<bool> route;

    void finish(bool? value) {
      if (!completer.isCompleted) {
        completer.complete(value);
      }
    }

    void dismissOwnedRouteOnly() {
      try {
        if (!route.isActive || !navigator.mounted) return;
        navigator.removeRoute(route);
      } catch (_) {
        // Ignore teardown races if the navigator is already disposing.
      }
    }

    void onControllerChanged() {
      invalidated = true;
      dismissOwnedRouteOnly();
      finish(null);
    }

    void cleanup() {
      observed.removeListener(onControllerChanged);
      dismissOwnedRouteOnly();
      finish(null);
    }

    void closeWith(bool value) {
      finish(value);
      dismissOwnedRouteOnly();
    }

    route = DialogRoute<bool>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) => builder(dialogContext, closeWith),
    );

    observed.addListener(onControllerChanged);
    _cleanupActiveGuard = cleanup;
    unawaited(
      navigator
          .push<bool>(route)
          .then(
            finish,
            onError: (Object _, StackTrace _) {
              finish(null);
            },
          ),
    );

    try {
      final result = await completer.future;
      final valid =
          result == true &&
          mounted &&
          !invalidated &&
          swapEpoch == _controllerSwapEpoch &&
          identical(widget.controller, observed);
      return (approved: valid, invalidated: invalidated);
    } finally {
      observed.removeListener(onControllerChanged);
      if (identical(_cleanupActiveGuard, cleanup)) {
        _cleanupActiveGuard = null;
      }
    }
  }

  Future<void> _handleRemoveExercise(WorkoutExerciseDraft entry) async {
    if (_awaitingAsyncAction) return;
    final observed = widget.controller;
    if (_isBusyOrLockedEditor(observed.state)) return;

    if (entry.sets.isEmpty) {
      observed.removeExercise(entry.entryId);
      return;
    }

    final swapEpoch = _controllerSwapEpoch;
    final startDraftId = observed.state.editor.draft?.id;
    setState(() => _awaitingAsyncAction = true);
    try {
      final outcome = await _awaitOwnedDialog(
        observed: observed,
        builder: (dialogContext, closeWith) => _EditorGuardDialog(
          title: 'Bỏ mục bài tập khỏi bản nháp?',
          message:
              'Mục "${entry.displayName}" đang có ${entry.sets.length} hiệp '
              'trong bộ đệm chưa lưu. Thao tác này chỉ thay đổi bản nháp đang '
              'chỉnh sửa, chưa xóa dữ liệu trên máy chủ.',
          cancelLabel: 'Giữ lại',
          approveLabel: 'Bỏ mục bài tập',
          onCancel: () => closeWith(false),
          onApprove: () => closeWith(true),
        ),
      );
      if (!outcome.approved ||
          !mounted ||
          swapEpoch != _controllerSwapEpoch ||
          !identical(widget.controller, observed)) {
        return;
      }
      final latest = observed.state;
      if (_isBusyOrLockedEditor(latest) ||
          latest.editor.draft?.id != startDraftId) {
        return;
      }
      observed.removeExercise(entry.entryId, discardSets: true);
    } finally {
      if (mounted &&
          swapEpoch == _controllerSwapEpoch &&
          identical(widget.controller, observed)) {
        setState(() => _awaitingAsyncAction = false);
      }
    }
  }

  Future<void> _handleDiscardEdits() async {
    if (_awaitingAsyncAction) return;
    final observed = widget.controller;
    final current = observed.state;
    if (_isBusyOrLockedEditor(current) || !current.editor.hasUnsavedChanges) {
      return;
    }

    final swapEpoch = _controllerSwapEpoch;
    final startDraftId = current.editor.draft?.id;
    setState(() => _awaitingAsyncAction = true);
    try {
      final outcome = await _awaitOwnedDialog(
        observed: observed,
        builder: (dialogContext, closeWith) => _EditorGuardDialog(
          title: 'Bỏ toàn bộ thay đổi chưa lưu?',
          message:
              'Các chỉnh sửa chưa lưu trong buổi tập hiện tại sẽ bị hủy và '
              'quay về trạng thái đã lưu gần nhất (nếu có).',
          cancelLabel: 'Tiếp tục sửa',
          approveLabel: 'Bỏ thay đổi',
          onCancel: () => closeWith(false),
          onApprove: () => closeWith(true),
        ),
      );
      if (!outcome.approved ||
          !mounted ||
          swapEpoch != _controllerSwapEpoch ||
          !identical(widget.controller, observed)) {
        return;
      }
      final latest = observed.state;
      if (_isBusyOrLockedEditor(latest) ||
          latest.editor.draft?.id != startDraftId ||
          !latest.editor.hasUnsavedChanges) {
        return;
      }
      observed.discardEditorChanges();
    } finally {
      if (mounted &&
          swapEpoch == _controllerSwapEpoch &&
          identical(widget.controller, observed)) {
        setState(() => _awaitingAsyncAction = false);
      }
    }
  }

  Future<void> _handleSave(WorkoutStatus target) async {
    if (_awaitingAsyncAction || !widget.saveAvailable) return;
    final observed = widget.controller;
    final startState = observed.state;
    if (_isBusyOrLockedEditor(startState) || startState.editor.draft == null) {
      return;
    }

    final swapEpoch = _controllerSwapEpoch;
    final startDraftId = startState.editor.draft!.id;
    final needsDemotionApproval =
        target == WorkoutStatus.draft &&
        startState.editor.persisted?.status == WorkoutStatus.completed;

    setState(() => _awaitingAsyncAction = true);
    try {
      var confirmDemotion = false;
      if (needsDemotionApproval) {
        final demotion = await _awaitOwnedDialog(
          observed: observed,
          builder: (dialogContext, closeWith) => _EditorGuardDialog(
            title: 'Chuyển buổi đã hoàn thành về bản nháp?',
            message:
                'Buổi tập này đã được lưu ở trạng thái hoàn thành. Chuyển về '
                'bản nháp sẽ tạm loại buổi tập khỏi tổng hợp và PR cho đến khi '
                'bạn hoàn thành lại.',
            cancelLabel: 'Giữ nguyên',
            approveLabel: 'Xác nhận chuyển về nháp',
            onCancel: () => closeWith(false),
            onApprove: () => closeWith(true),
          ),
        );
        if (!demotion.approved ||
            !mounted ||
            swapEpoch != _controllerSwapEpoch ||
            !identical(widget.controller, observed)) {
          return;
        }
        final postDemotion = observed.state;
        if (_isBusyOrLockedEditor(postDemotion) ||
            postDemotion.editor.draft?.id != startDraftId) {
          return;
        }
        confirmDemotion = true;
      }

      final preview = await observed.prepareSave(
        target: target,
        confirmDemotion: confirmDemotion,
      );
      if (preview == null ||
          !mounted ||
          swapEpoch != _controllerSwapEpoch ||
          !identical(widget.controller, observed)) {
        return;
      }

      final afterPrepare = observed.state;
      if (preview.confirmation == null ||
          afterPrepare.phase != WorkoutWorkspacePhase.ready ||
          afterPrepare.tab != WorkoutWorkspaceTab.editor ||
          afterPrepare.editor.phase != WorkoutSessionPhase.preview ||
          !identical(afterPrepare.editor.preview, preview)) {
        return;
      }

      // Fresh observer attached ONLY after prepareSave settles so reviewing
      // notifications from prepareSave itself do not invalidate this dialog.
      final confirmation = await _awaitOwnedDialog(
        observed: observed,
        builder: (dialogContext, closeWith) {
          if (preview.warnings.isNotEmpty) {
            return WorkoutReviewWarningDialog(
              warnings: preview.warnings,
              onEdit: () => closeWith(false),
              onConfirm: () => closeWith(true),
            );
          }
          return _SaveConfirmDialog(
            target: target,
            draft: preview.command.draft,
            summary: preview.validation.summary,
            onCancel: () => closeWith(false),
            onConfirm: () => closeWith(true),
          );
        },
      );

      if (!mounted ||
          swapEpoch != _controllerSwapEpoch ||
          !identical(widget.controller, observed)) {
        return;
      }

      final beforeSend = observed.state;
      final stillExactPreview =
          beforeSend.phase == WorkoutWorkspacePhase.ready &&
          beforeSend.tab == WorkoutWorkspaceTab.editor &&
          beforeSend.editor.phase == WorkoutSessionPhase.preview &&
          identical(beforeSend.editor.preview, preview);

      if (!confirmation.approved) {
        if (!confirmation.invalidated && stillExactPreview) {
          observed.cancelPreview();
        }
        return;
      }

      if (!stillExactPreview || preview.confirmation == null) {
        return;
      }

      // Confirmation dialog is already closed; controller/frame expose saving.
      await observed.confirm(preview);
    } finally {
      if (mounted &&
          swapEpoch == _controllerSwapEpoch &&
          identical(widget.controller, observed)) {
        setState(() => _awaitingAsyncAction = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.controller.state;
    if (state.phase != WorkoutWorkspacePhase.ready) {
      return const NouraEmptyState(
        key: WorkoutSessionEditorPanel.maskedStateKey,
        icon: Icons.lock_outline_rounded,
        title: 'Trình ghi buổi tập đang tạm ẩn',
        message:
            'Nội dung chỉnh sửa chỉ hiển thị khi phiên đăng nhập và trạng thái '
            'lưu trữ sẵn sàng.',
      );
    }

    final draft = state.editor.draft;
    if (draft == null) {
      return const NouraEmptyState(
        key: WorkoutSessionEditorPanel.emptyDraftKey,
        icon: Icons.edit_note_rounded,
        title: 'Chưa mở buổi tập nào',
        message:
            'Hãy chọn "Buổi tập mới" hoặc mở một buổi tập từ mục Lịch sử để '
            'bắt đầu chỉnh sửa.',
      );
    }

    final interactive = _isInteractive(state);
    final lockedStandalone = _isBusyOrLockedEditor(state);
    final editorFields = state.editorFields;
    final validationErrors = state.editor.validation?.errors ?? const {};
    final titleError = validationErrors['title'];
    final dateError = validationErrors['date'];
    final generalErrors = <String>[
      for (final entry in validationErrors.entries)
        if (entry.key != 'title' &&
            entry.key != 'date' &&
            !entry.key.startsWith('set:'))
          entry.value,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (lockedStandalone) ...[
          NouraInlineMessage(
            key: WorkoutSessionEditorPanel.standaloneStatusKey,
            message: _lockedStatusMessage(state),
            tone: _lockedStatusTone(state.editor.phase),
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        if (state.actionMessage != null &&
            state.actionMessage!.trim().isNotEmpty) ...[
          NouraInlineMessage(
            key: WorkoutSessionEditorPanel.actionMessageKey,
            message: state.actionMessage!.trim(),
            tone: NouraMessageTone.error,
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        if (generalErrors.isNotEmpty) ...[
          NouraInlineMessage(
            key: WorkoutSessionEditorPanel.validationErrorsKey,
            message: generalErrors.join('\n'),
            tone: NouraMessageTone.error,
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        _buildDetailsCard(
          context,
          state: state,
          draft: draft,
          interactive: interactive,
          titleError: titleError,
          dateError: dateError,
        ),
        const SizedBox(height: AppSpacing.md),
        _buildCatalogSelectorCard(
          context,
          interactive: interactive,
          canAddExercise: editorFields?.canAddExercise ?? false,
        ),
        const SizedBox(height: AppSpacing.md),
        NouraSectionHeader(
          title: 'Bài tập trong buổi (${draft.exercises.length})',
          subtitle:
              'Thay đổi tại đây chỉ lưu ở bộ đệm cho tới khi bạn xác nhận lưu.',
        ),
        const SizedBox(height: AppSpacing.sm),
        if (draft.exercises.isEmpty)
          const NouraInlineMessage(
            message:
                'Chưa có bài tập nào trong buổi. Chọn bài từ danh mục phía '
                'trên để thêm.',
            tone: NouraMessageTone.information,
          )
        else
          for (var i = 0; i < draft.exercises.length; i++) ...[
            _buildExerciseEntry(
              context,
              entry: draft.exercises[i],
              index: i,
              state: state,
              interactive: interactive,
            ),
            if (i < draft.exercises.length - 1)
              const SizedBox(height: AppSpacing.md),
          ],
        const SizedBox(height: AppSpacing.lg),
        _buildActionFooter(context, state: state, interactive: interactive),
      ],
    );
  }

  Widget _buildDetailsCard(
    BuildContext context, {
    required WorkoutWorkspaceState state,
    required WorkoutSessionDraft draft,
    required bool interactive,
    required String? titleError,
    required String? dateError,
  }) {
    final persisted = state.editor.persisted;
    final persistedLabel = persisted == null
        ? 'Bản nháp mới (chưa lưu)'
        : persisted.status == WorkoutStatus.completed
        ? 'Đã hoàn thành (phiên bản ${persisted.version})'
        : 'Bản nháp đã lưu (phiên bản ${persisted.version})';

    return NouraSurface(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Thông tin buổi tập',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            key: WorkoutSessionEditorPanel.titleFieldKey,
            controller: _titleController,
            enabled: interactive,
            textInputAction: TextInputAction.done,
            onChanged: interactive
                ? (raw) => widget.controller.setTitle(raw)
                : null,
            decoration: InputDecoration(
              labelText: 'Tên buổi tập (tùy chọn)',
              hintText: 'Ví dụ: Thân trên A',
              errorText: titleError,
              errorMaxLines: 3,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          NouraOutlinedButton(
            key: WorkoutSessionEditorPanel.dateButtonKey,
            label: 'Ngày tập: ${_formatWorkoutDate(draft.date)}',
            leadingIcon: Icons.calendar_today_outlined,
            onPressed: interactive
                ? () {
                    unawaited(_handleChooseDate(draft.date));
                  }
                : null,
          ),
          if (dateError != null) ...[
            const SizedBox(height: AppSpacing.xs),
            NouraInlineMessage(
              message: dateError,
              tone: NouraMessageTone.error,
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xxs,
            children: [
              _ContextChip(label: persistedLabel),
              _ContextChip(label: 'Múi giờ: ${draft.timezoneIana}'),
              _ContextChip(
                label: 'Tạo lúc (UTC): ${_formatUtcAudit(draft.createdAt)}',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCatalogSelectorCard(
    BuildContext context, {
    required bool interactive,
    required bool canAddExercise,
  }) {
    final activeOptions = _activeCatalog;
    final selected = _selectedOption;
    final allowedSides = selected == null
        ? const <WorkoutSide>[]
        : [
            for (final side in WorkoutSide.values)
              if (selected.allowedSides.contains(side)) side,
          ];
    final canConfirmAdd =
        interactive &&
        canAddExercise &&
        selected != null &&
        _selectedSide != null &&
        selected.allowedSides.contains(_selectedSide);

    return NouraSurface(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Thêm bài tập từ danh mục',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: AppSpacing.xs),
          if (!canAddExercise) ...[
            const NouraInlineMessage(
              key: WorkoutSessionEditorPanel.exerciseCapNoticeKey,
              message: 'Đã đạt giới hạn tối đa số mục bài tập trong một buổi.',
              tone: NouraMessageTone.warning,
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          if (activeOptions.isEmpty)
            const NouraInlineMessage(
              key: WorkoutSessionEditorPanel.emptyCatalogKey,
              message:
                  'Danh mục bài tập khả dụng hiện trống. Chưa thể thêm bài mới '
                  'cho đến khi danh mục được cấp quyền tải.',
              tone: NouraMessageTone.information,
            )
          else ...[
            for (var i = 0; i < activeOptions.length; i++) ...[
              _CatalogOptionTile(
                key: WorkoutSessionEditorPanel.catalogOptionKey(
                  activeOptions[i],
                ),
                option: activeOptions[i],
                selected:
                    WorkoutSessionEditorPanel._optionKey(activeOptions[i]) ==
                    _selectedCatalogKey,
                enabled: interactive && canAddExercise,
                onTap: () {
                  final nextOption = activeOptions[i];
                  setState(() {
                    _selectedCatalogKey = WorkoutSessionEditorPanel._optionKey(
                      nextOption,
                    );
                    _selectedSide = nextOption.allowedSides.length == 1
                        ? nextOption.allowedSides.single
                        : (nextOption.allowedSides.contains(_selectedSide)
                              ? _selectedSide
                              : null);
                  });
                },
              ),
              if (i < activeOptions.length - 1)
                const SizedBox(height: AppSpacing.xs),
            ],
            if (selected != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Chọn bên thực hiện được phép:',
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final side in allowedSides)
                    _SideChoiceChip(
                      key: WorkoutSessionEditorPanel.catalogSideKey(side),
                      side: side,
                      selected: _selectedSide == side,
                      enabled: interactive && canAddExercise,
                      onTap: () => setState(() => _selectedSide = side),
                    ),
                ],
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            NouraOutlinedButton(
              key: WorkoutSessionEditorPanel.addExerciseButtonKey,
              label: 'Thêm bài tập',
              leadingIcon: Icons.add_rounded,
              onPressed: canConfirmAdd
                  ? () {
                      final added = widget.controller.addExercise(
                        selected,
                        _selectedSide!,
                      );
                      if (added && mounted) {
                        setState(() {
                          _selectedCatalogKey = null;
                          _selectedSide = null;
                        });
                      }
                    }
                  : null,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildExerciseEntry(
    BuildContext context, {
    required WorkoutExerciseDraft entry,
    required int index,
    required WorkoutWorkspaceState state,
    required bool interactive,
  }) {
    final fields = state.editorFields;
    final entryValidations = fields?.validations[entry.entryId];
    final canAddSets = fields?.canAddSets[entry.entryId] ?? false;
    final basisLabel = _resolveBasisLabel(entry);
    final entryKey = entryValidations != null
        ? WorkoutSessionEditorPanel.exerciseEntryKey(entry.entryId)
        : ValueKey<(String, int)>((entry.entryId, index));

    return KeyedSubtree(
      key: entryKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (entryValidations == null)
            _MissingEntryFieldsPlaceholder(
              key: WorkoutSessionEditorPanel.missingEntryFieldsKey(
                entry.entryId,
              ),
              entry: entry,
              basisLabel: basisLabel,
            )
          else ...[
            if (!canAddSets) ...[
              NouraInlineMessage(
                key: WorkoutSessionEditorPanel.setCapNoticeKey(entry.entryId),
                message:
                    'Đã đạt giới hạn số hiệp cho bài hoặc buổi tập này; không '
                    'thể thêm hoặc nhân bản hiệp mới.',
                tone: NouraMessageTone.warning,
              ),
              const SizedBox(height: AppSpacing.xs),
            ],
            WorkoutExerciseCard(
              key: ValueKey(entry.entryId),
              input: entry,
              basisLabel: basisLabel,
              validations: entryValidations,
              enabled: interactive,
              onLoadChanged: (setId, raw) => widget.controller.updateSet(
                entry.entryId,
                setId,
                loadText: raw,
              ),
              onRepsChanged: (setId, raw) => widget.controller.updateSet(
                entry.entryId,
                setId,
                repsText: raw,
              ),
              onKindChanged: (setId, kind) =>
                  widget.controller.updateSet(entry.entryId, setId, kind: kind),
              onPerformedChanged: (setId, performed) => widget.controller
                  .updateSet(entry.entryId, setId, performed: performed),
              onDuplicate: (setId) {
                if (!canAddSets) return;
                widget.controller.duplicateSet(entry.entryId, setId);
              },
              onDelete: (setId) =>
                  widget.controller.removeSet(entry.entryId, setId),
              onAddSet: () {
                if (!canAddSets) return;
                widget.controller.addSet(entry.entryId);
              },
            ),
          ],
          const SizedBox(height: AppSpacing.xs),
          Align(
            alignment: Alignment.centerRight,
            child: _RemoveEntryButton(
              key: WorkoutSessionEditorPanel.removeExerciseButtonKey(
                entry.entryId,
              ),
              entryName: entry.displayName,
              entryId: entry.entryId,
              enabled: interactive && entryValidations != null,
              onPressed: () {
                unawaited(_handleRemoveExercise(entry));
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionFooter(
    BuildContext context, {
    required WorkoutWorkspaceState state,
    required bool interactive,
  }) {
    final canDiscard = interactive && state.editor.hasUnsavedChanges;
    final isReviewing =
        state.editor.phase == WorkoutSessionPhase.reviewing ||
        state.editor.phase == WorkoutSessionPhase.saving;

    return NouraSurface(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NouraPrimaryButton(
            key: WorkoutSessionEditorPanel.completeSessionButtonKey,
            label: 'Hoàn thành buổi tập',
            isLoading: isReviewing,
            onPressed: interactive && widget.saveAvailable
                ? () {
                    unawaited(_handleSave(WorkoutStatus.completed));
                  }
                : null,
          ),
          const SizedBox(height: AppSpacing.sm),
          NouraOutlinedButton(
            key: WorkoutSessionEditorPanel.saveDraftButtonKey,
            label: 'Lưu bản nháp',
            onPressed: interactive && widget.saveAvailable
                ? () {
                    unawaited(_handleSave(WorkoutStatus.draft));
                  }
                : null,
          ),
          const SizedBox(height: AppSpacing.sm),
          NouraOutlinedButton(
            key: WorkoutSessionEditorPanel.discardEditsButtonKey,
            label: 'Bỏ thay đổi chưa lưu',
            onPressed: canDiscard
                ? () {
                    unawaited(_handleDiscardEdits());
                  }
                : null,
          ),
        ],
      ),
    );
  }

  static String _lockedStatusMessage(WorkoutWorkspaceState state) {
    final supplied = state.editor.message?.trim();
    if (supplied != null && supplied.isNotEmpty) return supplied;
    return switch (state.editor.phase) {
      WorkoutSessionPhase.restoring =>
        'Đang kiểm tra hàng đợi lưu cục bộ trước khi cho phép chỉnh sửa...',
      WorkoutSessionPhase.loading => 'Đang tải dữ liệu buổi tập...',
      WorkoutSessionPhase.reviewing => 'Đang lấy xem trước từ máy chủ...',
      WorkoutSessionPhase.saving =>
        'Đang lưu buổi tập; các trường nhập liệu tạm khóa.',
      WorkoutSessionPhase.conflict =>
        'Buổi tập có xung đột phiên bản; cần tải lại trước khi chỉnh sửa tiếp.',
      WorkoutSessionPhase.ambiguous ||
      WorkoutSessionPhase.queueFailed ||
      WorkoutSessionPhase.cleanupFailed ||
      WorkoutSessionPhase.legacyPending =>
        'Đang có yêu cầu lưu chờ xử lý; trình chỉnh sửa tạm khóa.',
      _ => 'Trình chỉnh sửa hiện đang tạm khóa.',
    };
  }

  static NouraMessageTone _lockedStatusTone(WorkoutSessionPhase phase) =>
      switch (phase) {
        WorkoutSessionPhase.restoring ||
        WorkoutSessionPhase.loading ||
        WorkoutSessionPhase.reviewing ||
        WorkoutSessionPhase.saving => NouraMessageTone.information,
        WorkoutSessionPhase.ambiguous ||
        WorkoutSessionPhase.cleanupFailed => NouraMessageTone.warning,
        _ => NouraMessageTone.error,
      };
}

class _ContextChip extends StatelessWidget {
  const _ContextChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xs,
        vertical: AppSpacing.xxs,
      ),
      decoration: BoxDecoration(
        color: AppColors.surfaceInteractive,
        borderRadius: BorderRadius.circular(AppRadii.small),
        border: Border.all(color: AppColors.divider),
      ),
      child: Text(label, style: Theme.of(context).textTheme.labelSmall),
    );
  }
}

class _CatalogOptionTile extends StatelessWidget {
  const _CatalogOptionTile({
    required this.option,
    required this.selected,
    required this.enabled,
    required this.onTap,
    super.key,
  });

  final WorkoutCatalogOption option;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final modeText = _modeLabel(option.mode);
    final semanticLabel =
        '${option.displayName}, ${option.basisLabel}, $modeText, '
        'mã ${option.exerciseId}, phiên bản ${option.catalogVersion}';

    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      label: semanticLabel,
      excludeSemantics: true,
      onTap: enabled ? onTap : null,
      child: Material(
        color: !enabled
            ? AppColors.background
            : selected
            ? AppColors.surfaceSelected
            : AppColors.surfacePrimary,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.control),
          side: BorderSide(
            color: !enabled
                ? AppColors.divider
                : selected
                ? AppColors.fitnessSuccess
                : AppColors.divider,
            width: selected ? 1.5 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onTap : null,
          focusColor: AppColors.focus.withValues(alpha: 0.14),
          hoverColor: AppColors.surfaceInteractive,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: AppSizes.touchTarget,
              minHeight: AppSizes.touchTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.sm),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    selected
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: AppSizes.iconMedium,
                    color: !enabled
                        ? AppColors.textDisabled
                        : selected
                        ? AppColors.fitnessSuccess
                        : AppColors.textSecondary,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          option.displayName,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(
                                color: enabled
                                    ? AppColors.textPrimary
                                    : AppColors.textDisabled,
                              ),
                        ),
                        const SizedBox(height: AppSpacing.xxs),
                        Text(
                          '${option.basisLabel} • $modeText',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: AppSpacing.xxs),
                        Text(
                          'ID: ${option.exerciseId} • ${option.catalogVersion}',
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SideChoiceChip extends StatelessWidget {
  const _SideChoiceChip({
    required this.side,
    required this.selected,
    required this.enabled,
    required this.onTap,
    super.key,
  });

  final WorkoutSide side;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = _sideLabel(side);
    final foreground = !enabled
        ? AppColors.textDisabled
        : selected
        ? AppColors.primary
        : AppColors.textPrimary;

    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      label: 'Bên thực hiện: $label',
      excludeSemantics: true,
      onTap: enabled ? onTap : null,
      child: Material(
        color: !enabled
            ? AppColors.background
            : selected
            ? AppColors.secondaryContainer
            : AppColors.surfaceInteractive,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.control),
          side: BorderSide(
            color: !enabled
                ? AppColors.divider
                : selected
                ? AppColors.primary
                : AppColors.divider,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onTap : null,
          focusColor: AppColors.focus.withValues(alpha: 0.14),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: AppSizes.touchTarget,
              minHeight: AppSizes.touchTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.xs,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    selected
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: AppSizes.iconSmall,
                    color: foreground,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Text(
                    label,
                    style: Theme.of(
                      context,
                    ).textTheme.labelLarge?.copyWith(color: foreground),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RemoveEntryButton extends StatelessWidget {
  const _RemoveEntryButton({
    required this.entryName,
    required this.entryId,
    required this.enabled,
    required this.onPressed,
    super.key,
  });

  final String entryName;
  final String entryId;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final color = enabled ? AppColors.error : AppColors.textDisabled;
    return Semantics(
      button: true,
      enabled: enabled,
      label: 'Bỏ mục bài tập $entryName ($entryId)',
      excludeSemantics: true,
      onTap: enabled ? onPressed : null,
      child: TextButton.icon(
        onPressed: enabled ? onPressed : null,
        style: TextButton.styleFrom(
          minimumSize: const Size(AppSizes.touchTarget, AppSizes.touchTarget),
          foregroundColor: color,
        ),
        icon: Icon(Icons.delete_outline_rounded, color: color),
        label: Text('Bỏ mục bài tập', style: TextStyle(color: color)),
      ),
    );
  }
}

class _MissingEntryFieldsPlaceholder extends StatelessWidget {
  const _MissingEntryFieldsPlaceholder({
    required this.entry,
    required this.basisLabel,
    super.key,
  });

  final WorkoutExerciseDraft entry;
  final String basisLabel;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      enabled: false,
      child: NouraSurface(
        color: AppColors.background,
        borderColor: AppColors.warning.withValues(alpha: 0.45),
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              entry.displayName,
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(color: AppColors.textDisabled),
            ),
            const SizedBox(height: AppSpacing.xxs),
            Text(
              '$basisLabel • Mã mục: ${entry.entryId}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: AppSpacing.sm),
            const NouraInlineMessage(
              message:
                  'Chưa có trạng thái kiểm tra trường cho mục bài tập này. '
                  'Mục đang tạm khóa; hãy thử tải lại hoặc bỏ mục để tiếp tục.',
              tone: NouraMessageTone.warning,
            ),
          ],
        ),
      ),
    );
  }
}

class _EditorGuardDialog extends StatelessWidget {
  const _EditorGuardDialog({
    required this.title,
    required this.message,
    required this.cancelLabel,
    required this.approveLabel,
    required this.onCancel,
    required this.onApprove,
  });

  final String title;
  final String message;
  final String cancelLabel;
  final String approveLabel;
  final VoidCallback onCancel;
  final VoidCallback onApprove;

  @override
  Widget build(BuildContext context) {
    final viewportHeight = MediaQuery.sizeOf(context).height;
    final maxHeight = viewportHeight > 0
        ? viewportHeight * 0.85
        : double.infinity;

    return Semantics(
      scopesRoute: true,
      explicitChildNodes: true,
      label: title,
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.lg,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: AppSizes.readableContentWidth,
            maxHeight: maxHeight,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: AppSpacing.sm),
                Text(message, style: Theme.of(context).textTheme.bodyMedium),
                const SizedBox(height: AppSpacing.lg),
                NouraOutlinedButton(
                  key: WorkoutSessionEditorPanel.guardDialogCancelKey,
                  label: cancelLabel,
                  onPressed: onCancel,
                ),
                const SizedBox(height: AppSpacing.sm),
                NouraPrimaryButton(
                  key: WorkoutSessionEditorPanel.guardDialogApproveKey,
                  label: approveLabel,
                  onPressed: onApprove,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SaveConfirmDialog extends StatelessWidget {
  const _SaveConfirmDialog({
    required this.target,
    required this.draft,
    required this.summary,
    required this.onCancel,
    required this.onConfirm,
  });

  final WorkoutStatus target;
  final WorkoutSessionDraft draft;
  final WorkoutSummary? summary;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;

  @override
  Widget build(BuildContext context) {
    final isCompleting = target == WorkoutStatus.completed;
    final title = isCompleting
        ? 'Xác nhận hoàn thành buổi tập?'
        : 'Xác nhận lưu bản nháp?';
    final statusText = isCompleting ? 'Hoàn thành buổi tập' : 'Bản nháp';
    final viewportHeight = MediaQuery.sizeOf(context).height;
    final maxHeight = viewportHeight > 0
        ? viewportHeight * 0.85
        : double.infinity;

    return Semantics(
      scopesRoute: true,
      explicitChildNodes: true,
      label: title,
      child: Dialog(
        key: WorkoutSessionEditorPanel.saveConfirmDialogKey,
        insetPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.lg,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: AppSizes.readableContentWidth,
            maxHeight: maxHeight,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'Trạng thái lưu: $statusText\n'
                  'Ngày tập: ${_formatWorkoutDate(draft.date)} • '
                  'Múi giờ: ${draft.timezoneIana}',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                if (summary != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  NouraInlineMessage(
                    message:
                        'Tổng hợp xem trước: ${summary!.exerciseCount} bài thực '
                        'hiện • ${summary!.workingSets} hiệp chính '
                        '(${summary!.loadedWorkingSets} có tải ngoài, '
                        '${summary!.repsOnlyWorkingSets} tự trọng) • Khối lượng '
                        'ngoài: '
                        '${summary!.externalVolumeDecimal == null ? 'N/A' : '${summary!.externalVolumeDecimal} kg·rep'}.',
                    tone: NouraMessageTone.information,
                  ),
                ] else ...[
                  const SizedBox(height: AppSpacing.sm),
                  const NouraInlineMessage(
                    message:
                        'Bản nháp được lưu để tiếp tục sau và chưa tính vào '
                        'tổng hợp hay PR của buổi hoàn thành.',
                    tone: NouraMessageTone.information,
                  ),
                ],
                const SizedBox(height: AppSpacing.lg),
                NouraOutlinedButton(
                  key: WorkoutSessionEditorPanel.guardDialogCancelKey,
                  label: 'Quay lại chỉnh sửa',
                  onPressed: onCancel,
                ),
                const SizedBox(height: AppSpacing.sm),
                NouraPrimaryButton(
                  key: WorkoutSessionEditorPanel.guardDialogApproveKey,
                  label: isCompleting
                      ? 'Xác nhận hoàn thành'
                      : 'Xác nhận lưu nháp',
                  onPressed: onConfirm,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _formatWorkoutDate(WorkoutDate date) {
  final parts = date.value.split('-');
  return '${parts[2]}/${parts[1]}/${parts[0]}';
}

String _formatUtcAudit(DateTime utc) {
  final iso = utc.toUtc().toIso8601String();
  return iso.length >= 16
      ? '${iso.substring(0, 10)} ${iso.substring(11, 16)}Z'
      : iso;
}

String _sideLabel(WorkoutSide side) => switch (side) {
  WorkoutSide.bilateral => 'Hai bên',
  WorkoutSide.left => 'Trái',
  WorkoutSide.right => 'Phải',
};

String _modeLabel(WorkoutLoadMode mode) => switch (mode) {
  WorkoutLoadMode.externalTotal => 'Tổng tải ngoài',
  WorkoutLoadMode.repsOnly => 'Tự trọng — chỉ đếm số lần',
};
