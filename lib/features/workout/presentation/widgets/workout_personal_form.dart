import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../application/workout_guide.dart';
import '../../application/workout_personal.dart';
import 'm6_1e_workout_controls.dart';

class WorkoutPersonalForm extends StatefulWidget {
  const WorkoutPersonalForm({
    super.key,
    required this.create,
    this.check,
    required this.onCreated,
    required this.onCancel,
    required this.enabled,
  });

  final WorkoutPersonalCreate create;
  final WorkoutPersonalCreate? check;
  final ValueChanged<String> onCreated;
  final VoidCallback onCancel;
  final bool enabled;

  @override
  State<WorkoutPersonalForm> createState() => _WorkoutPersonalFormState();
}

class _WorkoutPersonalFormState extends State<WorkoutPersonalForm> {
  String name = '';
  String? muscle, equipment, basis, error;
  bool saving = false;
  WorkoutPersonalRequest? _unresolved;
  bool get enabled => !saving && widget.enabled && _unresolved == null;
  final rules = WorkoutPersonalRequest.loadRules;

  Future<void> _submit() async {
    if (!mounted || !enabled || muscle == null || basis == null) return;
    HapticFeedback.lightImpact();
    try {
      final input = WorkoutPersonalRequest(
        name: name,
        muscle: muscle!,
        basis: basis!,
      );
      await _resolve(input, widget.create);
    } on FormatException {
      if (mounted) setState(() => error = 'Hãy kiểm tra tên và cách ghi bài.');
    }
  }

  Future<void> _check() async {
    final pending = _unresolved;
    final check = widget.check;
    if (!mounted ||
        !widget.enabled ||
        saving ||
        pending == null ||
        check == null) {
      return;
    }
    HapticFeedback.selectionClick();
    await _resolve(pending, check);
  }

