import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/noura_buttons.dart';
import '../../../../core/widgets/noura_inline_message.dart';
import '../../../../core/widgets/noura_surface.dart';
import '../../application/workout_session_draft.dart';
import '../../application/workout_set_input.dart';
import '../../domain/workout.dart';
import 'workout_set_row.dart';

/// Controlled exercise card for workout session logging.
///
/// Renders caller-owned [WorkoutExerciseDraft] metadata and delegates each set
/// row to [WorkoutSetRow] with caller-supplied [validations]. Performs no local
/// parsing, validation, PR/volume arithmetic, catalog creation, or persistence.
class WorkoutExerciseCard extends StatelessWidget {
  const WorkoutExerciseCard({
    required this.input,
    required this.basisLabel,
    required this.validations,
    required this.onLoadChanged,
    required this.onRepsChanged,
    required this.onKindChanged,
    required this.onPerformedChanged,
    required this.onDuplicate,
    required this.onDelete,
    required this.onAddSet,
    this.enabled = true,
    super.key,
  });

  final WorkoutExerciseDraft input;
  final String basisLabel;
  final Map<String, WorkoutSetValidation> validations;
  final void Function(String setId, String rawText) onLoadChanged;
  final void Function(String setId, String rawText) onRepsChanged;
  final void Function(String setId, WorkoutSetKind kind) onKindChanged;
  final void Function(String setId, bool performed) onPerformedChanged;
  final void Function(String setId) onDuplicate;
  final void Function(String setId) onDelete;
  final VoidCallback onAddSet;
  final bool enabled;

  static Key addSetButtonKey(String entryId) =>
      ValueKey('workout-exercise-$entryId-add-set');

  static Key missingValidationKey(String setId) =>
      ValueKey('workout-set-$setId-missing-validation');

  static Key setRowContainerKey(String setId) =>
      ValueKey('workout-set-item-$setId');

