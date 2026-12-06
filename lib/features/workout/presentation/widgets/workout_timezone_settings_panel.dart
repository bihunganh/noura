import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/noura_buttons.dart';
import '../../../../core/widgets/noura_empty_state.dart';
import '../../../../core/widgets/noura_inline_message.dart';
import '../../../../core/widgets/noura_surface.dart';
import '../../application/workout_timezone_settings_controller.dart';

/// Standalone presentation panel for account-default Workout timezone settings.
///
/// Caller owns [controller] lifecycle; this panel never disposes [controller],
/// queries gateways/SDKs, computes timezone offsets/days, fabricates options,
/// or writes settings on mount/selection.
class WorkoutTimezoneSettingsPanel extends StatefulWidget {
  const WorkoutTimezoneSettingsPanel({
    required this.controller,
    required this.timezoneOptions,
    super.key,
  });

  final WorkoutTimezoneSettingsController controller;
  final Map<String, String> timezoneOptions;

  static const lockedKey = Key('workout-timezone-settings-locked');
  static const loadingKey = Key('workout-timezone-settings-loading');
  static const failedKey = Key('workout-timezone-settings-failed');
  static const contentKey = Key('workout-timezone-settings-content');
  static const statusBadgeKey = Key('workout-timezone-settings-status-badge');
  static const scopeNoticeKey = Key('workout-timezone-settings-scope-notice');
  static const controllerMessageKey = Key('workout-timezone-settings-message');
  static const currentDefaultSectionKey = Key(
    'workout-timezone-settings-current-default',
  );
  static const currentDefaultValueKey = Key(
    'workout-timezone-settings-current-default-value',
  );
  static const reconciliationNoticeKey = Key(
    'workout-timezone-settings-reconciliation-notice',
  );
  static const omittedStoredZoneNoticeKey = Key(
    'workout-timezone-settings-omitted-stored-zone',
  );
  static const pickerSectionKey = Key('workout-timezone-settings-picker');
  static const emptyOptionsKey = Key('workout-timezone-settings-empty-options');
  static const saveButtonKey = Key('workout-timezone-settings-save');
  static const reloadButtonKey = Key('workout-timezone-settings-reload');

  static Key optionKey(String zoneId) =>
      ValueKey<String>('workout-timezone-option:$zoneId');

  @override
  State<WorkoutTimezoneSettingsPanel> createState() =>
      _WorkoutTimezoneSettingsPanelState();
}

