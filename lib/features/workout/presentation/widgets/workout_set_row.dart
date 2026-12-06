import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/noura_inline_message.dart';
import '../../../../core/widgets/noura_surface.dart';
import '../../application/workout_set_input.dart';
import '../../domain/workout.dart';

/// Controlled single-set editor row for workout logging.
///
/// Renders raw caller-owned text and externally computed [validation] without
/// parsing numbers, calculating PR/volume, or persisting state.
class WorkoutSetRow extends StatefulWidget {
  const WorkoutSetRow({
    required this.input,
    required this.validation,
    required this.label,
    required this.onLoadChanged,
    required this.onRepsChanged,
    required this.onKindChanged,
    required this.onPerformedChanged,
    required this.onDuplicate,
    required this.onDelete,
    this.enabled = true,
    super.key,
  });

  final WorkoutSetInput input;
  final WorkoutSetValidation validation;
  final bool enabled;
  final String label;
  final ValueChanged<String> onLoadChanged;
  final ValueChanged<String> onRepsChanged;
  final ValueChanged<WorkoutSetKind> onKindChanged;
  final ValueChanged<bool> onPerformedChanged;
  final VoidCallback onDuplicate;
  final VoidCallback onDelete;

  static Key loadFieldKey(String setId) => ValueKey('workout-set-$setId-load');

  static Key repsFieldKey(String setId) => ValueKey('workout-set-$setId-reps');

  static Key kindToggleKey(String setId) => ValueKey('workout-set-$setId-kind');

  static Key performedToggleKey(String setId) =>
      ValueKey('workout-set-$setId-performed');

  static Key duplicateButtonKey(String setId) =>
      ValueKey('workout-set-$setId-duplicate');

  static Key deleteButtonKey(String setId) =>
      ValueKey('workout-set-$setId-delete');

  @override
  State<WorkoutSetRow> createState() => _WorkoutSetRowState();
}

class _WorkoutSetRowState extends State<WorkoutSetRow> {
  late final TextEditingController _loadController;
  late final TextEditingController _repsController;

  @override
  void initState() {
    super.initState();
    _loadController = TextEditingController(text: widget.input.loadText);
    _repsController = TextEditingController(text: widget.input.repsText);
  }

  @override
  void didUpdateWidget(covariant WorkoutSetRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncController(_loadController, widget.input.loadText);
    _syncController(_repsController, widget.input.repsText);
  }

  @override
  void dispose() {
    _loadController.dispose();
    _repsController.dispose();
    super.dispose();
  }

  void _syncController(TextEditingController controller, String nextText) {
    if (controller.text == nextText) return;
    controller.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: nextText.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    final input = widget.input;
    final validation = widget.validation;
    final isRepsOnly = input.mode == WorkoutLoadMode.repsOnly;
    final isWarmup = input.kind == WorkoutSetKind.warmup;
    final loadError = validation.fieldErrors['load'];
    final repsError = validation.fieldErrors['reps'];
    final extraErrors = <String>[
      for (final entry in validation.fieldErrors.entries)
        if (entry.key != 'reps' && (isRepsOnly || entry.key != 'load'))
          entry.value,
    ];

    final borderColor = validation.hasBlockingErrors
        ? AppColors.error.withValues(alpha: 0.45)
        : validation.warnings.isNotEmpty
        ? AppColors.warning.withValues(alpha: 0.45)
        : AppColors.divider;

    return Semantics(
      container: true,
      child: NouraSurface(
        borderColor: borderColor,
        padding: const EdgeInsets.all(AppSpacing.md),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final stackInputs =
                constraints.maxWidth < 300 ||
                MediaQuery.textScalerOf(context).scale(1) > 1.35;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildHeader(context, stackHeader: stackInputs),
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    _SetStateToggle(
                      key: WorkoutSetRow.kindToggleKey(input.id),
                      enabled: widget.enabled,
                      toggled: isWarmup,
                      icon: isWarmup
                          ? Icons.local_fire_department_outlined
                          : Icons.fitness_center_rounded,
                      label: isWarmup ? 'Khởi động' : 'Hiệp chính',
                      semanticLabel:
                          'Loại hiệp: ${isWarmup ? 'Khởi động' : 'Hiệp chính'}',
                      foregroundColor: isWarmup
                          ? AppColors.warning
                          : AppColors.primary,
                      backgroundColor: isWarmup
                          ? AppColors.warning.withValues(alpha: 0.12)
                          : AppColors.secondaryContainer,
                      borderColor: isWarmup
                          ? AppColors.warning.withValues(alpha: 0.36)
                          : AppColors.primary.withValues(alpha: 0.24),
                      onTap: () => widget.onKindChanged(
                        isWarmup
                            ? WorkoutSetKind.working
                            : WorkoutSetKind.warmup,
                      ),
                    ),
                    _SetStateToggle(
                      key: WorkoutSetRow.performedToggleKey(input.id),
                      enabled: widget.enabled,
                      toggled: input.performed,
                      icon: input.performed
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      label: input.performed
                          ? 'Đã thực hiện'
                          : 'Chưa thực hiện',
                      semanticLabel:
                          'Trạng thái thực hiện: '
                          '${input.performed ? 'Đã thực hiện' : 'Chưa thực hiện'}',
                      foregroundColor: input.performed
                          ? AppColors.fitnessSuccess
                          : AppColors.textSecondary,
                      backgroundColor: input.performed
                          ? AppColors.surfaceSelected
                          : AppColors.surfaceInteractive,
                      borderColor: input.performed
                          ? AppColors.fitnessSuccess.withValues(alpha: 0.36)
                          : AppColors.divider,
                      onTap: () => widget.onPerformedChanged(!input.performed),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                if (isRepsOnly) ...[
                  const _RepsOnlyNotice(),
                  const SizedBox(height: AppSpacing.sm),
                  _buildRepsField(repsError),
                ] else if (stackInputs) ...[
                  _buildLoadField(loadError),
                  const SizedBox(height: AppSpacing.sm),
                  _buildRepsField(repsError),
                ] else
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: _buildLoadField(loadError)),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(child: _buildRepsField(repsError)),
                    ],
                  ),
                for (final error in extraErrors) ...[
                  const SizedBox(height: AppSpacing.sm),
                  NouraInlineMessage(
                    message: error,
                    tone: NouraMessageTone.error,
                  ),
                ],
                for (final warning in validation.warnings) ...[
                  const SizedBox(height: AppSpacing.sm),
                  NouraInlineMessage(
                    message: warning.message,
                    tone: NouraMessageTone.warning,
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context, {required bool stackHeader}) {
    final title = Text(
      widget.label,
      style: Theme.of(context).textTheme.titleMedium,
    );
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          key: WorkoutSetRow.duplicateButtonKey(widget.input.id),
          tooltip: 'Nhân bản hiệp',
          constraints: const BoxConstraints(
            minWidth: AppSizes.touchTarget,
            minHeight: AppSizes.touchTarget,
          ),
          onPressed: widget.enabled ? widget.onDuplicate : null,
          icon: const Icon(
            Icons.content_copy_rounded,
            semanticLabel: 'Nhân bản hiệp',
          ),
        ),
        IconButton(
          key: WorkoutSetRow.deleteButtonKey(widget.input.id),
          tooltip: 'Xóa hiệp',
          constraints: const BoxConstraints(
            minWidth: AppSizes.touchTarget,
            minHeight: AppSizes.touchTarget,
          ),
          onPressed: widget.enabled ? widget.onDelete : null,
          icon: Icon(
            Icons.delete_outline_rounded,
            semanticLabel: 'Xóa hiệp',
            color: widget.enabled ? AppColors.error : AppColors.textDisabled,
          ),
        ),
      ],
    );

