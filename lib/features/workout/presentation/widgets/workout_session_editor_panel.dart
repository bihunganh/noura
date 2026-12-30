import 'dart:async';
import '../../../history_hint.dart';

import 'package:flutter/material.dart';

import '../../planner/book.dart';
import '../../planner/live_training.dart';
import 'workout_exercise_title.dart';
import 'workout_beginner_guide.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/catalog_art.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/noura_buttons.dart';
import '../../../../core/widgets/noura_empty_state.dart';
import '../../../../core/widgets/noura_inline_message.dart';
import '../../../../core/widgets/noura_surface.dart';
import '../../../assistant/application/module_actions.dart';
import '../../application/workout_draft_editor.dart';
import '../../data/supabase_workout_read_gateway.dart' show newWorkoutUuid;
import '../../application/workout_personal.dart';
import 'workout_personal_form.dart';
import '../../application/workout_catalog_option.dart';
import '../../application/workout_library.dart';
import '../../application/workout_guide.dart';
import '../../application/workout_guide_data.dart';
import 'workout_library_filters.dart';
import '../../application/workout_history_controller.dart';
import '../../application/workout_session_controller.dart';
import '../../application/workout_session_draft.dart';
import '../../application/workout_sentence.dart';
import '../../application/workout_workspace_controller.dart';
import '../../domain/workout.dart';
import '../../domain/workout_summary.dart';
import 'workout_exercise_card.dart';
import 'workout_review_warning_dialog.dart';
import 'workout_sentence_panel.dart';
import 'workout_set_assistant.dart';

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
    this.createPersonal,
    this.checkPersonal,
    this.onStartWithExercise,
    super.key,
  });

  final WorkoutWorkspaceController controller;
  final bool saveAvailable;
  final WorkoutPersonalCreate? createPersonal;
  final WorkoutPersonalCreate? checkPersonal;
  final List<WorkoutCatalogOption> catalog;
  final WorkoutDateChooser chooseDate;

  /// In standalone library mode, picking an exercise starts a new local
  /// draft only after explicit confirmation through the owning workspace.
  final void Function(WorkoutCatalogOption option, WorkoutSide side)?
  onStartWithExercise;

  static const maskedStateKey = Key('workout-editor-masked');
  static const emptyDraftKey = Key('workout-editor-empty-draft');
  static const standaloneStatusKey = Key('workout-editor-standalone-status');
  static const titleFieldKey = Key('workout-editor-title');
  static const dateButtonKey = Key('workout-editor-date-button');
  static const actionMessageKey = Key('workout-editor-action-message');
  static const validationErrorsKey = Key('workout-editor-validation-errors');
  static const searchKey = Key('workout-library-search');
  static const personalKey = Key('workout-library-personal');
  static const allKey = Key('workout-library-all');
  static const searchClearKey = Key('workout-library-clear');
  static Key pinKey(WorkoutCatalogOption option) =>
      ValueKey(('pin', _optionKey(option)));

  static const emptyCatalogKey = Key('workout-editor-empty-catalog');
  static const openCatalogKey = Key('workout-editor-open-catalog');
  static const addExerciseButtonKey = Key('workout-editor-add-exercise');
  static const exerciseCapNoticeKey = Key('workout-editor-exercise-cap');
  static const discardEditsButtonKey = Key('workout-editor-discard-edits');
  static const moreActionsKey = Key('workout-editor-more-actions');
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
  final _trainingKey = GlobalKey<LiveTrainerState>();
  late final TextEditingController _titleController;
  int _controllerSwapEpoch = 0;
  bool _awaitingAsyncAction = false;
  String? _lastDraftId;
  WorkoutSavedSession? _lastPersisted;
  WorkoutWorkspacePhase? _lastGlobalPhase;
  WorkoutCatalogOptionKey? _selectedCatalogKey;
  WorkoutSide? _selectedSide;
  bool _catalogOpen = false;
  int _catalogPage = 0;
  final _search = TextEditingController();
  final _pinned = <WorkoutCatalogOptionKey>{};
  bool _personal = false;
  bool _creatingPersonal = false;
  String? _justCreated;
  String? _muscle;
  String? _equipment;
  WorkoutHistoryState? _cachedHistory;
  late WorkoutLibrary _library;

  void _clearFilters() {
    _search.value = TextEditingValue.empty;
    _catalogPage = 0;
    _personal = false;
    _creatingPersonal = false;
    _justCreated = null;
    _muscle = null;
    _equipment = null;
  }

  void _clearChoice() {
    _selectedCatalogKey = null;
    _selectedSide = null;
  }

  void _setPersonal(bool personal) {
    setState(() {
      _personal = personal;
      _catalogPage = 0;
      _clearChoice();
    });
  }

  final _addedAnchor = GlobalKey();
  String? _addedEntryId;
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
    _search.dispose();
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
        (draft == null && widget.onStartWithExercise == null) ||
        draft?.id != _lastDraftId ||
        !identical(persisted, _lastPersisted);

    _lastGlobalPhase = state.phase;
    _lastDraftId = draft?.id;
    _lastPersisted = persisted;

    if (contextReset) {
      _catalogOpen = false;
      _clearFilters();
      _pinned.clear();
      _cachedHistory = null;
      _library = WorkoutLibrary(state.history);
      _addedEntryId = null;
    }
    if (draft == null) {
      if (!contextReset && widget.onStartWithExercise != null) {
        _reconcileCatalogSelection();
        return;
      }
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
    return 'Thiết bị chưa xác định';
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
          title: 'Bỏ bài tập khỏi bản nháp?',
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
                'bản nháp sẽ tạm loại buổi tập khỏi thống kê và kỷ lục cho đến khi '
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

      final history = afterPrepare.history;
      final historyNote =
          target == WorkoutStatus.completed &&
              history.phase == WorkoutHistoryPhase.ready
          ? loadHint(
              observed.signedOwner,
              preview.command.draft,
              history.sessions.where(history.scope.contains),
            )
          : null;

      // Fresh observer attached ONLY after prepareSave settles so reviewing
      // notifications from prepareSave itself do not invalidate this dialog.
      final confirmTime = Stopwatch();
      final confirmation = await _awaitOwnedDialog(
        observed: observed,
        builder: (dialogContext, closeWith) {
          if (preview.warnings.isNotEmpty) {
            return WorkoutReviewWarningDialog(
              warnings: preview.warnings,
              historyNote: historyNote,
              draft: preview.command.draft,
              onEdit: () => closeWith(false),
              onConfirm: () => closeWith(true),
            );
          }
          return _SaveConfirmDialog(
            target: target,
            draft: preview.command.draft,
            summary: preview.validation.summary,
            historyNote: historyNote,
            onCancel: () => closeWith(false),
            onConfirm: () {
              confirmTime.start();
              closeWith(true);
            },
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
      _trainingKey.currentState?.beforeSave();
      if (const bool.fromEnvironment('NOURA_M6_PROFILE_DEV') &&
          confirmTime.isRunning) {
        debugPrint(
          'NOURA86 stage=dialog us=${confirmTime.elapsedMicroseconds} result=ok',
        );
      }
      final accepted = await observed.confirm(preview);
      if (const bool.fromEnvironment('NOURA_M6_PROFILE_DEV') &&
          confirmTime.isRunning) {
        debugPrint(
          'NOURA86 stage=confirmTotal us=${confirmTime.elapsedMicroseconds} result=${accepted ? 'ok' : 'unconfirmed'}',
        );
      }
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

    if (widget.onStartWithExercise != null &&
        state.tab == WorkoutWorkspaceTab.history &&
        state.canNavigate &&
        state.editor.pending == null &&
        !state.requiresDiscardConfirmation) {
      return _buildCatalogSelectorCard(
        context,
        interactive: true,
        canAddExercise: true,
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

    final book = PlanBook.maybeOf(context);
    final liveLayout =
        book != null && book.ready && book.active && draft.exercises.isNotEmpty;
    final content = Column(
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
        if (!liveLayout)
          _buildDetailsCard(
            context,
            state: state,
            draft: draft,
            interactive: interactive,
            titleError: titleError,
            dateError: dateError,
          ),
        const SizedBox(height: AppSpacing.md),
        if (const bool.fromEnvironment('NOURA_M5_MODULE_TEXT') &&
            widget.saveAvailable &&
            interactive &&
            draft.exercises.isEmpty &&
            state.editor.persisted == null &&
            state.editor.preview == null &&
            state.editor.pending == null &&
            (editorFields?.canAddExercise ?? false) &&
            _activeCatalog.isNotEmpty) ...[
          WorkoutSentencePanel(
            key: ObjectKey(widget.controller.inputScope),
            catalog: _activeCatalog,
            dateLabel: _formatWorkoutDate(draft.date),
            isToday: () => widget.controller.draftIsToday,
            refreshToday: widget.controller.ensureDraftToday,
            isYesterday: () =>
                widget.controller.draftMatchesDay(yesterday: true),
            refreshYesterday: () =>
                widget.controller.ensureDraftDay(yesterday: true),
            onStage: (groups) {
              if (!mounted) return false;
              final workspace = widget.controller;
              final current = workspace.state;
              if (!widget.saveAvailable ||
                  !_isInteractive(current) ||
                  !identical(current.editor, state.editor) ||
                  !identical(current.editor.draft, draft) ||
                  draft.exercises.isNotEmpty ||
                  current.editor.persisted != null ||
                  current.editor.preview != null ||
                  current.editor.pending != null ||
                  groups.any(
                    (g) =>
                        g.option.retired || !widget.catalog.contains(g.option),
                  )) {
                return false;
              }
              try {
                final next = stageWorkoutSentence(
                  draft,
                  groups,
                  WorkoutDraftEditor(newId: newWorkoutUuid),
                );
                if (!identical(workspace.state.editor, current.editor) ||
                    !workspace.edit(next)) {
                  return false;
                }
                _selectedCatalogKey = null;
                _selectedSide = null;
                _catalogOpen = false;
                _clearFilters();
                return true;
              } on FormatException {
                return false;
              }
            },
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        if (draft.exercises.isNotEmpty) ...[
          for (var i = 0; i < draft.exercises.length; i++) ...[
            if (_addedEntryId == draft.exercises[i].entryId)
              SizedBox(key: _addedAnchor),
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
        ],
        const SizedBox(height: AppSpacing.lg),
        if (liveLayout) ...[
          _buildDetailsCard(
            context,
            state: state,
            draft: draft,
            interactive: interactive,
            titleError: titleError,
            dateError: dateError,
            showDate: false,
          ),
          const SizedBox(height: 8),
        ],
        if (draft.exercises.isEmpty ||
            _catalogOpen ||
            !(editorFields?.canAddExercise ?? false))
          _buildCatalogSelectorCard(
            context,
            interactive: interactive,
            canAddExercise: editorFields?.canAddExercise ?? false,
          )
        else
          NouraOutlinedButton(
            key: WorkoutSessionEditorPanel.openCatalogKey,
            label: 'Thêm bài',
            leadingIcon: Icons.add_rounded,
            onPressed: interactive
                ? () => setState(() => _catalogOpen = true)
                : null,
          ),
        const SizedBox(height: 12),
        _buildActionFooter(context, state: state, interactive: interactive),
      ],
    );
    if (book == null || !book.ready || !book.active) return content;
    return LiveTrainer(
      key: _trainingKey,
      dateAction: !liveLayout
          ? null
          : TextButton.icon(
              key: WorkoutSessionEditorPanel.dateButtonKey,
              style: TextButton.styleFrom(
                backgroundColor: AppColors.of(context).surfaceSelected,
                foregroundColor: AppColors.of(context).textPrimary,
                minimumSize: const Size(48, 40),
              ),
              icon: const Icon(Icons.calendar_today_outlined, size: 16),
              onPressed: interactive
                  ? () => unawaited(_handleChooseDate(draft.date))
                  : null,
              label: Text(_formatWorkoutDate(draft.date)),
            ),
      book: book,
      draft: draft,
      observed: widget.controller,
      enabled: interactive,
      child: content,
    );
  }

  Widget _buildDetailsCard(
    BuildContext context, {
    required WorkoutWorkspaceState state,
    required WorkoutSessionDraft draft,
    required bool interactive,
    required String? titleError,
    required String? dateError,
    bool showDate = true,
  }) {
    final persisted = state.editor.persisted;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (persisted != null) ...[
          Text(
            persisted.status == WorkoutStatus.completed
                ? 'Buổi tập đã hoàn thành'
                : 'Bản nháp đã lưu',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 12),
        ],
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
        if (showDate)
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
          NouraInlineMessage(message: dateError, tone: NouraMessageTone.error),
        ],
      ],
    );
  }

  Widget _buildCatalogSelectorCard(
    BuildContext context, {
    required bool interactive,
    required bool canAddExercise,
  }) {
    final catalog = _activeCatalog;
    final history = widget.controller.state.history;
    if (!identical(_cachedHistory, history)) {
      _cachedHistory = history;
      _library = WorkoutLibrary(history);
    }
    bool pinned(WorkoutCatalogOption option) =>
        _pinned.contains(WorkoutSessionEditorPanel._optionKey(option));
    bool personal(WorkoutCatalogOption option) =>
        pinned(option) ||
        WorkoutPersonalRequest.describe(option) != null ||
        _library.lastSeen(option) != null;

    bool filter(WorkoutGuide? guide) =>
        (_muscle == null || guide?.muscle == _muscle) &&
        (_equipment == null || guide?.equipment == _equipment);
    final catalogIds = widget.catalog.map((o) => o.exerciseId).toSet();
    final previews = [
      if (!_personal)
        for (final guide in workoutGuides.values)
          if (!catalogIds.contains(guide.id) &&
              filter(guide) &&
              WorkoutLibrary.guideMatches(guide, _search.text))
            guide,
    ];
    final matches = catalog
        .where(
          (option) =>
              (!_personal || personal(option)) &&
              filter(WorkoutLibrary.describe(option)) &&
              WorkoutLibrary.matches(option, _search.text),
        )
        .toList();
    if (_personal) {
      matches.sort((a, b) {
        if (a.exerciseId != b.exerciseId) {
          if (a.exerciseId == _justCreated) return -1;
          if (b.exerciseId == _justCreated) return 1;
        }
        if (pinned(a) != pinned(b)) return pinned(a) ? -1 : 1;
        final dateA = _library.lastSeen(a);
        final dateB = _library.lastSeen(b);
        if (dateA == null && dateB != null) return 1;
        if (dateB == null && dateA != null) return -1;
        return dateB?.compareTo(dateA!) ??
            a.displayName.compareTo(b.displayName);
      });
    }
    WorkoutLibrary.prioritizeNames(matches, _search.text, (o) => o.displayName);
    WorkoutLibrary.prioritizeNames(previews, _search.text, (g) => g.name);
    const limit = 6;
    final pages = (matches.length / limit).ceil();
    final page = pages == 0 ? 0 : _catalogPage.clamp(0, pages - 1);
    final shown = matches.skip(page * limit).take(limit).toList();
    final selected = shown.contains(_selectedOption) ? _selectedOption : null;
    final activeOptions = selected == null ? shown : [selected];
    final enabled = interactive && canAddExercise;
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
          Row(
            children: [
              Expanded(
                child: Text(
                  'Thư viện bài tập',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              if (_catalogOpen)
                IconButton(
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  tooltip: 'Thu gọn danh mục',
                  onPressed: () => setState(() {
                    _catalogOpen = false;
                    _clearFilters();
                    _selectedCatalogKey = null;
                    _selectedSide = null;
                  }),
                  icon: const Icon(Icons.close_rounded),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          if (!canAddExercise) ...[
            const NouraInlineMessage(
              key: WorkoutSessionEditorPanel.exerciseCapNoticeKey,
              message: 'Đã đạt số bài tối đa cho một buổi.',
              tone: NouraMessageTone.warning,
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          if (_creatingPersonal && widget.createPersonal != null)
            WorkoutPersonalForm(
              key: ValueKey((_controllerSwapEpoch, _lastDraftId)),
              enabled: enabled,
              create: widget.createPersonal!,
              check: widget.checkPersonal,
              onCancel: () => setState(() => _creatingPersonal = false),
              onCreated: (id) => setState(() {
                _clearFilters();
                _personal = true;
                _justCreated = id;
                _clearChoice();
              }),
            )
          else if (catalog.isEmpty)
            const NouraInlineMessage(
              key: WorkoutSessionEditorPanel.emptyCatalogKey,
              message: 'Chưa có bài tập để chọn. Hãy thử lại sau.',
              tone: NouraMessageTone.information,
            )
          else ...[
            if (selected == null) ...[
              TextField(
                key: WorkoutSessionEditorPanel.searchKey,
                controller: _search,
                enabled: enabled,
                autocorrect: false,
                hintLocales: const [Locale('vi', 'VN')],
                enableIMEPersonalizedLearning: false,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  labelText: 'Tìm bài tập',
                  hintText: 'Tên bài hoặc dụng cụ',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : IconButton(
                          key: WorkoutSessionEditorPanel.searchClearKey,
                          tooltip: 'Xóa từ khóa',
                          icon: const Icon(Icons.close_rounded),
                          onPressed: enabled
                              ? () => setState(() {
                                  _search.clear();
                                  _catalogPage = 0;
                                  _clearChoice();
                                })
                              : null,
                        ),
                ),
                onChanged: (_) => setState(() {
                  _catalogPage = 0;
                  _clearChoice();
                }),
              ),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.sm,
                children: [
                  for (final mine in [false, true])
                    ChoiceChip(
                      key: mine
                          ? WorkoutSessionEditorPanel.personalKey
                          : WorkoutSessionEditorPanel.allKey,
                      selected: _personal == mine,
                      showCheckmark: false,
                      label: Text(mine ? 'Bài của tôi' : 'Tất cả'),
                      onSelected: enabled ? (_) => _setPersonal(mine) : null,
                    ),
                ],
              ),
              if (_personal && widget.createPersonal != null)
                TextButton.icon(
                  key: const Key('workout-personal-create'),
                  onPressed: enabled
                      ? () => setState(() => _creatingPersonal = true)
                      : null,
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Tạo bài cá nhân'),
                ),
              WorkoutLibraryFilters(
                enabled: enabled,
                muscle: _muscle,
                equipment: _equipment,
                update: (muscle, equipment) => setState(() {
                  _muscle = muscle;
                  _equipment = equipment;
                  _catalogPage = 0;
                  _clearChoice();
                }),
              ),
              if (_personal)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                  child: Text(
                    _library.available
                        ? widget.createPersonal != null
                              ? 'Bài riêng, bài đã tập trong lịch sử đang xem và bài ghim tạm cho buổi này.'
                              : 'Bài đã tập trong lịch sử đang xem và bài ghim tạm cho buổi này.'
                        : 'Chưa tải được lịch sử. Bạn vẫn có thể ghim bài cho buổi này.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              const SizedBox(height: AppSpacing.xs),
              if (enabled && activeOptions.isNotEmpty) ...[
                Text(
                  'Chạm tên để chọn, chạm sao để ghim.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: AppSpacing.xs),
              ],
              if (activeOptions.isEmpty) ...[
                Text(
                  _personal && !catalog.any(personal)
                      ? 'Chạm ngôi sao cạnh một bài trong Tất cả để ghim.'
                      : previews.isNotEmpty
                      ? 'Chỉ có bài tham khảo cho lựa chọn này.'
                      : 'Chưa tìm thấy bài phù hợp. Thử tên ngắn hơn hoặc tên dụng cụ.',
                ),
                TextButton(
                  onPressed: enabled
                      ? () => setState(() {
                          _clearFilters();
                          _clearChoice();
                        })
                      : null,
                  child: const Text('Xem toàn bộ thư viện'),
                ),
              ],
            ] else
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: enabled ? () => setState(_clearChoice) : null,
                  icon: const Icon(Icons.arrow_back_rounded),
                  label: const Text('Chọn bài khác'),
                ),
              ),
            if (selected == null && pages > 1)
              WorkoutLibraryPager(
                page: page,
                count: pages,
                onPage: enabled
                    ? (value) => setState(() {
                        _catalogPage = value;
                        _clearChoice();
                      })
                    : null,
              ),
            for (final option in activeOptions) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _CatalogOptionTile(
                      key: WorkoutSessionEditorPanel.catalogOptionKey(option),
                      option: option,
                      lastSeen: _library.lastSeen(option),
                      selected: option == selected,
                      enabled: enabled,
                      onTap: () {
                        FocusScope.of(context).unfocus();
                        setState(() {
                          if (selected == option) {
                            _clearChoice();
                            return;
                          }
                          _selectedCatalogKey =
                              WorkoutSessionEditorPanel._optionKey(option);
                          _selectedSide = option.allowedSides.length == 1
                              ? option.allowedSides.single
                              : null;
                        });
                      },
                    ),
                  ),
                  if (selected == null)
                    IconButton(
                      key: WorkoutSessionEditorPanel.pinKey(option),
                      tooltip: pinned(option)
                          ? 'Bỏ ghim ${option.displayName} · ${option.basisLabel}'
                          : 'Ghim ${option.displayName} · ${option.basisLabel} cho buổi này',
                      color: AppColors.of(context).fitnessSuccess,
                      icon: Icon(
                        pinned(option)
                            ? Icons.star_rounded
                            : Icons.star_border_rounded,
                      ),
                      onPressed: enabled
                          ? () => setState(() {
                              final key = WorkoutSessionEditorPanel._optionKey(
                                option,
                              );
                              if (!_pinned.add(key)) _pinned.remove(key);
                              _clearChoice();
                            })
                          : null,
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
            ],
            if (selected == null && previews.isNotEmpty)
              WorkoutGuidePreview(previews),
            if (selected != null && allowedSides.length > 1) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Chọn bên tập',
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
              label: widget.onStartWithExercise == null
                  ? 'Thêm bài tập'
                  : 'Tạo buổi với bài này',
              leadingIcon: Icons.add_rounded,
              onPressed: canConfirmAdd
                  ? () {
                      if (widget.onStartWithExercise case final start?) {
                        FocusScope.of(context).unfocus();
                        start(selected, _selectedSide!);
                        return;
                      }
                      final added = widget.controller.addExercise(
                        selected,
                        _selectedSide!,
                      );
                      if (added && mounted) {
                        setState(() {
                          _selectedCatalogKey = null;
                          _selectedSide = null;
                          _catalogOpen = false;
                          _clearFilters();
                          _addedEntryId = widget
                              .controller
                              .state
                              .editor
                              .draft
                              ?.exercises
                              .lastOrNull
                              ?.entryId;
                        });
                        final observed = widget.controller.state.editor.draft;
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (!mounted ||
                              !identical(
                                observed,
                                widget.controller.state.editor.draft,
                              )) {
                            return;
                          }
                          final anchor = _addedAnchor.currentContext;
                          if (anchor != null &&
                              (observed?.exercises.length ?? 0) > 1) {
                            unawaited(
                              Scrollable.ensureVisible(
                                anchor,
                                alignment: 0.1,
                                duration: const Duration(milliseconds: 220),
                              ),
                            );
                          }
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
              removeExercise: _RemoveEntryButton(
                key: WorkoutSessionEditorPanel.removeExerciseButtonKey(
                  entry.entryId,
                ),
                entryName: entry.displayName,
                side: entry.side,
                enabled: interactive,
                onPressed: () => unawaited(_handleRemoveExercise(entry)),
              ),
              setAssistant:
                  const bool.fromEnvironment('NOURA_M5_MODULE_TEXT') &&
                      widget.saveAvailable &&
                      interactive &&
                      canAddSets &&
                      state.editor.preview == null &&
                      state.editor.pending == null
                  ? WorkoutSetAssistant(
                      // Drop unsent input if the draft changes, even on a
                      // replacement session that reuses the same record ID.
                      key: ObjectKey(state.editor.draft),
                      mode: entry.mode,
                      onDraft: (input) {
                        final workspace = widget.controller;
                        final now = workspace.state;
                        final draft = now.editor.draft;
                        if (!mounted ||
                            !widget.saveAvailable ||
                            !_isInteractive(now) ||
                            now.editor.preview != null ||
                            now.editor.pending != null ||
                            !identical(now.editor, state.editor) ||
                            draft == null ||
                            !draft.exercises.contains(entry) ||
                            !WorkoutDraftEditor.canAddSet(draft, entry)) {
                          return false;
                        }
                        try {
                          final next = appendWorkingSet(
                            draft,
                            entry.entryId,
                            input,
                            WorkoutDraftEditor(newId: newWorkoutUuid),
                          );
                          return identical(
                                workspace.state.editor,
                                now.editor,
                              ) &&
                              workspace.edit(next);
                        } on FormatException {
                          return false;
                        }
                      },
                    )
                  : null,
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
              onPerformedChanged: (setId, performed) {
                if (widget.controller.updateSet(
                  entry.entryId,
                  setId,
                  performed: performed,
                )) {
                  _trainingKey.currentState?.completedSet(
                    entry,
                    setId,
                    performed,
                  );
                }
              },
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NouraOutlinedButton(
          key: WorkoutSessionEditorPanel.completeSessionButtonKey,
          label: 'Hoàn thành buổi tập',
          isLoading: isReviewing,
          onPressed: interactive && widget.saveAvailable
              ? () {
                  unawaited(_handleSave(WorkoutStatus.completed));
                }
              : null,
        ),
        const SizedBox(height: AppSpacing.xs),
        ExpansionTile(
          key: WorkoutSessionEditorPanel.moreActionsKey,
          shape: const Border(),
          title: Text(
            'Lưu nháp hoặc bỏ thay đổi',
            style: Theme.of(context).textTheme.labelLarge,
          ),
          children: [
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
      ],
    );
  }

  static String _lockedStatusMessage(WorkoutWorkspaceState state) {
    final supplied = state.editor.message?.trim();
    if (supplied != null && supplied.isNotEmpty) return supplied;
    return switch (state.editor.phase) {
      WorkoutSessionPhase.restoring =>
        'Đang kiểm tra các thay đổi chưa lưu trên thiết bị…',
      WorkoutSessionPhase.loading => 'Đang tải dữ liệu buổi tập...',
      WorkoutSessionPhase.reviewing => 'Đang tải bản xem trước…',
      WorkoutSessionPhase.saving =>
        'Đang lưu buổi tập; các trường nhập liệu tạm khóa.',
      WorkoutSessionPhase.conflict =>
        'Buổi tập đã thay đổi. Hãy tải lại trước khi chỉnh sửa tiếp.',
      WorkoutSessionPhase.ambiguous ||
      WorkoutSessionPhase.queueFailed ||
      WorkoutSessionPhase.cleanupFailed ||
      WorkoutSessionPhase.legacyPending =>
        'Hãy chờ xử lý xong yêu cầu lưu trước khi chỉnh sửa.',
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

class _CatalogOptionTile extends StatelessWidget {
  const _CatalogOptionTile({
    required this.option,
    required this.lastSeen,
    required this.selected,
    required this.enabled,
    required this.onTap,
    super.key,
  });

  final WorkoutCatalogOption option;
  final WorkoutDate? lastSeen;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final modeText = _modeLabel(option.mode);
    final guide = WorkoutLibrary.describe(option);
    final recent = lastSeen == null
        ? null
        : 'Đã tập ${_formatWorkoutDate(lastSeen!)}';
    final semanticLabel = [
      if (guide != null &&
          guide.english.isNotEmpty &&
          guide.english != option.displayName)
        guide.english,
      option.displayName,
      option.basisLabel,
      modeText,
      ?recent,
    ].join(', ');

    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      label: semanticLabel,
      hint: enabled ? (selected ? 'Bỏ chọn bài' : 'Chọn bài') : null,
      excludeSemantics: true,
      onTap: enabled ? onTap : null,
      child: Material(
        color: !enabled
            ? AppColors.of(context).background
            : selected
            ? AppColors.of(context).surfaceSelected
            : AppColors.of(context).surfacePrimary,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.control),
          side: BorderSide(
            color: !enabled
                ? AppColors.of(context).divider
                : selected
                ? AppColors.of(context).fitnessSuccess
                : AppColors.of(context).divider,
            width: selected ? 1.5 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onTap : null,
          focusColor: AppColors.of(context).focus.withValues(alpha: 0.14),
          hoverColor: AppColors.of(context).surfaceInteractive,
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
                  Stack(
                    alignment: Alignment.bottomRight,
                    children: [
                      ExerciseIllustration(option.displayName),
                      if (selected)
                        CircleAvatar(
                          radius: 11,
                          backgroundColor: AppColors.of(context).primary,
                          child: Icon(
                            Icons.check_rounded,
                            size: 16,
                            color: AppColors.of(context).onPrimary,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        WorkoutExerciseTitle(
                          option.exerciseId,
                          option.displayName,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(
                                color: enabled
                                    ? AppColors.of(context).textPrimary
                                    : AppColors.of(context).textDisabled,
                              ),
                        ),
                        const SizedBox(height: AppSpacing.xxs),
                        Text(
                          guide == null
                              ? '${option.basisLabel} • $modeText'
                              : selected
                              ? guide.hint
                              : '${guide.muscle} · ${guide.equipment}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        if (recent != null)
                          Text(
                            recent,
                            style: Theme.of(context).textTheme.labelMedium
                                ?.copyWith(
                                  color: AppColors.of(context).fitnessSuccess,
                                ),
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
        ? AppColors.of(context).textDisabled
        : selected
        ? AppColors.of(context).primary
        : AppColors.of(context).textPrimary;

    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      label: 'Bên thực hiện: $label',
      excludeSemantics: true,
      onTap: enabled ? onTap : null,
      child: Material(
        color: !enabled
            ? AppColors.of(context).background
            : selected
            ? AppColors.of(context).secondaryContainer
            : AppColors.of(context).surfaceInteractive,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.control),
          side: BorderSide(
            color: !enabled
                ? AppColors.of(context).divider
                : selected
                ? AppColors.of(context).primary
                : AppColors.of(context).divider,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onTap : null,
          focusColor: AppColors.of(context).focus.withValues(alpha: 0.14),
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
    required this.side,
    required this.enabled,
    required this.onPressed,
    super.key,
  });

  final String entryName;
  final WorkoutSide side;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final color = enabled
        ? AppColors.of(context).error
        : AppColors.of(context).textDisabled;
    return Semantics(
      button: true,
      enabled: enabled,
      label: 'Bỏ bài $entryName, ${_sideLabel(side)}',
      excludeSemantics: true,
      onTap: enabled ? onPressed : null,
      child: IconButton(
        onPressed: enabled ? onPressed : null,
        tooltip: 'Bỏ bài tập',
        constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
        icon: Icon(Icons.remove_circle_outline_rounded, color: color, size: 22),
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
        color: AppColors.of(context).background,
        borderColor: AppColors.of(context).warning.withValues(alpha: 0.45),
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            WorkoutExerciseTitle(
              entry.exerciseId,
              entry.displayName,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: AppColors.of(context).textDisabled,
              ),
            ),
            const SizedBox(height: AppSpacing.xxs),
            Text(basisLabel, style: Theme.of(context).textTheme.bodySmall),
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
    required this.historyNote,
    required this.onCancel,
    required this.onConfirm,
  });

  final WorkoutStatus target;
  final WorkoutSessionDraft draft;
  final WorkoutSummary? summary;
  final String? historyNote;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;

  @override
  Widget build(BuildContext context) {
    final isCompleting = target == WorkoutStatus.completed;
    final title = isCompleting
        ? 'Xác nhận hoàn thành buổi tập?'
        : 'Xác nhận lưu bản nháp?';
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
                  'Ngày tập: ${_formatWorkoutDate(draft.date)} • '
                  'Múi giờ: ${draft.timezoneIana == 'Asia/Ho_Chi_Minh' ? 'Giờ Việt Nam' : draft.timezoneIana}',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                if (historyNote != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  NouraInlineMessage(
                    message: historyNote!,
                    tone: NouraMessageTone.warning,
                  ),
                ],
                if (summary != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  NouraInlineMessage(
                    message:
                        '${summary!.exerciseCount} bài • ${summary!.workingSets} hiệp chính\n'
                        '${summary!.loadedWorkingSets} hiệp có tạ • ${summary!.repsOnlyWorkingSets} hiệp tự trọng',
                    tone: NouraMessageTone.information,
                  ),
                ] else ...[
                  const SizedBox(height: AppSpacing.sm),
                  const NouraInlineMessage(
                    message:
                        'Bản nháp được lưu để tiếp tục sau và chưa tính vào '
                        'thống kê hay kỷ lục của buổi hoàn thành.',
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

String _sideLabel(WorkoutSide side) => switch (side) {
  WorkoutSide.bilateral => 'Hai bên',
  WorkoutSide.left => 'Trái',
  WorkoutSide.right => 'Phải',
};

String _modeLabel(WorkoutLoadMode mode) => switch (mode) {
  WorkoutLoadMode.externalTotal => 'Mức tạ mỗi lần',
  WorkoutLoadMode.repsOnly => 'Tự trọng — chỉ đếm số lần',
};
