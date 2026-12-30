import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/noura_buttons.dart';
import '../../../../core/widgets/noura_empty_state.dart';
import '../../../../core/widgets/noura_inline_message.dart';
import '../../application/workout_catalog_option.dart';
import '../../application/workout_session_controller.dart';
import '../../application/workout_workspace_controller.dart';
import '../../domain/workout.dart';
import 'm6_1e_workout_controls.dart';
import 'workout_beginner_guide.dart';
import 'workout_history_panel.dart';

typedef WorkoutEditorBuilder =
    Widget Function(
      BuildContext context,
      WorkoutWorkspaceState state,
      WorkoutWorkspaceController controller,
    );

/// Composition frame coordinating Vietnamese workout header, history/editor
/// navigation, global phase suppression, pending recovery, and discard guards.
///
/// Caller owns [controller] lifecycle; this frame never disposes [controller],
/// creates sessions/IDs, or bypasses server-reviewed save confirmation.
class WorkoutWorkspaceFrame extends StatefulWidget {
  const WorkoutWorkspaceFrame({
    required this.controller,
    required this.exerciseLabels,
    required this.editorBuilder,
    required this.onNewSession,
    this.catalog = const [],
    super.key,
  });

  final WorkoutWorkspaceController controller;
  final Map<WorkoutExerciseKey, String> exerciseLabels;
  final WorkoutEditorBuilder editorBuilder;
  final VoidCallback onNewSession;
  final List<WorkoutCatalogOption> catalog;

  static const lockedKey = Key('workout-workspace-locked');
  static const restoringKey = Key('workout-workspace-restoring');
  static const unavailableKey = Key('workout-workspace-unavailable');
  static const retryRestoreButtonKey = Key('workout-workspace-retry-restore');
  static const historyTabKey = Key('workout-workspace-tab-history');
  static const newSessionButtonKey = Key('workout-workspace-new-session');
  static const unsavedNoticeKey = Key('workout-workspace-unsaved-notice');
  static const statusBannerKey = Key('workout-workspace-status-banner');
  static const retryPendingButtonKey = Key('workout-workspace-retry-pending');
  static const conflictReloadButtonKey = Key(
    'workout-workspace-conflict-reload',
  );
  static const editorReadOnlyWrapperKey = Key(
    'workout-workspace-editor-readonly',
  );
  static const confirmDialogCancelKey = Key('workout-workspace-dialog-cancel');
  static const confirmDialogApproveKey = Key(
    'workout-workspace-dialog-approve',
  );

  @override
  State<WorkoutWorkspaceFrame> createState() => _WorkoutWorkspaceFrameState();
}

class _WorkoutWorkspaceFrameState extends State<WorkoutWorkspaceFrame> {
  int _controllerSwapEpoch = 0;
  bool _retryingRestore = false;
  bool _retryingPending = false;
  bool _awaitingAction = false;
  VoidCallback? _detachActiveDialogObserver;