  @override
  Widget build(BuildContext context) {
    final (modeLabel, modeIcon, modeColor) = switch (input.mode) {
      WorkoutLoadMode.externalTotal => (
        'Tổng tải ngoài',
        Icons.fitness_center_rounded,
        AppColors.primary,
      ),
      WorkoutLoadMode.repsOnly => (
        'Tự trọng — chỉ đếm số lần',
        Icons.accessibility_new_rounded,
        AppColors.information,
      ),
    };
    final (sideLabel, sideIcon) = switch (input.side) {
      WorkoutSide.bilateral => ('Hai bên', Icons.compare_arrows_rounded),
      WorkoutSide.left => ('Trái', Icons.chevron_left_rounded),
      WorkoutSide.right => ('Phải', Icons.chevron_right_rounded),
    };

    final conventionMessage = switch ((input.mode, input.side)) {
      (WorkoutLoadMode.externalTotal, WorkoutSide.bilateral) =>
        'Quy ước tổng tải ngoài: nhập tổng kg mỗi lần lặp (thanh đòn gồm '
            'thanh và đĩa; hai tạ đơn cùng lúc nhập tổng hai quả).',
      (WorkoutLoadMode.externalTotal, WorkoutSide.left) =>
        'Quy ước tải ngoài một bên (trái): nhập tổng tải của bên trái; '
            'số lần không tự nhân đôi.',
      (WorkoutLoadMode.externalTotal, WorkoutSide.right) =>
        'Quy ước tải ngoài một bên (phải): nhập tổng tải của bên phải; '
            'số lần không tự nhân đôi.',
      (WorkoutLoadMode.repsOnly, _) =>
        'Chế độ tự trọng (chỉ đếm số lần): không nhập tải ngoài; khối lượng '
            'tải ngoài là N/A và không lấy cân nặng hồ sơ.',
    };

    final cardContextLabel =
        '${input.displayName}, $sideLabel, $basisLabel, $modeLabel, '
        'mã mục ${input.entryId}';

    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: NouraSurface(
        elevated: true,
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              container: true,
              header: true,
              label: cardContextLabel,
              excludeSemantics: true,
              child: Text(
                input.displayName,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                _MetadataBadge(
                  icon: Icons.tune_rounded,
                  label: basisLabel,
                  color: AppColors.textPrimary,
                  backgroundColor: AppColors.surfaceInteractive,
                ),
                _MetadataBadge(
                  icon: modeIcon,
                  label: modeLabel,
                  color: modeColor,
                  backgroundColor: modeColor.withValues(alpha: 0.10),
                ),
                _MetadataBadge(
                  icon: sideIcon,
                  label: sideLabel,
                  color: AppColors.secondary,
                  backgroundColor: AppColors.secondaryContainer,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            NouraInlineMessage(
              message: conventionMessage,
              tone: NouraMessageTone.information,
            ),
            const SizedBox(height: AppSpacing.md),
            if (input.sets.isEmpty)
              const NouraInlineMessage(
                message:
                    'Chưa có hiệp nào cho bài tập này. Chạm "Thêm hiệp" để bắt '
                    'đầu ghi.',
                tone: NouraMessageTone.information,
              )
            else
              for (var i = 0; i < input.sets.length; i++)
                _buildSetItem(
                  context,
                  set: input.sets[i],
                  index: i,
                  isLast: i == input.sets.length - 1,
                  sideLabel: sideLabel,
                ),
            const SizedBox(height: AppSpacing.md),
            NouraOutlinedButton(
              key: addSetButtonKey(input.entryId),
              label: 'Thêm hiệp',
              leadingIcon: Icons.add_rounded,
              onPressed: enabled ? onAddSet : null,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSetItem(
    BuildContext context, {
    required WorkoutSetInput set,
    required int index,
    required bool isLast,
    required String sideLabel,
  }) {
    final rowLabel = 'Hiệp ${index + 1}';
    final rowSemanticsContext =
        '${input.displayName} ($sideLabel, ${input.entryId}) • '
        '$rowLabel (${set.id})';
    final validation = validations[set.id];

    return Padding(
      key: ValueKey('workout-set-pad-${set.id}'),
      padding: EdgeInsets.only(bottom: isLast ? 0 : AppSpacing.sm),
      child: Semantics(
        key: setRowContainerKey(set.id),
        container: true,
        explicitChildNodes: true,
        label: rowSemanticsContext,
        child: validation != null
            ? WorkoutSetRow(
                key: ValueKey(set.id),
                input: set,
                validation: validation,
                enabled: enabled,
                label: rowLabel,
                onLoadChanged: (rawText) => onLoadChanged(set.id, rawText),
                onRepsChanged: (rawText) => onRepsChanged(set.id, rawText),
                onKindChanged: (kind) => onKindChanged(set.id, kind),
                onPerformedChanged: (performed) =>
                    onPerformedChanged(set.id, performed),
                onDuplicate: () => onDuplicate(set.id),
                onDelete: () => onDelete(set.id),
              )
            : _MissingValidationRowPlaceholder(
                key: missingValidationKey(set.id),
                set: set,
                label: rowLabel,
              ),
      ),
    );
  }
}

class _MetadataBadge extends StatelessWidget {
  const _MetadataBadge({
    required this.icon,
    required this.label,
    required this.color,
    required this.backgroundColor,
  });

  final IconData icon;
  final String label;
  final Color color;
  final Color backgroundColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xxs + 2,
      ),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(AppRadii.small),
        border: Border.all(color: color.withValues(alpha: 0.24)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: AppSizes.iconSmall, color: color),
          const SizedBox(width: AppSpacing.xs),
          Flexible(
            child: Text(
              label,
              style: Theme.of(
                context,
              ).textTheme.labelMedium?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}

class _MissingValidationRowPlaceholder extends StatelessWidget {
  const _MissingValidationRowPlaceholder({
    required this.set,
    required this.label,
    super.key,
  });

  final WorkoutSetInput set;
  final String label;

  @override
  Widget build(BuildContext context) {
    final kindLabel = set.kind == WorkoutSetKind.warmup
        ? 'Khởi động'
        : 'Hiệp chính';
    final performedLabel = set.performed ? 'Đã thực hiện' : 'Chưa thực hiện';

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
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xxs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  label,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: AppColors.textDisabled,
                  ),
                ),
                Text(
                  '• Mã hiệp: ${set.id}',
                  style: Theme.of(context).textTheme.labelMedium,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              '$kindLabel • $performedLabel',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: AppSpacing.sm),
            NouraInlineMessage(
              message:
                  'Chưa có dữ liệu kiểm tra hợp lệ từ hệ thống cho hiệp '
                  '${set.id}. Hàng này tạm khóa để tránh sai lệch; hãy tải lại '
                  'hoặc chờ đồng bộ trạng thái kiểm tra.',
              tone: NouraMessageTone.warning,
            ),
          ],
        ),
      ),
    );
  }
}