class _WorkoutTimezoneSettingsPanelState
    extends State<WorkoutTimezoneSettingsPanel> {
  WorkoutTimezoneSettingsController get controller => widget.controller;
  Map<String, String> get timezoneOptions => widget.timezoneOptions;

  bool _isRendered(
    WorkoutTimezoneSettingsController observed,
    WorkoutTimezoneSettingsState rendered,
  ) =>
      mounted &&
      identical(controller, observed) &&
      identical(observed.state, rendered);

  bool _canReload(WorkoutTimezoneSettingsState state) =>
      state.phase != WorkoutTimezoneSettingsPhase.locked &&
      state.phase != WorkoutTimezoneSettingsPhase.loading &&
      state.phase != WorkoutTimezoneSettingsPhase.saving;

  void _handleSelect(
    WorkoutTimezoneSettingsController observed,
    WorkoutTimezoneSettingsState rendered,
    String zoneId,
  ) {
    if (!_isRendered(observed, rendered) ||
        !rendered.canSelect ||
        !timezoneOptions.containsKey(zoneId)) {
      return;
    }
    controller.select(zoneId);
  }

  void _handleSave(
    WorkoutTimezoneSettingsController observed,
    WorkoutTimezoneSettingsState rendered,
  ) {
    if (!_isRendered(observed, rendered) || !rendered.canSave) return;
    unawaited(controller.saveSelection());
  }

  void _handleReload(
    WorkoutTimezoneSettingsController observed,
    WorkoutTimezoneSettingsState rendered,
  ) {
    if (!_isRendered(observed, rendered) || !_canReload(rendered)) return;
    unawaited(controller.reload());
  }

  String? _friendlyLabelFor(String zoneId) {
    final raw = timezoneOptions[zoneId]?.trim();
    if (raw == null || raw.isEmpty) return null;
    return raw;
  }

  String _displayNameFor(String zoneId) => _friendlyLabelFor(zoneId) ?? zoneId;

  NouraMessageTone _messageTone(WorkoutTimezoneSettingsState state) {
    return switch (state.phase) {
      WorkoutTimezoneSettingsPhase.conflict ||
      WorkoutTimezoneSettingsPhase.uncertain => NouraMessageTone.warning,
      WorkoutTimezoneSettingsPhase.failed => NouraMessageTone.error,
      WorkoutTimezoneSettingsPhase.ready
          when state.preference != null &&
              state.preference!.configured &&
              state.selection == state.preference!.timezoneIana =>
        NouraMessageTone.success,
      _ => NouraMessageTone.error,
    };
  }

  (String, IconData, Color) _statusPresentation(
    WorkoutTimezoneSettingsPhase phase,
  ) {
    return switch (phase) {
      WorkoutTimezoneSettingsPhase.missing => (
        'Chưa thiết lập',
        Icons.schedule_outlined,
        AppColors.warning,
      ),
      WorkoutTimezoneSettingsPhase.ready => (
        'Đã lưu',
        Icons.check_circle_outline_rounded,
        AppColors.fitnessSuccess,
      ),
      WorkoutTimezoneSettingsPhase.saving => (
        'Đang lưu',
        Icons.sync_rounded,
        AppColors.information,
      ),
      WorkoutTimezoneSettingsPhase.conflict => (
        'Cần đối chiếu',
        Icons.sync_problem_rounded,
        AppColors.warning,
      ),
      WorkoutTimezoneSettingsPhase.uncertain => (
        'Chưa xác nhận',
        Icons.help_outline_rounded,
        AppColors.warning,
      ),
      WorkoutTimezoneSettingsPhase.locked => (
        'Đang khóa',
        Icons.lock_outline_rounded,
        AppColors.textSecondary,
      ),
      WorkoutTimezoneSettingsPhase.loading => (
        'Đang tải',
        Icons.schedule_rounded,
        AppColors.information,
      ),
      WorkoutTimezoneSettingsPhase.failed => (
        'Chưa tải được',
        Icons.error_outline_rounded,
        AppColors.error,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final state = controller.state;
        return LayoutBuilder(
          builder: (context, constraints) {
            final body = _buildBody(context, state);
            if (constraints.hasBoundedHeight) {
              return SingleChildScrollView(child: body);
            }
            return body;
          },
        );
      },
    );
  }

  Widget _buildBody(BuildContext context, WorkoutTimezoneSettingsState state) {
    final observed = controller;
    return switch (state.phase) {
      WorkoutTimezoneSettingsPhase.locked => const NouraEmptyState(
        key: WorkoutTimezoneSettingsPanel.lockedKey,
        icon: Icons.lock_outline_rounded,
        title: 'Cài đặt múi giờ đang tạm khóa',
        message:
            'Đăng nhập và hoàn tất hồ sơ để xem hoặc thiết lập múi giờ mặc '
            'định cho các buổi tập mới.',
      ),
      WorkoutTimezoneSettingsPhase.loading => const NouraEmptyState(
        key: WorkoutTimezoneSettingsPanel.loadingKey,
        icon: Icons.schedule_rounded,
        isLoading: true,
        title: 'Đang tải múi giờ mặc định',
        message: 'Đang đọc cấu hình múi giờ mặc định của tài khoản.',
      ),
      WorkoutTimezoneSettingsPhase.failed => Semantics(
        liveRegion: true,
        child: NouraEmptyState(
          key: WorkoutTimezoneSettingsPanel.failedKey,
          icon: Icons.cloud_off_rounded,
          tone: NouraFeedbackTone.error,
          title: 'Chưa tải được múi giờ mặc định',
          message:
              state.message ?? 'Chưa tải được múi giờ mặc định. Hãy tải lại.',
          action: NouraOutlinedButton(
            key: WorkoutTimezoneSettingsPanel.reloadButtonKey,
            label: 'Tải lại',
            leadingIcon: Icons.refresh_rounded,
            onPressed: () => _handleReload(observed, state),
          ),
        ),
      ),
      WorkoutTimezoneSettingsPhase.missing ||
      WorkoutTimezoneSettingsPhase.ready ||
      WorkoutTimezoneSettingsPhase.saving ||
      WorkoutTimezoneSettingsPhase.conflict ||
      WorkoutTimezoneSettingsPhase.uncertain => _buildSettingsCard(
        context,
        state,
      ),
    };
  }

  Widget _buildSettingsCard(
    BuildContext context,
    WorkoutTimezoneSettingsState state,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final observed = controller;
    final (statusLabel, statusIcon, statusColor) = _statusPresentation(
      state.phase,
    );
    final isSaving = state.phase == WorkoutTimezoneSettingsPhase.saving;
    final isReconciliation =
        state.phase == WorkoutTimezoneSettingsPhase.conflict ||
        state.phase == WorkoutTimezoneSettingsPhase.uncertain;
    final canReload = _canReload(state);
    final message = state.message?.trim();

    return KeyedSubtree(
      key: WorkoutTimezoneSettingsPanel.contentKey,
      child: NouraSurface(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Múi giờ mặc định cho buổi tập', style: textTheme.titleLarge),
            const SizedBox(height: AppSpacing.xs),
            Align(
              alignment: Alignment.centerLeft,
              child: _StatusBadge(
                key: WorkoutTimezoneSettingsPanel.statusBadgeKey,
                label: statusLabel,
                icon: statusIcon,
                color: statusColor,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Thay đổi múi giờ mặc định chỉ áp dụng cho các buổi tập tạo mới. '
              'Buổi đang sửa chưa lưu và lịch sử buổi tập cũ giữ nguyên.',
              key: WorkoutTimezoneSettingsPanel.scopeNoticeKey,
              style: textTheme.bodyMedium,
            ),
            if (message != null && message.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              NouraInlineMessage(
                key: WorkoutTimezoneSettingsPanel.controllerMessageKey,
                message: message,
                tone: _messageTone(state),
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            _buildCurrentDefaultSection(context, state),
            const SizedBox(height: AppSpacing.md),
            _buildPickerSection(context, state),
            const SizedBox(height: AppSpacing.lg),
            NouraPrimaryButton(
              key: WorkoutTimezoneSettingsPanel.saveButtonKey,
              label: 'Lưu mặc định',
              isLoading: isSaving,
              onPressed: state.canSave
                  ? () => _handleSave(observed, state)
                  : null,
            ),
            const SizedBox(height: AppSpacing.sm),
            NouraOutlinedButton(
              key: WorkoutTimezoneSettingsPanel.reloadButtonKey,
              label: isReconciliation ? 'Tải lại để đối chiếu' : 'Tải lại',
              leadingIcon: Icons.refresh_rounded,
              onPressed: canReload
                  ? () => _handleReload(observed, state)
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCurrentDefaultSection(
    BuildContext context,
    WorkoutTimezoneSettingsState state,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final pref = state.preference;
    final storedZone = pref?.timezoneIana;
    final isConflict = state.phase == WorkoutTimezoneSettingsPhase.conflict;
    final isUncertain = state.phase == WorkoutTimezoneSettingsPhase.uncertain;
    final isReconciliation = isConflict || isUncertain;
    final isSaving = state.phase == WorkoutTimezoneSettingsPhase.saving;
    final friendlyLabel = storedZone == null
        ? null
        : _friendlyLabelFor(storedZone);
    final showSecondaryZoneId =
        storedZone != null &&
        friendlyLabel != null &&
        friendlyLabel != storedZone;
    final omittedFromOptions =
        storedZone != null && !timezoneOptions.containsKey(storedZone);

    final heading = isReconciliation
        ? 'Bản đọc gần nhất (chưa đối chiếu)'
        : isSaving && storedZone != null
        ? 'Múi giờ mặc định trước khi lưu'
        : storedZone != null
        ? 'Múi giờ mặc định đã lưu'
        : 'Múi giờ mặc định hiện tại';

    final primaryValue = storedZone != null
        ? _displayNameFor(storedZone)
        : isReconciliation
        ? 'Chưa có mặc định ở bản đọc gần nhất'
        : 'Chưa thiết lập';

    return Semantics(
      container: true,
      child: Container(
        key: WorkoutTimezoneSettingsPanel.currentDefaultSectionKey,
        width: double.infinity,
        padding: const EdgeInsets.all(AppSpacing.sm),
        decoration: BoxDecoration(
          color: AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(AppRadii.control),
          border: Border.all(
            color: isReconciliation
                ? AppColors.warning.withValues(alpha: 0.45)
                : AppColors.divider,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(heading, style: textTheme.labelMedium),
            const SizedBox(height: AppSpacing.xxs),
            Text(
              primaryValue,
              key: WorkoutTimezoneSettingsPanel.currentDefaultValueKey,
              style: textTheme.titleMedium,
            ),
            if (showSecondaryZoneId) ...[
              const SizedBox(height: AppSpacing.xxs),
              Text(storedZone, style: textTheme.bodySmall),
            ],
            if (isReconciliation) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                isUncertain
                    ? 'Kết quả lưu trước đó chưa được xác nhận; thay đổi có '
                          'thể đã được ghi trên máy chủ. Bản đọc này chỉ là '
                          'giá trị trước khi lưu, không phải bằng chứng lệnh '
                          'lưu chưa áp dụng. Hãy nhấn "Tải lại để đối chiếu".'
                    : 'Mặc định trên máy chủ đã thay đổi ở nơi khác. Bản đọc '
                          'này đã cũ; hãy nhấn "Tải lại để đối chiếu" rồi chọn '
                          'và lưu lại nếu cần.',
                key: WorkoutTimezoneSettingsPanel.reconciliationNoticeKey,
                style: textTheme.bodySmall?.copyWith(color: AppColors.warning),
              ),
            ] else if (storedZone == null) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Tài khoản chưa có múi giờ mặc định. Hãy chọn thủ công một '
                'múi giờ bên dưới rồi nhấn "Lưu mặc định".',
                style: textTheme.bodySmall,
              ),
            ] else if (omittedFromOptions) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Múi giờ đang lưu ($storedZone) không có trong danh sách chọn '
                'hiện tại và vẫn được giữ nguyên cho tới khi bạn chọn múi giờ '
                'khác rồi nhấn "Lưu mặc định".',
                key: WorkoutTimezoneSettingsPanel.omittedStoredZoneNoticeKey,
                style: textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPickerSection(
    BuildContext context,
    WorkoutTimezoneSettingsState state,
  ) {
    final observed = controller;
    final textTheme = Theme.of(context).textTheme;
    final selection = state.selection;
    final helperText = switch (state.phase) {
      WorkoutTimezoneSettingsPhase.saving =>
        'Đang lưu lựa chọn. Danh sách chọn và các thao tác đang tạm khóa.',
      WorkoutTimezoneSettingsPhase.conflict ||
      WorkoutTimezoneSettingsPhase.uncertain =>
        'Danh sách chọn tạm khóa cho tới khi bạn tải lại để đối chiếu.',
      _ when selection != null && state.canSave =>
        'Đang chọn: ${_displayNameFor(selection)}. Nhấn "Lưu mặc định" để '
            'lưu cho các buổi tập mới.',
      _ when selection != null =>
        'Đang giữ nguyên múi giờ mặc định hiện tại. Chọn múi giờ khác để '
            'thay đổi.',
      _ => 'Chưa có lựa chọn nào. Hãy chọn một múi giờ từ danh sách bên dưới.',
    };

    return Column(
      key: WorkoutTimezoneSettingsPanel.pickerSectionKey,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Chọn múi giờ mặc định', style: textTheme.titleMedium),
        const SizedBox(height: AppSpacing.xxs),
        Text(helperText, style: textTheme.bodySmall),
        const SizedBox(height: AppSpacing.sm),
        if (timezoneOptions.isEmpty)
          const NouraInlineMessage(
            key: WorkoutTimezoneSettingsPanel.emptyOptionsKey,
            tone: NouraMessageTone.information,
            message: 'Chưa có danh sách múi giờ khả dụng để chọn.',
          )
        else
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (index, entry) in timezoneOptions.entries.indexed) ...[
                if (index > 0) const SizedBox(height: AppSpacing.xs),
                _TimezoneOptionTile(
                  key: WorkoutTimezoneSettingsPanel.optionKey(entry.key),
                  zoneId: entry.key,
                  friendlyLabel: _friendlyLabelFor(entry.key),
                  selected: selection == entry.key,
                  enabled: state.canSelect,
                  onSelect: state.canSelect
                      ? () => _handleSelect(observed, state, entry.key)
                      : null,
                ),
              ],
            ],
          ),
      ],
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({
    required this.label,
    required this.icon,
    required this.color,
    super.key,
  });

  final String label;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.09),
          borderRadius: BorderRadius.circular(AppRadii.pill),
          border: Border.all(color: color.withValues(alpha: 0.32)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Icon(icon, size: AppSizes.iconSmall, color: color),
            const SizedBox(width: AppSpacing.xs),
            Flexible(
              child: Text(
                label,
                style: Theme.of(
                  context,
                ).textTheme.labelLarge?.copyWith(color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TimezoneOptionTile extends StatelessWidget {
  const _TimezoneOptionTile({
    required this.zoneId,
    required this.friendlyLabel,
    required this.selected,
    required this.enabled,
    required this.onSelect,
    super.key,
  });

  final String zoneId;
  final String? friendlyLabel;
  final bool selected;
  final bool enabled;
  final VoidCallback? onSelect;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final title = friendlyLabel ?? zoneId;
    final showZoneId = friendlyLabel != null && friendlyLabel != zoneId;
    final semanticLabel = showZoneId ? '$title, $zoneId' : title;

    final backgroundColor = !enabled
        ? AppColors.background
        : selected
        ? AppColors.surfaceSelected
        : AppColors.surfacePrimary;
    final borderColor = !enabled
        ? AppColors.divider
        : selected
        ? AppColors.primary
        : AppColors.borderStrong;
    final titleColor = !enabled
        ? AppColors.textDisabled
        : AppColors.textPrimary;
    final subtitleColor = !enabled
        ? AppColors.textDisabled
        : AppColors.textSecondary;
    final iconColor = !enabled
        ? AppColors.textDisabled
        : selected
        ? AppColors.primary
        : AppColors.textSecondary;

    return Semantics(
      container: true,
      button: true,
      selected: selected,
      enabled: enabled,
      inMutuallyExclusiveGroup: true,
      label: semanticLabel,
      onTap: enabled ? onSelect : null,
      excludeSemantics: true,
      child: Material(
        color: backgroundColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.control),
          side: BorderSide(color: borderColor, width: selected ? 1.5 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onSelect : null,
          canRequestFocus: enabled,
          focusColor: AppColors.focus.withValues(alpha: 0.14),
          hoverColor: AppColors.surfaceInteractive,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: AppSizes.touchTarget),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.sm,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Icon(
                    selected
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_unchecked_rounded,
                    color: iconColor,
                    size: AppSizes.iconMedium,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          style: textTheme.bodyLarge?.copyWith(
                            color: titleColor,
                            fontWeight: selected
                                ? FontWeight.w600
                                : FontWeight.w500,
                          ),
                        ),
                        if (showZoneId) ...[
                          const SizedBox(height: AppSpacing.xxs),
                          Text(
                            zoneId,
                            style: textTheme.bodySmall?.copyWith(
                              color: subtitleColor,
                            ),
                          ),
                        ],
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
