import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/noura_buttons.dart';
import '../../../../core/widgets/noura_empty_state.dart';
import '../../../../core/widgets/noura_inline_message.dart';
import '../../../../core/widgets/noura_surface.dart';
import '../../application/workout_session_controller.dart';
import '../../application/workout_workspace_controller.dart';
import '../../domain/workout.dart';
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
    super.key,
  });

  final WorkoutWorkspaceController controller;
  final Map<WorkoutExerciseKey, String> exerciseLabels;
  final WorkoutEditorBuilder editorBuilder;
  final VoidCallback onNewSession;

  static const lockedKey = Key('workout-workspace-locked');
  static const restoringKey = Key('workout-workspace-restoring');
  static const unavailableKey = Key('workout-workspace-unavailable');
  static const retryRestoreButtonKey = Key('workout-workspace-retry-restore');
  static const historyTabKey = Key('workout-workspace-tab-history');
  static const editorTabKey = Key('workout-workspace-tab-editor');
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
                message:
                    'Đang kiểm tra phiên đăng nhập và yêu cầu đang chờ trước '
                    'khi hiển thị nội dung.',
              ),
              WorkoutWorkspacePhase.unavailable => Semantics(
                liveRegion: true,
                child: NouraEmptyState(
                  key: WorkoutWorkspaceFrame.unavailableKey,
                  icon: Icons.cloud_off_rounded,
                  tone: NouraFeedbackTone.error,
                  title: 'Không gian tập luyện chưa sẵn sàng',
                  message: _safeMessage(
                    state.editor.message,
                    fallback:
                        'Chưa đọc được trạng thái tập luyện hoặc kết nối lưu '
                        'trữ. Hãy thử khôi phục lại.',
                  ),
                  action: NouraOutlinedButton(
                    key: WorkoutWorkspaceFrame.retryRestoreButtonKey,
                    label: 'Thử khôi phục lại',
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

    final subtitle = switch (state.phase) {
      WorkoutWorkspacePhase.locked => 'Cần đăng nhập để tiếp tục',
      WorkoutWorkspacePhase.restoring => 'Đang đồng bộ trạng thái phiên',
      WorkoutWorkspacePhase.unavailable => 'Tạm ngưng do chưa sẵn sàng lưu trữ',
      WorkoutWorkspacePhase.ready =>
        isPending
            ? 'Đang xử lý yêu cầu lưu chờ'
            : isConflict
            ? 'Buổi tập cần tải lại do xung đột phiên bản'
            : state.tab == WorkoutWorkspaceTab.history
            ? 'Lịch sử buổi tập đã hoàn thành'
            : 'Đang mở trình ghi buổi tập',
    };

    return NouraSurface(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Tập luyện',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(subtitle, style: Theme.of(context).textTheme.bodyMedium),
          if (isReady) ...[
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                _WorkspaceTabButton(
                  key: WorkoutWorkspaceFrame.historyTabKey,
                  label: 'Lịch sử',
                  icon: Icons.history_rounded,
                  selected: state.tab == WorkoutWorkspaceTab.history,
                  onTap: canSwitchToHistory
                      ? () {
                          unawaited(_handleSwitchToHistory());
                        }
                      : null,
                ),
                _WorkspaceTabButton(
                  key: WorkoutWorkspaceFrame.editorTabKey,
                  label: 'Buổi tập',
                  icon: Icons.edit_note_rounded,
                  selected: state.tab == WorkoutWorkspaceTab.editor,
                  onTap: null,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            NouraPrimaryButton(
              key: WorkoutWorkspaceFrame.newSessionButtonKey,
              label: 'Buổi tập mới',
              leadingIcon: Icons.add_rounded,
              onPressed: canCreateNew ? widget.onNewSession : null,
            ),
            if (state.requiresDiscardConfirmation &&
                !isPending &&
                !isConflict) ...[
              const SizedBox(height: AppSpacing.sm),
              const NouraInlineMessage(
                key: WorkoutWorkspaceFrame.unsavedNoticeKey,
                message:
                    'Bạn đang có thay đổi chưa lưu trong trình ghi buổi tập. '
                    'Hãy lưu hoặc bỏ thay đổi trước khi tạo buổi tập mới.',
                tone: NouraMessageTone.warning,
              ),
            ],
          ],
        ],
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
          message: 'Đang kiểm tra yêu cầu đang chờ trước khi mở buổi tập.',
        );
      case WorkoutSessionPhase.saving:
        return _StatusBannerCard(
          key: WorkoutWorkspaceFrame.statusBannerKey,
          tone: NouraMessageTone.information,
          showProgress: true,
          message: _safeMessage(
            editor.message,
            fallback:
                'Đang lưu buổi tập lên máy chủ. Vui lòng chờ hoàn tất trước '
                'khi thao tác tiếp.',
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
            fallback: 'Đang kiểm tra xem trước với máy chủ...',
          ),
        );
      case WorkoutSessionPhase.ambiguous:
        return _StatusBannerCard(
          key: WorkoutWorkspaceFrame.statusBannerKey,
          tone: NouraMessageTone.warning,
          message: _safeMessage(
            editor.message,
            fallback:
                'Chưa xác định được kết quả lưu trước đó. Yêu cầu đang được '
                'giữ nguyên để đối soát và tránh ghi trùng.',
          ),
          action: NouraPrimaryButton(
            key: WorkoutWorkspaceFrame.retryPendingButtonKey,
            label: 'Đối soát / thử gửi lại',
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
            fallback:
                'Chưa lưu bền vững được yêu cầu chờ. Chưa gửi lên máy chủ.',
          ),
          action: NouraPrimaryButton(
            key: WorkoutWorkspaceFrame.retryPendingButtonKey,
            label: 'Thử lại yêu cầu lưu',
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
                'Buổi tập đã được xác nhận lưu nhưng chưa dọn xong hàng đợi '
                'cục bộ. Thử lại chỉ dọn hàng đợi, không ghi thêm bản sao.',
          ),
          action: NouraPrimaryButton(
            key: WorkoutWorkspaceFrame.retryPendingButtonKey,
            label: 'Dọn hàng đợi đã lưu',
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
                'Có yêu cầu cũ đang chờ đối soát. Không thể gửi lại tự động '
                'hoặc chuyển mục tại đây.',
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
        ? AppColors.primary
        : enabled
        ? AppColors.textPrimary
        : AppColors.textDisabled;
    final background = selected
        ? AppColors.secondaryContainer
        : enabled
        ? AppColors.surfaceInteractive
        : AppColors.background;
    final border = selected
        ? AppColors.primary.withValues(alpha: 0.36)
        : AppColors.divider;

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
          focusColor: AppColors.focus.withValues(alpha: 0.14),
          hoverColor: AppColors.primary.withValues(alpha: 0.06),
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
    final borderColor = switch (tone) {
      NouraMessageTone.information => AppColors.information.withValues(
        alpha: 0.35,
      ),
      NouraMessageTone.success => AppColors.fitnessSuccess.withValues(
        alpha: 0.35,
      ),
      NouraMessageTone.warning => AppColors.warning.withValues(alpha: 0.45),
      NouraMessageTone.error => AppColors.error.withValues(alpha: 0.45),
    };

    return NouraSurface(
      borderColor: borderColor,
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showProgress) ...[
            const LinearProgressIndicator(),
            const SizedBox(height: AppSpacing.sm),
          ],
          NouraInlineMessage(message: message, tone: tone),
          if (action != null) ...[
            const SizedBox(height: AppSpacing.sm),
            action!,
          ],
        ],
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
