import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/noura_buttons.dart';
import '../../../../core/widgets/noura_empty_state.dart';
import '../../../../core/widgets/noura_inline_message.dart';
import '../../../../core/widgets/noura_surface.dart';
import '../../application/progress_photo_deletion.dart';
import '../../application/progress_photo_deletion_controller.dart';
import '../../domain/progress.dart';
import 'progress_display.dart';

/// Standalone presentation section for local pending-delete inspection,
/// metadata target selection, explicit inline deletion confirmation, and
/// pending deletion reconciliation.
///
/// Caller owns [controller] and all underlying service lifecycles. This widget
/// never disposes [controller] or injected services, never performs journal,
/// SDK, Auth, HTTP, Storage, calendar, or image-cache operations, never creates
/// independent async busy/success/error state, and keys its own selector popup
/// by `(controller, controller.bindingIdentity)` so rebinding or replacement
/// disposes only its obsolete menu without closing unrelated app dialogs.
class ProgressPhotoDeletionSection extends StatefulWidget {
  const ProgressPhotoDeletionSection({required this.controller, super.key});

  final ProgressPhotoDeletionController controller;

  static const rootKey = Key('progress-photo-deletion-section');
  static const closedGateKey = Key('progress-photo-deletion-closed-gate');
  static const busyNoticeKey = Key('progress-photo-deletion-busy');
  static const statusMessageKey = Key('progress-photo-deletion-status');
  static const checkSectionKey = Key('progress-photo-deletion-check-section');
  static const needsCheckNoticeKey = Key(
    'progress-photo-deletion-needs-check-notice',
  );
  static const checkPendingButtonKey = Key(
    'progress-photo-deletion-check-pending',
  );
  static const selectorFieldKey = Key('progress-photo-deletion-selector');
  static const emptyChoicesKey = Key('progress-photo-deletion-empty-choices');
  static const selectedCardKey = Key('progress-photo-deletion-selected-card');
  static const selectedTargetKey = Key(
    'progress-photo-deletion-selected-target',
  );
  static const localHideNoticeKey = Key(
    'progress-photo-deletion-local-hide-notice',
  );
  static const confirmButtonKey = Key('progress-photo-deletion-confirm');
  static const cancelSelectionButtonKey = Key(
    'progress-photo-deletion-cancel-selection',
  );
  static const pendingCardKey = Key('progress-photo-deletion-pending-card');
  static const pendingNoticeKey = Key('progress-photo-deletion-pending-notice');
  static const reconcileButtonKey = Key('progress-photo-deletion-reconcile');

  /// Stable label format consistent with the existing private photo viewer so
  /// multiple same-date photos can be distinguished without exposing URLs,
  /// paths, tokens, commands, proofs, or hidden metadata.
  static String photoChoiceLabel(ProgressPhoto photo) =>
      '${photo.date.displayDay} · ${photo.id}';

  @override
  State<ProgressPhotoDeletionSection> createState() =>
      _ProgressPhotoDeletionSectionState();
}