  @override
  void didUpdateWidget(covariant WorkoutWorkspaceFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      _controllerSwapEpoch++;
      _detachActiveDialogObserver?.call();
      _detachActiveDialogObserver = null;
      _retryingRestore = false;
      _retryingPending = false;
      _awaitingAction = false;
    }
  }

  @override
  void dispose() {
    _detachActiveDialogObserver?.call();
    _detachActiveDialogObserver = null;
    super.dispose();
  }

  static bool _isPendingPhase(WorkoutSessionState editor) =>
      editor.pending != null ||
      const {
        WorkoutSessionPhase.saving,
        WorkoutSessionPhase.ambiguous,
        WorkoutSessionPhase.queueFailed,
        WorkoutSessionPhase.cleanupFailed,
        WorkoutSessionPhase.legacyPending,
      }.contains(editor.phase);

  static bool _isRetryablePending(WorkoutSessionPhase phase) => const {
    WorkoutSessionPhase.ambiguous,
    WorkoutSessionPhase.queueFailed,
    WorkoutSessionPhase.cleanupFailed,
  }.contains(phase);

  static bool _isEditorBusy(WorkoutSessionState editor) =>
      _isPendingPhase(editor) ||
      editor.phase == WorkoutSessionPhase.loading ||
      editor.phase == WorkoutSessionPhase.reviewing;

  Future<void> _handleRetryRestore() async {
    if (_retryingRestore) return;
    final observed = widget.controller;
    final swapEpoch = _controllerSwapEpoch;
    setState(() => _retryingRestore = true);
    try {
      await observed.retryRestore();
    } finally {
      if (mounted &&
          swapEpoch == _controllerSwapEpoch &&
          identical(widget.controller, observed)) {
        setState(() => _retryingRestore = false);
      }
    }
  }

  Future<void> _handleRetryPending() async {
    if (_retryingPending) return;
    final observed = widget.controller;
    final swapEpoch = _controllerSwapEpoch;
    if (!_isRetryablePending(observed.state.editor.phase)) return;
    setState(() => _retryingPending = true);
    try {
      await observed.retryPending();
    } finally {
      if (mounted &&
          swapEpoch == _controllerSwapEpoch &&
          identical(widget.controller, observed)) {
        setState(() => _retryingPending = false);
      }
    }
  }

  Future<void> _handleRefreshHistory() async {
    final observed = widget.controller;
    if (!observed.state.canNavigate || _isPendingPhase(observed.state.editor)) {
      return;
    }
    await observed.refreshHistory();
  }

  Future<void> _handleSwitchToHistory() async {
    if (_awaitingAction) return;
    final observed = widget.controller;
    final current = observed.state;
    if (current.phase != WorkoutWorkspacePhase.ready ||
        current.tab == WorkoutWorkspaceTab.history ||
        !current.canNavigate ||
        _isPendingPhase(current.editor) ||
        current.editor.phase == WorkoutSessionPhase.conflict) {
      return;
    }
    if (!current.requiresDiscardConfirmation) {
      await observed.showHistory();
      return;
    }
    final approved = await _awaitGuardDialog(
      observed: observed,
      title: 'Bỏ thay đổi chưa lưu?',
      message:
          'Bạn đang có thay đổi chưa lưu trong buổi tập hiện tại. Chuyển sang '
          'lịch sử sẽ bỏ các chỉnh sửa chưa lưu này.',
      cancelLabel: 'Ở lại',
      approveLabel: 'Bỏ thay đổi',
    );
    if (!approved || !mounted || !identical(widget.controller, observed)) {
      return;
    }
    final latest = observed.state;
    if (latest.phase != WorkoutWorkspacePhase.ready ||
        !latest.canNavigate ||
        _isPendingPhase(latest.editor)) {
      return;
    }
    await observed.showHistory(discardUnsaved: true);
  }

  Future<void> _handleOpenSession(String sessionId) async {
    if (_awaitingAction) return;
    final observed = widget.controller;
    final current = observed.state;
    if (current.phase != WorkoutWorkspacePhase.ready ||
        !current.canNavigate ||
        _isPendingPhase(current.editor)) {
      return;
    }
    if (!current.requiresDiscardConfirmation) {
      await observed.openSession(sessionId);
      return;
    }
    final approved = await _awaitGuardDialog(
      observed: observed,
      title: 'Bỏ thay đổi chưa lưu?',
      message:
          'Mở buổi tập khác sẽ bỏ các chỉnh sửa chưa lưu trong buổi hiện tại. '
          'Bạn có muốn tiếp tục không?',
      cancelLabel: 'Ở lại',
      approveLabel: 'Bỏ thay đổi',
    );
    if (!approved || !mounted || !identical(widget.controller, observed)) {
      return;
    }
    final latest = observed.state;
    if (latest.phase != WorkoutWorkspacePhase.ready ||
        !latest.canNavigate ||
        _isPendingPhase(latest.editor)) {
      return;
    }
    await observed.openSession(sessionId, discardUnsaved: true);
  }

  Future<void> _handleConflictReload(String draftId) async {
    if (_awaitingAction) return;
    final observed = widget.controller;
    final current = observed.state;
    if (current.phase != WorkoutWorkspacePhase.ready ||
        _isPendingPhase(current.editor) ||
        current.editor.phase != WorkoutSessionPhase.conflict ||
        current.editor.draft?.id != draftId) {
      return;
    }
    final approved = await _awaitGuardDialog(
      observed: observed,
      title: 'Tải lại buổi tập hiện tại?',
      message:
          'Buổi tập này đã thay đổi ở nơi khác. Tải lại sẽ bỏ toàn bộ chỉnh '
          'sửa chưa lưu hiện tại để lấy phiên bản mới nhất.',
      cancelLabel: 'Giữ lại xem',
      approveLabel: 'Bỏ thay đổi và tải lại',
    );
    if (!approved || !mounted || !identical(widget.controller, observed)) {
      return;
    }
    final latest = observed.state;
    if (latest.phase != WorkoutWorkspacePhase.ready ||
        _isPendingPhase(latest.editor) ||
        latest.editor.phase != WorkoutSessionPhase.conflict ||
        latest.editor.draft?.id != draftId) {
      return;
    }
    await observed.openSession(draftId, discardUnsaved: true);
  }

  /// Displays a confirmation dialog while observing [observed]. Any controller
  /// notification, controller swap, or widget disposal invalidates the answer.
  Future<bool> _awaitGuardDialog({
    required WorkoutWorkspaceController observed,
    required String title,
    required String message,
    required String cancelLabel,
    required String approveLabel,
  }) async {
    final swapEpoch = _controllerSwapEpoch;
    var invalidated = false;
    void onControllerChanged() {
      invalidated = true;
    }

    void detach() {
      observed.removeListener(onControllerChanged);
    }

    observed.addListener(onControllerChanged);
    _detachActiveDialogObserver = detach;
    if (mounted) {
      setState(() => _awaitingAction = true);
    }
    try {
      final result = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => _ConfirmActionDialog(
          title: title,
          message: message,
          cancelLabel: cancelLabel,
          approveLabel: approveLabel,
        ),
      );
      return result == true &&
          mounted &&
          !invalidated &&
          swapEpoch == _controllerSwapEpoch &&
          identical(widget.controller, observed);
    } finally {
      detach();
      if (identical(_detachActiveDialogObserver, detach)) {
        _detachActiveDialogObserver = null;
      }
      if (mounted &&
          swapEpoch == _controllerSwapEpoch &&
          identical(widget.controller, observed)) {
        setState(() => _awaitingAction = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final state = widget.controller.state;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildHeader(context, state),
            const SizedBox(height: AppSpacing.md),
            switch (state.phase) {
              WorkoutWorkspacePhase.locked => const NouraEmptyState(
                key: WorkoutWorkspaceFrame.lockedKey,
                icon: Icons.lock_outline_rounded,
                title: 'Không gian tập luyện đang được bảo vệ',
                message:
                    'Đăng nhập và hoàn tất hồ sơ để xem lịch sử và ghi buổi '
                    'tập của bạn.',
              ),
              WorkoutWorkspacePhase.restoring => const NouraEmptyState(
                key: WorkoutWorkspaceFrame.restoringKey,
                icon: Icons.hourglass_empty_rounded,
                isLoading: true,
                title: 'Đang khôi phục dữ liệu tập luyện',
                message: 'Đang kiểm tra tài khoản và lần lưu trước.',
              ),
              WorkoutWorkspacePhase.unavailable => Semantics(
                liveRegion: true,
                child: NouraEmptyState(
                  key: WorkoutWorkspaceFrame.unavailableKey,
                  icon: Icons.cloud_off_rounded,
                  tone: NouraFeedbackTone.error,
                  title: 'Chưa mở được nhật ký tập luyện',
                  message: _safeMessage(
                    state.editor.message,
                    fallback: 'Hãy kiểm tra kết nối rồi thử lại.',
                  ),
                  action: NouraOutlinedButton(
                    key: WorkoutWorkspaceFrame.retryRestoreButtonKey,
                    label: 'Thử mở lại',
                    isLoading: _retryingRestore,
                    onPressed: _retryingRestore ? null : _handleRetryRestore,
                  ),
                ),
              ),
              WorkoutWorkspacePhase.ready => _buildReadyBody(context, state),
            },
          ],
        );
      },
    );
  }

  Widget _buildHeader(BuildContext context, WorkoutWorkspaceState state) {
    final isReady = state.phase == WorkoutWorkspacePhase.ready;
    final isPending = isReady && _isPendingPhase(state.editor);
    final isConflict =
        isReady && state.editor.phase == WorkoutSessionPhase.conflict;
    final canSwitchToHistory =
        isReady &&
        state.tab == WorkoutWorkspaceTab.editor &&
        state.canNavigate &&
        !isPending &&
        !isConflict &&
        !_awaitingAction;
    final canCreateNew =
        isReady &&
        state.canNavigate &&
        !state.requiresDiscardConfirmation &&
        !isPending &&
        !isConflict &&
        !_awaitingAction;

    if (!isReady) return const SizedBox.shrink();
    final onNew = canCreateNew ? widget.onNewSession : null;
    if (state.tab == WorkoutWorkspaceTab.history) {
      final theme = Theme.of(context);
      return DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.of(context).surfacePrimary,
          borderRadius: BorderRadius.circular(AppRadii.sheet),
          border: Border.all(color: AppColors.of(context).divider),
          boxShadow: AppShadows.surface,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.ml,
            AppSpacing.ml,
            AppSpacing.ml,
            AppSpacing.xs,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            'Ghi lại buổi tập',
                            style: theme.textTheme.headlineSmall?.copyWith(
                              color: AppColors.of(context).textPrimary,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.2,
                            ),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xxs + 2),
                        Text(
                          'Mở buổi mới, chọn bài rồi ghi từng hiệp (Sets) và số lần (Reps).',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: AppColors.of(context).textSecondary,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: AppColors.of(
                        context,
                      ).primary.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(AppRadii.control),
                      border: Border.all(
                        color: AppColors.of(
                          context,
                        ).primary.withValues(alpha: 0.28),
                      ),
                    ),
                    child: SizedBox.square(
                      dimension: 48,
                      child: Icon(
                        Icons.fitness_center_rounded,
                        size: 26,
                        color: AppColors.of(context).primary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md + 2),
              FilledButtonTheme(
                data: FilledButtonThemeData(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.of(context).primary,
                    foregroundColor: AppColors.of(context).onPrimary,
                    minimumSize: const Size(
                      AppSizes.touchTarget,
                      AppSizes.controlHeight,
                    ),
                  ),
                ),
                child: NouraPrimaryButton(
                  key: WorkoutWorkspaceFrame.newSessionButtonKey,
                  label: 'Buổi tập mới',
                  leadingIcon: Icons.add_rounded,
                  onPressed: onNew,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Divider(height: 1, color: AppColors.of(context).divider),
              WorkoutBeginnerGuide(catalog: widget.catalog),
            ],
          ),
        ),
      );
    }

    return Material(
      color: AppColors.of(context).surfacePrimary,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.control + 2),
        side: BorderSide(color: AppColors.of(context).divider),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xs),
        child: Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _WorkspaceTabButton(
              key: WorkoutWorkspaceFrame.historyTabKey,
              label: 'Lịch sử',
              icon: Icons.arrow_back_rounded,
              selected: false,
              onTap: canSwitchToHistory
                  ? () {
                      HapticFeedback.selectionClick();
                      unawaited(_handleSwitchToHistory());
                    }
                  : null,
            ),
            if (state.requiresDiscardConfirmation && !isPending && !isConflict)
              Semantics(
                key: WorkoutWorkspaceFrame.unsavedNoticeKey,
                liveRegion: true,
                child: M61eStatusPill(
                  label: 'Chưa lưu',
                  icon: Icons.edit_note_rounded,
                  foregroundColor: AppColors.of(context).warning,
                  backgroundColor: AppColors.of(
                    context,
                  ).warning.withValues(alpha: 0.10),
                  borderColor: AppColors.of(
                    context,
                  ).warning.withValues(alpha: 0.28),
                ),
              ),
            SizedBox(
              key: WorkoutWorkspaceFrame.newSessionButtonKey,
              width: AppSizes.touchTarget,
              height: AppSizes.touchTarget,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  padding: EdgeInsets.zero,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppRadii.control - 2),
                  ),
                ),
                onPressed: onNew,
                child: const Tooltip(
                  message: 'Buổi tập mới',
                  child: Icon(Icons.add_rounded),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReadyBody(BuildContext context, WorkoutWorkspaceState state) {
    if (state.tab == WorkoutWorkspaceTab.history) {
      final allowHistoryActions =
          state.canNavigate &&
          !_isPendingPhase(state.editor) &&
          !_awaitingAction;
      return WorkoutHistoryPanel(
        state: state.history,
        exerciseLabels: widget.exerciseLabels,
        enabled: allowHistoryActions,
        onRetry: () {
          unawaited(_handleRefreshHistory());
        },
        onOpenSession: (sessionId) {
          unawaited(_handleOpenSession(sessionId));
        },
      );
    }

    final editor = state.editor;
    final readOnly =
        !state.canNavigate ||
        _isEditorBusy(editor) ||
        editor.phase == WorkoutSessionPhase.conflict;
    final statusBanner = _buildEditorStatusBanner(context, editor);
    final editorBody = widget.editorBuilder(context, state, widget.controller);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (statusBanner != null) ...[
          statusBanner,
          const SizedBox(height: AppSpacing.md),
        ],
        ExcludeFocus(
          key: WorkoutWorkspaceFrame.editorReadOnlyWrapperKey,
          excluding: readOnly,
          child: IgnorePointer(
            ignoring: readOnly,
            child: Opacity(opacity: readOnly ? 0.65 : 1.0, child: editorBody),
          ),
        ),
      ],
    );
  }

  Widget? _buildEditorStatusBanner(
    BuildContext context,
    WorkoutSessionState editor,
  ) {
    switch (editor.phase) {
      case WorkoutSessionPhase.restoring:
        return _StatusBannerCard(
          key: WorkoutWorkspaceFrame.statusBannerKey,
          tone: NouraMessageTone.information,
          showProgress: true,
          message: 'Đang kiểm tra lần lưu trước.',
        );
      case WorkoutSessionPhase.saving:
        return _StatusBannerCard(
          key: WorkoutWorkspaceFrame.statusBannerKey,
          tone: NouraMessageTone.information,
          showProgress: true,
          message: _safeMessage(
            editor.message,
            fallback: 'Đang lưu buổi tập. Bạn chờ một chút nhé.',
          ),
        );
      case WorkoutSessionPhase.loading:
        return _StatusBannerCard(
          key: WorkoutWorkspaceFrame.statusBannerKey,
          tone: NouraMessageTone.information,
          showProgress: true,
          message: _safeMessage(
            editor.message,
            fallback: 'Đang tải dữ liệu buổi tập...',
          ),
        );
      case WorkoutSessionPhase.reviewing:
        return _StatusBannerCard(
          key: WorkoutWorkspaceFrame.statusBannerKey,
          tone: NouraMessageTone.information,
          showProgress: true,
          message: _safeMessage(
            editor.message,
            fallback: 'Đang kiểm tra buổi tập trước khi lưu…',
          ),
        );
      case WorkoutSessionPhase.ambiguous:
        return _StatusBannerCard(
          key: WorkoutWorkspaceFrame.statusBannerKey,
          tone: NouraMessageTone.warning,
          message: _safeMessage(
            editor.message,
            fallback:
                'Chưa rõ buổi tập đã lưu chưa. Hãy thử lại với cùng nội dung để tránh ghi trùng.',
          ),
          action: NouraPrimaryButton(
            key: WorkoutWorkspaceFrame.retryPendingButtonKey,
            label: 'Gửi lại lần lưu trước',
            isLoading: _retryingPending,
            onPressed: _retryingPending ? null : _handleRetryPending,
          ),
        );
      case WorkoutSessionPhase.queueFailed:
        return _StatusBannerCard(
          key: WorkoutWorkspaceFrame.statusBannerKey,
          tone: NouraMessageTone.error,
          message: _safeMessage(
            editor.message,
            fallback: 'Chưa lưu được trên máy nên buổi tập chưa được gửi đi.',
          ),
          action: NouraPrimaryButton(
            key: WorkoutWorkspaceFrame.retryPendingButtonKey,
            label: 'Thử lưu lại',
            isLoading: _retryingPending,
            onPressed: _retryingPending ? null : _handleRetryPending,
          ),
        );
      case WorkoutSessionPhase.cleanupFailed:
        return _StatusBannerCard(
          key: WorkoutWorkspaceFrame.statusBannerKey,
          tone: NouraMessageTone.warning,
          message: _safeMessage(
            editor.message,
            fallback:
                'Buổi tập đã lưu. Hãy hoàn tất trên máy này. Thao tác này không gửi lại buổi tập.',
          ),
          action: NouraPrimaryButton(
            key: WorkoutWorkspaceFrame.retryPendingButtonKey,
            label: 'Hoàn tất trên máy',
            isLoading: _retryingPending,
            onPressed: _retryingPending ? null : _handleRetryPending,
          ),
        );
      case WorkoutSessionPhase.legacyPending:
        return _StatusBannerCard(
          key: WorkoutWorkspaceFrame.statusBannerKey,
          tone: NouraMessageTone.error,
          message: _safeMessage(
            editor.message,
            fallback:
                'Lần lưu cũ cần được kiểm tra. Ứng dụng sẽ không tự gửi lại.',
          ),
        );
      case WorkoutSessionPhase.conflict:
        final draftId = editor.draft?.id;
        return _StatusBannerCard(
          key: WorkoutWorkspaceFrame.statusBannerKey,
          tone: NouraMessageTone.error,
          message: _safeMessage(
            editor.message,
            fallback:
                'Buổi tập đã thay đổi ở phiên bản mới hơn. Cần tải lại buổi '
                'tập hiện tại trước khi tiếp tục.',
          ),
          action: draftId == null
              ? null
              : NouraOutlinedButton(
                  key: WorkoutWorkspaceFrame.conflictReloadButtonKey,
                  label: 'Tải lại buổi tập hiện tại',
                  onPressed: _awaitingAction
                      ? null
                      : () {
                          unawaited(_handleConflictReload(draftId));
                        },
                ),
        );
      case WorkoutSessionPhase.failed:
      case WorkoutSessionPhase.invalid:
        final msg = editor.message?.trim();
        if (msg == null || msg.isEmpty) return null;
        return NouraInlineMessage(
          key: WorkoutWorkspaceFrame.statusBannerKey,
          message: msg,
          tone: NouraMessageTone.error,
        );
      case WorkoutSessionPhase.saved:
        final msg = editor.message?.trim();
        if (msg == null || msg.isEmpty) return null;
        return NouraInlineMessage(
          key: WorkoutWorkspaceFrame.statusBannerKey,
          message: msg,
          tone: NouraMessageTone.success,
        );
      case WorkoutSessionPhase.locked:
      case WorkoutSessionPhase.unavailable:
      case WorkoutSessionPhase.ready:
      case WorkoutSessionPhase.preview:
        return null;
    }
  }

  static String _safeMessage(String? supplied, {required String fallback}) {
    final trimmed = supplied?.trim();
    if (trimmed == null || trimmed.isEmpty) return fallback;
    return trimmed;
  }
}

