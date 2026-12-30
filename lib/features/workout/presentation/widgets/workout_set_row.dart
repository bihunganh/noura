import '../../../../core/widgets/progress_value_picker.dart';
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
    this.setNumber,
    this.tools,
    this.live = false,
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
  final int? setNumber;
  final Widget? tools;
  final bool live;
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
    final palette = AppColors.of(context);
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
        ? AppColors.of(context).error.withValues(alpha: 0.45)
        : validation.warnings.isNotEmpty
        ? AppColors.of(context).warning.withValues(alpha: 0.45)
        : AppColors.of(context).divider;

    return Semantics(
      container: true,
      child: NouraSurface(
        borderColor: borderColor,
        color: palette.surfacePrimary,
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final stackInputs =
                constraints.maxWidth < (widget.live ? 238 : 215) ||
                MediaQuery.textScalerOf(context).scale(1) > 1.35;

            final inlineDone =
                !widget.live &&
                !stackInputs &&
                constraints.maxWidth >= 260 &&
                MediaQuery.textScalerOf(context).scale(1) <= 1.15;
            final kind = _SetStateToggle(
              key: WorkoutSetRow.kindToggleKey(input.id),
              enabled: widget.enabled,
              toggled: isWarmup,
              icon: isWarmup
                  ? Icons.local_fire_department_outlined
                  : Icons.fitness_center_rounded,
              label: isWarmup ? 'Khởi động' : 'Chính',
              semanticLabel:
                  'Loại hiệp: ${isWarmup ? 'Khởi động' : 'Hiệp chính'}',
              foregroundColor: isWarmup ? palette.warning : palette.textPrimary,
              backgroundColor: isWarmup
                  ? AppColors.of(context).warning.withValues(alpha: 0.12)
                  : palette.surfaceSelected,
              borderColor: isWarmup
                  ? AppColors.of(context).warning.withValues(alpha: 0.36)
                  : Colors.transparent,
              onTap: () => widget.onKindChanged(
                isWarmup ? WorkoutSetKind.working : WorkoutSetKind.warmup,
              ),
            );
            final done = _SetStateToggle(
              key: WorkoutSetRow.performedToggleKey(input.id),
              compact: inlineDone,
              enabled: widget.enabled,
              toggled: input.performed,
              icon: input.performed
                  ? Icons.check_circle_rounded
                  : widget.live
                  ? Icons.check_rounded
                  : Icons.radio_button_unchecked_rounded,
              label: widget.live
                  ? input.performed
                        ? 'Đã xong hiệp ${widget.setNumber}'
                        : 'Xong hiệp ${widget.setNumber}'
                  : input.performed
                  ? 'Đã tập'
                  : 'Chưa tập',
              semanticLabel:
                  'Trạng thái thực hiện: ${input.performed ? 'Đã thực hiện' : 'Chưa thực hiện'}',
              foregroundColor: input.performed
                  ? palette.fitnessSuccess
                  : widget.live
                  ? palette.onPrimary
                  : palette.textSecondary,
              backgroundColor: input.performed
                  ? palette.paleMint
                  : widget.live
                  ? palette.primary
                  : palette.surfaceInteractive,
              borderColor: input.performed
                  ? palette.fitnessSuccess.withValues(alpha: 0.36)
                  : widget.live
                  ? palette.primary
                  : palette.divider,
              onTap: () => widget.onPerformedChanged(!input.performed),
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildHeader(context, kind: kind),
                const SizedBox(height: 8),
                if (isRepsOnly) ...[
                  const _RepsOnlyNotice(),
                  const SizedBox(height: 8),
                ],
                if (stackInputs) ...[
                  if (!isRepsOnly) ...[
                    _buildLoadField(loadError),
                    const SizedBox(height: 12),
                  ],
                  _buildRepsField(repsError),
                ] else
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (!isRepsOnly) ...[
                        Expanded(
                          flex: widget.live ? 4 : 6,
                          child: _buildLoadField(loadError),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Expanded(flex: 4, child: _buildRepsField(repsError)),
                      if (inlineDone) ...[const SizedBox(width: 8), done],
                    ],
                  ),
                ?widget.tools,
                if (!inlineDone) ...[const SizedBox(height: 8), done],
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

  Widget _buildHeader(BuildContext context, {required Widget kind}) {
    final theme = Theme.of(context).textTheme;
    final title = Text(
      widget.label,
      style: widget.live ? theme.titleSmall : theme.titleMedium,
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
            color: widget.enabled
                ? AppColors.of(context).error
                : AppColors.of(context).textDisabled,
          ),
        ),
      ],
    );

    return Wrap(
      spacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      alignment: WrapAlignment.spaceBetween,
      children: [title, kind, actions],
    );
  }

  Future<void> _choose(bool reps) async {
    final original = widget.input;
    final controller = reps ? _repsController : _loadController;
    final prior = controller.text;
    final result = await pickBodyValue(
      context,
      label: reps ? 'Số lần · Reps' : 'Kg mỗi lần',
      unit: reps ? 'reps' : 'kg',
      value: prior,
      seedHundredths: 1000,
      minHundredths: reps ? 100 : 1,
      maxHundredths: 100000,
      integer: reps,
      choices: reps ? const [6, 8, 10, 12, 15] : const [5, 10, 15, 20, 25],
    );
    if (!mounted ||
        result == null ||
        !widget.enabled ||
        original.id != widget.input.id ||
        original.mode != widget.input.mode ||
        prior != controller.text) {
      return;
    }
    _syncController(controller, result);
    (reps ? widget.onRepsChanged : widget.onLoadChanged)(result);
  }

  Widget _buildLoadField(String? errorText) {
    return TextField(
      key: WorkoutSetRow.loadFieldKey(widget.input.id),
      controller: _loadController,
      style: widget.live
          ? Theme.of(context).textTheme.headlineMedium?.copyWith(
              color: widget.enabled
                  ? AppColors.of(context).kg
                  : AppColors.of(context).textDisabled,
              fontWeight: FontWeight.w800,
              fontSize: 32,
            )
          : null,
      enabled: widget.enabled,
      keyboardType: TextInputType.none,
      showCursor: false,
      onTap: () => _choose(false),
      textInputAction: TextInputAction.next,
      onChanged: widget.onLoadChanged,
      decoration: InputDecoration(
        labelText: 'Kg mỗi lần',
        floatingLabelBehavior: FloatingLabelBehavior.always,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 10,
          vertical: 15,
        ),
        hintText: 'Chọn',
        hintStyle: widget.live ? Theme.of(context).textTheme.bodyMedium : null,
        floatingLabelStyle: widget.live
            ? Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)
            : null,
        errorText: errorText,
        errorMaxLines: 6,
      ),
    );
  }

  Widget _buildRepsField(String? errorText) {
    return TextField(
      key: WorkoutSetRow.repsFieldKey(widget.input.id),
      controller: _repsController,
      style: widget.live
          ? Theme.of(context).textTheme.headlineMedium?.copyWith(
              color: widget.enabled
                  ? AppColors.of(context).reps
                  : AppColors.of(context).textDisabled,
              fontWeight: FontWeight.w800,
              fontSize: 32,
            )
          : null,
      enabled: widget.enabled,
      keyboardType: TextInputType.none,
      showCursor: false,
      onTap: () => _choose(true),
      textInputAction: TextInputAction.done,
      onChanged: widget.onRepsChanged,
      decoration: InputDecoration(
        label: const FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [Text('Số lần'), Text(' · '), Text('Reps')],
          ),
        ),
        floatingLabelBehavior: FloatingLabelBehavior.always,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 10,
          vertical: 15,
        ),
        hintText: 'Chọn',
        hintStyle: widget.live ? Theme.of(context).textTheme.bodyMedium : null,
        floatingLabelStyle: widget.live
            ? Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)
            : null,
        errorText: errorText,
        errorMaxLines: 6,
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
    this.compact = false,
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
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final effectiveForeground = enabled
        ? foregroundColor
        : AppColors.of(context).textDisabled;
    final effectiveBackground = enabled
        ? backgroundColor
        : AppColors.of(context).background;
    final effectiveBorder = enabled
        ? borderColor
        : AppColors.of(context).divider;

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
          focusColor: AppColors.of(context).focus.withValues(alpha: 0.14),
          hoverColor: AppColors.of(context).primary.withValues(alpha: 0.06),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: AppSizes.touchTarget,
              minHeight: AppSizes.touchTarget,
            ),
            child: compact
                ? SizedBox(
                    width: 64,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(icon, size: 20, color: effectiveForeground),
                          Text(
                            label,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  color: effectiveForeground,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ],
                      ),
                    ),
                  )
                : Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: AppSpacing.xs,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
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
                            style: Theme.of(context).textTheme.labelLarge
                                ?.copyWith(color: effectiveForeground),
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
  Widget build(BuildContext context) => Text(
    'Kg mỗi lần • Không áp dụng',
    style: Theme.of(context).textTheme.bodySmall,
  );
}