    if (stackHeader) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          title,
          const SizedBox(height: AppSpacing.xxs),
          Align(alignment: Alignment.centerRight, child: actions),
        ],
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(child: title),
        const SizedBox(width: AppSpacing.xs),
        actions,
      ],
    );
  }

  Widget _buildLoadField(String? errorText) {
    return TextField(
      key: WorkoutSetRow.loadFieldKey(widget.input.id),
      controller: _loadController,
      enabled: widget.enabled,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textInputAction: TextInputAction.next,
      onChanged: widget.onLoadChanged,
      decoration: InputDecoration(
        labelText: 'Tổng tải ngoài (kg)',
        hintText: 'kg',
        errorText: errorText,
        errorMaxLines: 3,
      ),
    );
  }

  Widget _buildRepsField(String? errorText) {
    return TextField(
      key: WorkoutSetRow.repsFieldKey(widget.input.id),
      controller: _repsController,
      enabled: widget.enabled,
      keyboardType: TextInputType.number,
      textInputAction: TextInputAction.done,
      onChanged: widget.onRepsChanged,
      decoration: InputDecoration(
        labelText: 'Số lần (reps)',
        hintText: 'Số nguyên',
        errorText: errorText,
        errorMaxLines: 3,
      ),
    );
  }
}

class _SetStateToggle extends StatelessWidget {
  const _SetStateToggle({
    required this.enabled,
    required this.toggled,
    required this.icon,
    required this.label,
    required this.semanticLabel,
    required this.foregroundColor,
    required this.backgroundColor,
    required this.borderColor,
    required this.onTap,
    super.key,
  });

  final bool enabled;
  final bool toggled;
  final IconData icon;
  final String label;
  final String semanticLabel;
  final Color foregroundColor;
  final Color backgroundColor;
  final Color borderColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final effectiveForeground = enabled
        ? foregroundColor
        : AppColors.textDisabled;
    final effectiveBackground = enabled
        ? backgroundColor
        : AppColors.background;
    final effectiveBorder = enabled ? borderColor : AppColors.divider;

    return Semantics(
      button: true,
      enabled: enabled,
      toggled: toggled,
      label: semanticLabel,
      excludeSemantics: true,
      onTap: enabled ? onTap : null,
      child: Material(
        color: effectiveBackground,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.control),
          side: BorderSide(color: effectiveBorder),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onTap : null,
          focusColor: AppColors.focus.withValues(alpha: 0.14),
          hoverColor: AppColors.primary.withValues(alpha: 0.06),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: AppSizes.touchTarget,
              minHeight: AppSizes.touchTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xs,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    icon,
                    size: AppSizes.iconMedium,
                    color: effectiveForeground,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Flexible(
                    child: Text(
                      label,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: effectiveForeground,
                      ),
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

class _RepsOnlyNotice extends StatelessWidget {
  const _RepsOnlyNotice();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
        decoration: BoxDecoration(
          color: AppColors.surfaceInteractive,
          borderRadius: BorderRadius.circular(AppRadii.control),
          border: Border.all(color: AppColors.divider),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(
              Icons.info_outline_rounded,
              size: AppSizes.iconMedium,
              color: AppColors.information,
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Text(
                'Tự trọng (chỉ đếm số lần) • Khối lượng tải ngoài: N/A',
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: AppColors.textPrimary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