class _WorkspaceTabButton extends StatelessWidget {
  const _WorkspaceTabButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final foreground = selected
        ? AppColors.of(context).primary
        : enabled
        ? AppColors.of(context).textPrimary
        : AppColors.of(context).textDisabled;
    final background = selected
        ? AppColors.of(context).secondaryContainer
        : enabled
        ? AppColors.of(context).surfaceInteractive
        : AppColors.of(context).background;
    final border = selected
        ? AppColors.of(context).primary.withValues(alpha: 0.36)
        : AppColors.of(context).divider;

    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.control),
          side: BorderSide(color: border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          focusColor: AppColors.of(context).focus.withValues(alpha: 0.14),
          hoverColor: AppColors.of(context).primary.withValues(alpha: 0.06),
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
                  Icon(icon, size: AppSizes.iconMedium, color: foreground),
                  const SizedBox(width: AppSpacing.xs),
                  Flexible(
                    child: Text(
                      label,
                      style: Theme.of(
                        context,
                      ).textTheme.labelLarge?.copyWith(color: foreground),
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

class _StatusBannerCard extends StatelessWidget {
  const _StatusBannerCard({
    required this.tone,
    required this.message,
    this.showProgress = false,
    this.action,
    super.key,
  });

  final NouraMessageTone tone;
  final String message;
  final bool showProgress;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final (accentColor, icon) = switch (tone) {
      NouraMessageTone.information => (
        AppColors.of(context).information,
        Icons.sync_rounded,
      ),
      NouraMessageTone.success => (
        AppColors.of(context).fitnessSuccess,
        Icons.check_circle_outline_rounded,
      ),
      NouraMessageTone.warning => (
        AppColors.of(context).warning,
        Icons.warning_amber_rounded,
      ),
      NouraMessageTone.error => (
        AppColors.of(context).error,
        Icons.error_outline_rounded,
      ),
    };

    return Semantics(
      liveRegion: true,
      child: Material(
        color: AppColors.of(context).surfacePrimary,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.control + 2),
          side: BorderSide(color: accentColor.withValues(alpha: 0.38)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (showProgress) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                  child: LinearProgressIndicator(
                    value: reduceMotion ? 1 : null,
                    minHeight: 3,
                    color: accentColor,
                    backgroundColor: accentColor.withValues(alpha: 0.16),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: accentColor.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: SizedBox.square(
                      dimension: 34,
                      child: Icon(icon, size: 18, color: accentColor),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      message,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: AppColors.of(context).textPrimary,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
              if (action != null) ...[
                const SizedBox(height: AppSpacing.sm + 2),
                action!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ConfirmActionDialog extends StatelessWidget {
  const _ConfirmActionDialog({
    required this.title,
    required this.message,
    required this.cancelLabel,
    required this.approveLabel,
  });

  final String title;
  final String message;
  final String cancelLabel;
  final String approveLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final viewportHeight = MediaQuery.sizeOf(context).height;
    final maxHeight = viewportHeight > 0
        ? viewportHeight * 0.85
        : double.infinity;
    return Semantics(
      scopesRoute: true,
      explicitChildNodes: true,
      label: title,
      child: Dialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.sheet),
        ),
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
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: AppColors.of(
                          context,
                        ).warning.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(AppRadii.control),
                        border: Border.all(
                          color: AppColors.of(
                            context,
                          ).warning.withValues(alpha: 0.30),
                        ),
                      ),
                      child: SizedBox.square(
                        dimension: 40,
                        child: Icon(
                          Icons.warning_amber_rounded,
                          color: AppColors.of(context).warning,
                          size: 22,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        title,
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: AppColors.of(context).textPrimary,
                          fontWeight: FontWeight.w800,
                          height: 1.24,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  message,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: AppColors.of(context).textSecondary,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                NouraOutlinedButton(
                  key: WorkoutWorkspaceFrame.confirmDialogCancelKey,
                  label: cancelLabel,
                  onPressed: () => Navigator.of(context).pop(false),
                ),
                const SizedBox(height: AppSpacing.sm),
                NouraPrimaryButton(
                  key: WorkoutWorkspaceFrame.confirmDialogApproveKey,
                  label: approveLabel,
                  onPressed: () => Navigator.of(context).pop(true),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