class _ProgressPhotoDeletionSectionState
    extends State<ProgressPhotoDeletionSection> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(covariant ProgressPhotoDeletionSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _onControllerChanged() {
    if (!mounted) return;
    setState(() {});
  }

  bool _matchesCapturedContext({
    required ProgressPhotoDeletionController observed,
    required Object observedBinding,
    required ProgressPhotoDeletionState observedState,
  }) =>
      mounted &&
      identical(widget.controller, observed) &&
      identical(observed.bindingIdentity, observedBinding) &&
      identical(observed.state, observedState) &&
      !observed.state.isBusy;

  bool _samePhoto(ProgressPhoto? current, ProgressPhoto expected) =>
      current != null &&
      current.ownerId == expected.ownerId &&
      current.id == expected.id &&
      current.version == expected.version;

  bool _samePendingIntent(
    ProgressPhotoDeleteIntent? current,
    ProgressPhotoDeleteIntent? expected,
  ) {
    if (expected == null) return current == null;
    return current != null && current.sameAs(expected);
  }

  void _handleSelectionChanged({
    required ProgressPhotoDeletionController observed,
    required Object observedBinding,
    required ProgressPhotoDeletionState observedState,
    required (String, int)? selectedKey,
  }) {
    if (!_matchesCapturedContext(
          observed: observed,
          observedBinding: observedBinding,
          observedState: observedState,
        ) ||
        !observed.canSelect ||
        selectedKey == null) {
      return;
    }
    final (id, version) = selectedKey;
    final matching = observed.state.choices.where(
      (p) => p.id == id && p.version == version,
    );
    if (matching.length != 1) return;
    observed.selectPhoto(matching.single.id, matching.single.version);
  }

  void _handleInspectPending({
    required ProgressPhotoDeletionController observed,
    required Object observedBinding,
    required ProgressPhotoDeletionState observedState,
  }) {
    if (!_matchesCapturedContext(
          observed: observed,
          observedBinding: observedBinding,
          observedState: observedState,
        ) ||
        !observed.canCheck) {
      return;
    }
    unawaited(observed.inspectPending());
  }

  void _handleConfirm({
    required ProgressPhotoDeletionController observed,
    required Object observedBinding,
    required ProgressPhotoDeletionState observedState,
    required ProgressPhoto expectedSelected,
  }) {
    if (!_matchesCapturedContext(
          observed: observed,
          observedBinding: observedBinding,
          observedState: observedState,
        ) ||
        !observed.canConfirm ||
        observed.state.phase != ProgressPhotoDeletionPhase.selected ||
        !_samePhoto(observed.state.selected, expectedSelected) ||
        !observed.state.choices.any((p) => _samePhoto(p, expectedSelected))) {
      return;
    }
    unawaited(observed.confirm(userConfirmed: true));
  }

  void _handleCancelSelection({
    required ProgressPhotoDeletionController observed,
    required Object observedBinding,
    required ProgressPhotoDeletionState observedState,
    required ProgressPhoto expectedSelected,
  }) {
    if (!_matchesCapturedContext(
          observed: observed,
          observedBinding: observedBinding,
          observedState: observedState,
        ) ||
        !observed.canSelect ||
        observed.state.phase != ProgressPhotoDeletionPhase.selected ||
        !_samePhoto(observed.state.selected, expectedSelected)) {
      return;
    }
    observed.cancelSelection();
  }

  void _handleReconcile({
    required ProgressPhotoDeletionController observed,
    required Object observedBinding,
    required ProgressPhotoDeletionState observedState,
    required ProgressPhotoDeleteIntent? expectedPending,
  }) {
    if (!_matchesCapturedContext(
          observed: observed,
          observedBinding: observedBinding,
          observedState: observedState,
        ) ||
        !observed.canReconcile ||
        (observed.state.phase != ProgressPhotoDeletionPhase.pending &&
            observed.state.pending == null) ||
        !_samePendingIntent(observed.state.pending, expectedPending)) {
      return;
    }
    unawaited(observed.reconcile(userConfirmed: true));
  }

  NouraMessageTone _toneForPhase(ProgressPhotoDeletionPhase phase) =>
      switch (phase) {
        ProgressPhotoDeletionPhase.deleted => NouraMessageTone.success,
        ProgressPhotoDeletionPhase.pending => NouraMessageTone.warning,
        ProgressPhotoDeletionPhase.failed => NouraMessageTone.error,
        _ => NouraMessageTone.information,
      };

  String _busyMessageFor(ProgressPhotoDeletionPhase phase) => switch (phase) {
    ProgressPhotoDeletionPhase.needsCheck ||
    ProgressPhotoDeletionPhase.failed =>
      'Đang kiểm tra yêu cầu xóa trên thiết bị…',
    ProgressPhotoDeletionPhase.selected => 'Đang ẩn ảnh và gửi yêu cầu xóa…',
    ProgressPhotoDeletionPhase.pending => 'Đang kiểm tra kết quả xóa ảnh…',
    _ => 'Đang xử lý yêu cầu xóa ảnh...',
  };

  List<ProgressPhoto> _uniqueChoices(List<ProgressPhoto> choices) {
    final counts = <(String, int), int>{};
    for (final photo in choices) {
      final key = (photo.id, photo.version);
      counts[key] = (counts[key] ?? 0) + 1;
    }
    return [
      for (final photo in choices)
        if (counts[(photo.id, photo.version)] == 1) photo,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final observed = widget.controller;
    final state = observed.state;
    final binding = observed.bindingIdentity;
    final textTheme = Theme.of(context).textTheme;
    final isLocked = state.phase == ProgressPhotoDeletionPhase.locked;
    final openingAlbum =
        observed.policy.privatePhotosOnly &&
        (state.phase == ProgressPhotoDeletionPhase.needsCheck ||
            state.phase == ProgressPhotoDeletionPhase.failed);

    return Semantics(
      container: true,
      label: openingAlbum
          ? 'Mở album riêng tư'
          : 'Xóa ảnh hoặc kiểm tra yêu cầu xóa',
      child: KeyedSubtree(
        key: ProgressPhotoDeletionSection.rootKey,
        child: isLocked
            ? Text(
                'Hiện chưa thể xóa ảnh riêng tư.',
                key: ProgressPhotoDeletionSection.closedGateKey,
                style: textTheme.bodySmall,
                textAlign: TextAlign.center,
              )
            : NouraSurface(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      openingAlbum
                          ? 'Album riêng tư'
                          : 'Xóa ảnh tiến trình riêng tư',
                      style: textTheme.titleMedium,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    _buildActiveBody(context, observed, state, binding),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _buildActiveBody(
    BuildContext context,
    ProgressPhotoDeletionController observed,
    ProgressPhotoDeletionState state,
    Object binding,
  ) {
    final message = state.message?.trim();
    final isBusy = state.isBusy;
    final isNeedsCheckOrFailed =
        state.phase == ProgressPhotoDeletionPhase.needsCheck ||
        state.phase == ProgressPhotoDeletionPhase.failed;
    final isPending =
        state.phase == ProgressPhotoDeletionPhase.pending ||
        state.pending != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (isBusy) ...[
          NouraInlineMessage(
            key: ProgressPhotoDeletionSection.busyNoticeKey,
            tone: NouraMessageTone.information,
            message: _busyMessageFor(state.phase),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        if (message != null && message.isNotEmpty) ...[
          NouraInlineMessage(
            key: ProgressPhotoDeletionSection.statusMessageKey,
            tone: _toneForPhase(state.phase),
            message: message,
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        if (isNeedsCheckOrFailed)
          _buildCheckSection(context, observed, state, binding)
        else if (isPending)
          _buildPendingCard(context, observed, state, binding)
        else
          _buildSelectionAndConfirmBody(context, observed, state, binding),
      ],
    );
  }

  Widget _buildCheckSection(
    BuildContext context,
    ProgressPhotoDeletionController observed,
    ProgressPhotoDeletionState state,
    Object binding,
  ) {
    final canCheckNow = observed.canCheck && !state.isBusy;
    return Column(
      key: ProgressPhotoDeletionSection.checkSectionKey,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        NouraInlineMessage(
          key: ProgressPhotoDeletionSection.needsCheckNoticeKey,
          tone: NouraMessageTone.information,
          message: observed.policy.privatePhotosOnly
              ? 'Trước khi hiện ảnh, NOURA kiểm tra yêu cầu xóa đang chờ trên máy. Bước này không xóa ảnh hay gửi lại yêu cầu.'
              : 'Ảnh tạm ẩn khi kiểm tra yêu cầu xóa. Không thấy yêu cầu trên máy không đồng nghĩa ảnh đã bị xóa hoặc quyền truy cập đã bị thu hồi.',
        ),
        const SizedBox(height: AppSpacing.md),
        NouraPrimaryButton(
          key: ProgressPhotoDeletionSection.checkPendingButtonKey,
          label: observed.policy.privatePhotosOnly
              ? 'Kiểm tra và mở album'
              : 'Kiểm tra yêu cầu xóa chờ',
          leadingIcon: Icons.fact_check_outlined,
          isLoading: state.isBusy,
          onPressed: canCheckNow
              ? () => _handleInspectPending(
                  observed: observed,
                  observedBinding: binding,
                  observedState: state,
                )
              : null,
        ),
      ],
    );
  }

  Widget _buildSelectionAndConfirmBody(
    BuildContext context,
    ProgressPhotoDeletionController observed,
    ProgressPhotoDeletionState state,
    Object binding,
  ) {
    final choices = _uniqueChoices(state.choices);
    final labels = observed.policy.privatePhotosOnly
        ? deletionAlbumLabels(choices)
        : {
            for (final p in choices)
              p: ProgressPhotoDeletionSection.photoChoiceLabel(p),
          };
    final selected = state.selected;
    final selectedMatchesChoices =
        selected != null &&
        choices.any(
          (p) => p.id == selected.id && p.version == selected.version,
        );
    final selectedValue = selectedMatchesChoices
        ? (selected.id, selected.version)
        : null;
    final canSelectNow = observed.canSelect && !state.isBusy;
    final isSubmittingSelection =
        state.phase == ProgressPhotoDeletionPhase.selected &&
        selected != null &&
        state.isBusy;
    final showSelectedCard =
        state.phase == ProgressPhotoDeletionPhase.selected &&
        selected != null &&
        (selectedMatchesChoices || isSubmittingSelection);
    final canConfirmNow =
        observed.canConfirm && !state.isBusy && selectedMatchesChoices;
    final showCancelSelection =
        showSelectedCard && !state.isBusy && selectedMatchesChoices;
    final canRecheckNow =
        observed.canCheck && !state.isBusy && !showSelectedCard;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (choices.isEmpty && !isSubmittingSelection)
          const NouraEmptyState(
            key: ProgressPhotoDeletionSection.emptyChoicesKey,
            icon: Icons.photo_library_outlined,
            title: 'Không có ảnh sẵn sàng để xóa',
            message:
                'Hiện không có bản ghi ảnh sẵn sàng nào trong khoảng ngày '
                'đang xem.',
          )
        else if (choices.isNotEmpty)
          _DeletionPhotoSelector(
            key: ValueKey<(ProgressPhotoDeletionController, Object)>((
              observed,
              binding,
            )),
            fieldKey: ProgressPhotoDeletionSection.selectorFieldKey,
            value: selectedValue,
            choices: choices,
            labels: labels,
            enabled: canSelectNow,
            onChanged: (value) => _handleSelectionChanged(
              observed: observed,
              observedBinding: binding,
              observedState: state,
              selectedKey: value,
            ),
          ),
        if (showSelectedCard) ...[
          if (choices.isNotEmpty) const SizedBox(height: AppSpacing.md),
          _buildSelectedCard(
            context,
            observed: observed,
            state: state,
            binding: binding,
            selected: selected,
            label: labels[selected] ?? selected.date.displayDay,
            canConfirmNow: canConfirmNow,
            showCancelSelection: showCancelSelection,
          ),
        ] else ...[
          const SizedBox(height: AppSpacing.md),
          NouraOutlinedButton(
            key: ProgressPhotoDeletionSection.checkPendingButtonKey,
            label: 'Kiểm tra yêu cầu xóa chờ',
            leadingIcon: Icons.fact_check_outlined,
            onPressed: canRecheckNow
                ? () => _handleInspectPending(
                    observed: observed,
                    observedBinding: binding,
                    observedState: state,
                  )
                : null,
          ),
        ],
      ],
    );
  }

  Widget _buildSelectedCard(
    BuildContext context, {
    required ProgressPhotoDeletionController observed,
    required ProgressPhotoDeletionState state,
    required Object binding,
    required ProgressPhoto selected,
    required String label,
    required bool canConfirmNow,
    required bool showCancelSelection,
  }) {
    final textTheme = Theme.of(context).textTheme;

    return Container(
      key: ProgressPhotoDeletionSection.selectedCardKey,
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.of(context).background,
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(color: AppColors.of(context).warning),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            container: true,
            label: 'Ảnh đã chọn để xóa: $label',
            child: Column(
              key: ProgressPhotoDeletionSection.selectedTargetKey,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Ảnh đã chọn để xóa', style: textTheme.titleSmall),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  label,
                  style: textTheme.bodyMedium?.copyWith(
                    color: AppColors.of(context).textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Ngày ảnh: ${selected.date.displayDay}',
                  style: textTheme.bodySmall?.copyWith(
                    color: AppColors.of(context).textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          const NouraInlineMessage(
            key: ProgressPhotoDeletionSection.localHideNoticeKey,
            tone: NouraMessageTone.warning,
            message:
                'Sau khi xác nhận, NOURA ẩn ảnh ngay cả trong phần so sánh và thu hồi quyền truy cập trong lúc kiểm tra ảnh đã được gỡ khỏi kho lưu trữ của ứng dụng. '
                'Thao tác này không đảm bảo xóa bản sao lưu, dữ liệu còn ở nhà cung cấp, ảnh đã tải về hoặc ảnh chụp màn hình.',
          ),
          const SizedBox(height: AppSpacing.md),
          NouraPrimaryButton(
            key: ProgressPhotoDeletionSection.confirmButtonKey,
            label: 'Xác nhận xóa ảnh',
            leadingIcon: Icons.delete_outline_rounded,
            isLoading: state.isBusy,
            onPressed: canConfirmNow
                ? () => _handleConfirm(
                    observed: observed,
                    observedBinding: binding,
                    observedState: state,
                    expectedSelected: selected,
                  )
                : null,
          ),
          if (showCancelSelection) ...[
            const SizedBox(height: AppSpacing.xs),
            NouraOutlinedButton(
              key: ProgressPhotoDeletionSection.cancelSelectionButtonKey,
              label: 'Bỏ chọn ảnh',
              leadingIcon: Icons.close_rounded,
              onPressed: () => _handleCancelSelection(
                observed: observed,
                observedBinding: binding,
                observedState: state,
                expectedSelected: selected,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPendingCard(
    BuildContext context,
    ProgressPhotoDeletionController observed,
    ProgressPhotoDeletionState state,
    Object binding,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final canReconcileNow = observed.canReconcile && !state.isBusy;
    final expectedPending = state.pending;

    return Container(
      key: ProgressPhotoDeletionSection.pendingCardKey,
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.of(context).background,
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(color: AppColors.of(context).warning),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Đang chờ xác nhận kết quả xóa', style: textTheme.titleSmall),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Ảnh vẫn ẩn và giữ suất ảnh trong ngày cho tới khi xác nhận đã gỡ ảnh và thu hồi quyền truy cập. '
            'Đừng gửi lại yêu cầu, không tải lên ảnh mới để thay thế. Ứng dụng không tự thử lại hoặc hiện lại ảnh. '
            'Không đảm bảo xóa bản sao lưu, dữ liệu còn ở nhà cung cấp, ảnh đã tải về hoặc ảnh chụp màn hình.',
            key: ProgressPhotoDeletionSection.pendingNoticeKey,
            style: textTheme.bodySmall?.copyWith(
              color: AppColors.of(context).textSecondary,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          NouraPrimaryButton(
            key: ProgressPhotoDeletionSection.reconcileButtonKey,
            label: 'Đối soát yêu cầu xóa',
            leadingIcon: Icons.sync_rounded,
            isLoading: state.isBusy,
            onPressed: canReconcileNow
                ? () => _handleReconcile(
                    observed: observed,
                    observedBinding: binding,
                    observedState: state,
                    expectedPending: expectedPending,
                  )
                : null,
          ),
        ],
      ),
    );
  }
}

class _DeletionPhotoSelector extends StatefulWidget {
  const _DeletionPhotoSelector({
    required this.fieldKey,
    required this.value,
    required this.choices,
    required this.labels,
    required this.enabled,
    required this.onChanged,
    super.key,
  });

  final Key fieldKey;
  final (String, int)? value;
  final List<ProgressPhoto> choices;
  final Map<ProgressPhoto, String> labels;
  final bool enabled;
  final ValueChanged<(String, int)?> onChanged;

  @override
  State<_DeletionPhotoSelector> createState() => _DeletionPhotoSelectorState();
}

class _DeletionPhotoSelectorState extends State<_DeletionPhotoSelector> {
  final MenuController _menuController = MenuController();

  @override
  void didUpdateWidget(covariant _DeletionPhotoSelector oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && _menuController.isOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !widget.enabled && _menuController.isOpen) {
          _menuController.close();
        }
      });
    }
  }

  ProgressPhoto? _selectedPhoto() {
    final target = widget.value;
    if (target == null) return null;
    for (final photo in widget.choices) {
      if (photo.id == target.$1 && photo.version == target.$2) {
        return photo;
      }
    }
    return null;
  }

  void _toggleMenu() {
    if (!widget.enabled) return;
    if (_menuController.isOpen) {
      _menuController.close();
    } else {
      _menuController.open();
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final selected = _selectedPhoto();
    final displayText = selected == null
        ? 'Chưa chọn ảnh để xóa'
        : widget.labels[selected]!;

    return LayoutBuilder(
      builder: (context, constraints) {
        final menuMaxWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 320.0;
        return MenuAnchor(
          controller: _menuController,
          style: MenuStyle(
            maximumSize: WidgetStatePropertyAll(Size(menuMaxWidth, 320)),
          ),
          menuChildren: [
            for (final photo in widget.choices)
              MenuItemButton(
                onPressed: widget.enabled
                    ? () => widget.onChanged((photo.id, photo.version))
                    : null,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: AppSizes.touchTarget,
                    maxWidth: (menuMaxWidth - AppSpacing.lg).clamp(
                      120.0,
                      menuMaxWidth,
                    ),
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      widget.labels[photo]!,
                      overflow: TextOverflow.ellipsis,
                      maxLines: 2,
                      style: textTheme.bodyMedium?.copyWith(
                        color: AppColors.of(context).textPrimary,
                      ),
                    ),
                  ),
                ),
              ),
          ],
          builder: (context, controller, child) => Semantics(
            container: true,
            button: true,
            enabled: widget.enabled,
            label: 'Chọn ảnh tiến trình để xóa: $displayText',
            child: InkWell(
              key: widget.fieldKey,
              onTap: widget.enabled ? _toggleMenu : null,
              borderRadius: BorderRadius.circular(AppRadii.control),
              child: InputDecorator(
                isEmpty: selected == null,
                decoration: InputDecoration(
                  labelText: 'Chọn ảnh tiến trình để xóa',
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                  enabled: widget.enabled,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: AppSpacing.xxs,
                  ),
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: AppSizes.touchTarget,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          displayText,
                          overflow: TextOverflow.ellipsis,
                          maxLines: 2,
                          style: textTheme.bodyMedium?.copyWith(
                            color: selected == null
                                ? AppColors.of(context).textDisabled
                                : AppColors.of(context).textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Icon(
                        controller.isOpen
                            ? Icons.arrow_drop_up_rounded
                            : Icons.arrow_drop_down_rounded,
                        color: widget.enabled
                            ? AppColors.of(context).textSecondary
                            : AppColors.of(context).textDisabled,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