  Future<void> _resolve(
    WorkoutPersonalRequest input,
    WorkoutPersonalCreate action,
  ) async {
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final id = await action(input);
      if (mounted && widget.enabled) widget.onCreated(id);
    } catch (_) {
      if (mounted) {
        setState(() {
          _unresolved = input;
          error = widget.check == null
              ? 'Chưa xác nhận được kết quả. Hãy mở lại Bài của tôi để kiểm tra.'
              : 'Chưa xác nhận được kết quả. Bấm Kiểm tra lại để tìm bài trong thư viện. Ứng dụng sẽ không gửi lại yêu cầu tạo bài.';
        });
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final matching = rules.values
        .where((e) => e.equipment == equipment)
        .toList();
    final selected = rules[basis];
    final canSave =
        enabled && name.trim().isNotEmpty && selected != null && muscle != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.only(top: 2),
              child: Icon(
                Icons.person_outline_rounded,
                size: 18,
                color: AppColors.of(context).secondary,
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Text(
                'Tạo bài riêng cho tài khoản này. Bạn sẽ chọn bài trước khi thêm vào buổi tập.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: AppColors.of(context).textSecondary,
                  height: 1.4,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        TextField(
          key: const Key('workout-personal-name'),
          enabled: enabled,
          maxLength: 70,
          minLines: 1,
          maxLines: 2,
          textInputAction: TextInputAction.next,
          autocorrect: false,
          hintLocales: const [Locale('vi', 'VN')],
          enableIMEPersonalizedLearning: false,
          decoration: const InputDecoration(
            labelText: 'Tên bài tập',
            helperText: 'Nên ghi rõ tên bài và dụng cụ để dễ tìm lại.',
            helperMaxLines: 3,
          ),
          onChanged: (s) => setState(() => name = s),
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          'Nhóm cơ',
          style: theme.textTheme.titleMedium?.copyWith(
            color: AppColors.of(context).textPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: [
            for (final group in WorkoutPersonalRequest.groups)
              M61eSelectPill(
                label: group,
                selected: muscle == group,
                onTap: enabled ? () => setState(() => muscle = group) : null,
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          'Dụng cụ',
          style: theme.textTheme.titleMedium?.copyWith(
            color: AppColors.of(context).textPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: [
            for (final device in rules.values.map((e) => e.equipment).toSet())
              M61eSelectPill(
                label: device,
                selected: device == equipment,
                onTap: enabled
                    ? () => setState(() {
                        equipment = device;
                        final choices = rules.values.where(
                          (r) => r.equipment == device,
                        );
                        basis = choices.length == 1
                            ? choices.single.basis
                            : null;
                      })
                    : null,
              ),
          ],
        ),
        if (matching.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          Text(
            'Cách ghi',
            style: theme.textTheme.titleMedium?.copyWith(
              color: AppColors.of(context).textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            matching.every((r) => r.repsOnly)
                ? 'Chỉ đếm số lần; phân biệt một bên hay hai bên.'
                : 'Ghi kg mỗi lần nâng; phân biệt một bên hay hai bên.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: AppColors.of(context).textSecondary,
              height: 1.38,
            ),
          ),
          const SizedBox(height: AppSpacing.xs + 2),
          for (var i = 0; i < matching.length; i++) ...[
            if (i > 0) const SizedBox(height: AppSpacing.xs),
            _LoadRuleOptionButton(
              rule: matching[i],
              selected: matching[i] == selected,
              enabled: enabled,
              reduceMotion: reduceMotion,
              onPressed: enabled
                  ? () {
                      HapticFeedback.selectionClick();
                      setState(() => basis = matching[i].basis);
                    }
                  : null,
            ),
          ],
        ],
        if (error != null) ...[
          const SizedBox(height: AppSpacing.md),
          Semantics(
            liveRegion: true,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color:
                    (_unresolved != null
                            ? AppColors.of(context).warning
                            : AppColors.of(context).error)
                        .withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(AppRadii.control),
                border: Border.all(
                  color:
                      (_unresolved != null
                              ? AppColors.of(context).warning
                              : AppColors.of(context).error)
                          .withValues(alpha: 0.35),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.sm + 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_unresolved != null && widget.check != null) ...[
                      M61eStatusPill(
                        label: 'Chỉ đọc · Không tạo trùng',
                        icon: Icons.manage_search_rounded,
                        foregroundColor: AppColors.of(context).warning,
                        backgroundColor: AppColors.of(context).surfacePrimary,
                        borderColor: AppColors.of(
                          context,
                        ).warning.withValues(alpha: 0.35),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                    ],
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Icon(
                            _unresolved != null
                                ? Icons.warning_amber_rounded
                                : Icons.error_outline_rounded,
                            size: 18,
                            color: _unresolved != null
                                ? AppColors.of(context).warning
                                : AppColors.of(context).error,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Expanded(
                          child: Text(
                            error!,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: AppColors.of(context).textPrimary,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
        if (_unresolved != null && widget.check != null)
          FilledButton(
            key: const Key('workout-personal-check'),
            style: FilledButton.styleFrom(
              minimumSize: const Size(double.infinity, AppSizes.controlHeight),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
            ),
            onPressed: !saving && widget.enabled ? _check : null,
            child: _ActionButtonLabel(
              icon: Icons.refresh_rounded,
              label: saving ? 'Đang kiểm tra…' : 'Kiểm tra lại',
              loading: saving,
            ),
          )
        else
          FilledButton(
            key: const Key('workout-personal-save'),
            style: FilledButton.styleFrom(
              minimumSize: const Size(double.infinity, AppSizes.controlHeight),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
            ),
            onPressed: canSave ? _submit : null,
            child: _ActionButtonLabel(
              icon: Icons.check_rounded,
              label: saving ? 'Đang lưu…' : 'Lưu bài cá nhân',
              loading: saving,
            ),
          ),
        const SizedBox(height: AppSpacing.xs),
        TextButton(
          style: TextButton.styleFrom(
            minimumSize: const Size(double.infinity, AppSizes.touchTarget),
          ),
          onPressed: widget.enabled && !saving ? widget.onCancel : null,
          child: Text(_unresolved == null ? 'Hủy' : 'Về thư viện'),
        ),
        const SizedBox(height: AppSpacing.sm),
      ],
    );
  }
}

class _LoadRuleOptionButton extends StatelessWidget {
  const _LoadRuleOptionButton({
    required this.rule,
    required this.selected,
    required this.enabled,
    required this.reduceMotion,
    required this.onPressed,
  });

  final WorkoutGuide rule;
  final bool selected;
  final bool enabled;
  final bool reduceMotion;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final headline = rule.repsOnly ? 'Chỉ đếm số lần' : rule.loadLabel;
    final subtitle = rule.repsOnly
        ? (rule.separate ? 'Một bên (trái / phải)' : 'Hai bên cùng lúc')
        : (rule.separate
              ? 'Một bên (trái / phải) · kg mỗi lần'
              : 'Hai bên cùng lúc · kg mỗi lần');
    return Semantics(
      selected: selected,
      child: OutlinedButton(
        key: ValueKey('rule-${rule.basis}'),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(double.infinity, AppSizes.controlHeight),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm + 2,
            vertical: AppSpacing.sm,
          ),
          alignment: Alignment.centerLeft,
          backgroundColor: selected
              ? AppColors.of(context).surfaceSelected
              : AppColors.of(context).surfacePrimary,
          side: BorderSide(
            color: selected
                ? (enabled
                      ? AppColors.of(context).secondary
                      : AppColors.of(context).secondary.withValues(alpha: 0.45))
                : AppColors.of(context).divider,
            width: selected ? 1.5 : 1,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.control),
          ),
        ),
        onPressed: onPressed,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 20,
                color: selected
                    ? (enabled
                          ? AppColors.of(context).secondary
                          : AppColors.of(
                              context,
                            ).secondary.withValues(alpha: 0.5))
                    : AppColors.of(context).borderStrong,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    headline,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: enabled
                          ? AppColors.of(context).textPrimary
                          : AppColors.of(context).textSecondary,
                      fontWeight: FontWeight.w700,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppColors.of(context).textSecondary,
                      fontWeight: FontWeight.w500,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionButtonLabel extends StatelessWidget {
  const _ActionButtonLabel({
    required this.icon,
    required this.label,
    required this.loading,
  });

  final IconData icon;
  final String label;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (loading)
          SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2.2,
              color: AppColors.of(context).onPrimary,
            ),
          )
        else
          Icon(icon, size: 19),
        const SizedBox(width: AppSpacing.xs),
        Flexible(child: Text(label, textAlign: TextAlign.center)),
      ],
    );
  }
}
