import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/noura_buttons.dart';
import '../../../../core/widgets/noura_inline_message.dart';
import '../../../../core/widgets/noura_surface.dart';
import '../../application/workout_session_draft.dart';
import '../../application/workout_set_input.dart';
import '../../domain/workout.dart';
import '../../planner/live_training.dart';
import 'workout_exercise_title.dart';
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
    this.setAssistant,
    this.removeExercise,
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
  final Widget? setAssistant;
  final Widget? removeExercise;

  static Key addSetButtonKey(String entryId) =>
      ValueKey('workout-exercise-$entryId-add-set');

  static Key missingValidationKey(String setId) =>
      ValueKey('workout-set-$setId-missing-validation');

  static Key setRowContainerKey(String setId) =>
      ValueKey('workout-set-item-$setId');

  @override
  Widget build(BuildContext context) {
    final live = LiveEntry.of(context, input);
    final modeLabel = input.mode == WorkoutLoadMode.externalTotal
        ? 'Mức tạ mỗi lần'
        : 'Tự trọng — chỉ đếm số lần';
    final sideLabel = switch (input.side) {
      WorkoutSide.bilateral => 'Hai bên',
      WorkoutSide.left => 'Trái',
      WorkoutSide.right => 'Phải',
    };

    final conventionMessage = switch ((input.mode, input.side)) {
      (WorkoutLoadMode.externalTotal, WorkoutSide.bilateral) =>
        'Với thanh đòn, tính cả thanh và bánh tạ. Với hai tạ đơn nâng cùng lúc, cộng khối lượng hai quả.',
      (WorkoutLoadMode.externalTotal, WorkoutSide.left) =>
        'Chỉ ghi tạ của bên trái. Không nhân đôi số kg hoặc số lần.',
      (WorkoutLoadMode.externalTotal, WorkoutSide.right) =>
        'Chỉ ghi tạ của bên phải. Không nhân đôi số kg hoặc số lần.',
      (WorkoutLoadMode.repsOnly, _) =>
        'Bài tự trọng chỉ tính số lần. Cân nặng của bạn không được tính vào mức tạ.',
    };
    final cardContextLabel = [
      ?workoutEnglishName(input.exerciseId, input.displayName),
      input.displayName,
      sideLabel,
      basisLabel,
      modeLabel,
    ].join(', ');

    final palette = AppColors.of(context);
    final stackActions =
        live != null &&
        (MediaQuery.textScalerOf(context).scale(1) > 1.2 ||
            MediaQuery.sizeOf(context).width < 355);
    final help = ExpansionTile(
      leading: const Icon(Icons.info_outline_rounded, size: 20),
      title: Text(modeLabel, style: Theme.of(context).textTheme.labelLarge),
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(bottom: 12),
      shape: const Border(),
      children: [
        if (input.mode == WorkoutLoadMode.externalTotal) ...[
          Text(
            'Một tạ 10 kg × 10 lần → nhập 10 vào cả hai ô.',
            style: Theme.of(context).textTheme.labelLarge,
          ),
          const SizedBox(height: 6),
        ],
        Text(conventionMessage, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: NouraSurface(
        elevated: live == null,
        color: live == null ? palette.surfacePrimary : Colors.transparent,
        borderColor: live == null ? palette.divider : Colors.transparent,
        padding: live == null
            ? const EdgeInsets.all(AppSpacing.md)
            : EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (live != null) ...[
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: palette.peach,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: SizedBox.square(
                      dimension: 48,
                      child: Icon(
                        Icons.fitness_center_rounded,
                        color: palette.onAccent,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Semantics(
                    container: true,
                    header: true,
                    label: cardContextLabel,
                    excludeSemantics: true,
                    child: WorkoutExerciseTitle(
                      input.exerciseId,
                      input.displayName,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                ),
                if (live == null)
                  ?removeExercise
                else if (!stackActions)
                  ?live.substituteAction,
              ],
            ),
            if (stackActions && live.substituteAction != null)
              Align(
                alignment: Alignment.centerRight,
                child: live.substituteAction,
              ),
            if (live == null)
              Wrap(
                spacing: 10,
                runSpacing: 4,
                children: [
                  Text(
                    basisLabel,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  Text(
                    sideLabel,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: AppColors.of(context).fitnessSuccess,
                    ),
                  ),
                ],
              ),
            if (live != null) ...[
              Text(basisLabel, style: Theme.of(context).textTheme.bodySmall),
              live.header(context, sideLabel),
            ],
            if (live == null) help,
            if (input.sets.isEmpty)
              Text(
                'Chưa có hiệp nào',
                style: Theme.of(context).textTheme.bodySmall,
                textAlign: TextAlign.center,
              )
            else
              for (var i = 0; i < input.sets.length; i++)
                _buildSetItem(
                  context,
                  live: live != null,
                  tools: live?.row(context, i),
                  set: input.sets[i],
                  index: i,
                  isLast: i == input.sets.length - 1,
                  sideLabel: sideLabel,
                ),
            const SizedBox(height: AppSpacing.xs),
            if (live != null) ...[
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  TextButton.icon(
                    key: addSetButtonKey(input.entryId),
                    onPressed: enabled ? onAddSet : null,
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Thêm hiệp'),
                  ),
                  ?live.advancedControl,
                ],
              ),
              Row(
                children: [
                  Expanded(child: help),
                  ?removeExercise,
                ],
              ),
            ] else
              NouraOutlinedButton(
                key: addSetButtonKey(input.entryId),
                label: 'Thêm hiệp',
                leadingIcon: Icons.add_rounded,
                onPressed: enabled ? onAddSet : null,
              ),
            if (enabled && setAssistant != null) ...[
              setAssistant!,
              const SizedBox(height: AppSpacing.sm),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSetItem(
    BuildContext context, {
    required Widget? tools,
    required bool live,
    required WorkoutSetInput set,
    required int index,
    required bool isLast,
    required String sideLabel,
  }) {
    final rowLabel = 'Hiệp ${index + 1}';
    final rowSemanticsContext = '${input.displayName} ($sideLabel) • $rowLabel';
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
                tools: tools,
                live: live,
                validation: validation,
                enabled: enabled,
                label: rowLabel,
                setNumber: index + 1,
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
        color: AppColors.of(context).background,
        borderColor: AppColors.of(context).warning.withValues(alpha: 0.45),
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
                    color: AppColors.of(context).textDisabled,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              '$kindLabel • $performedLabel',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: AppSpacing.sm),
            const NouraInlineMessage(
              message:
                  'Hiệp này tạm khóa vì chưa kiểm tra được dữ liệu. Hãy thử tải lại.',
              tone: NouraMessageTone.warning,
            ),
          ],
        ),
      ),
    );
  }
}
