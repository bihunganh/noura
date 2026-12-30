import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/noura_buttons.dart';
import '../../../../core/widgets/noura_inline_message.dart';
import '../../application/workout_session_draft.dart';
import '../../domain/workout.dart';
import 'm6_1e_workout_controls.dart';
import 'workout_exercise_title.dart';

/// Pre-save review modal for multi-level workout warnings.
///
/// Emits [onEdit] or [onConfirm] callbacks only; the caller owns exact preview
/// binding, expiry on edit, navigation, and backend revalidation.
class WorkoutReviewWarningDialog extends StatelessWidget {
  const WorkoutReviewWarningDialog({
    required this.warnings,
    required this.onEdit,
    required this.onConfirm,
    this.busy = false,
    this.draft,
    this.historyNote,
    super.key,
  });

  final List<WorkoutIssue> warnings;
  final VoidCallback onEdit;
  final VoidCallback onConfirm;
  final bool busy;
  final String? historyNote;
  final WorkoutSessionDraft? draft;

  static const editButtonKey = Key('workout-warning-edit-button');
  static const confirmButtonKey = Key('workout-warning-confirm-button');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final viewportHeight = MediaQuery.sizeOf(context).height;
    final maxDialogHeight = viewportHeight > 0
        ? viewportHeight * 0.85
        : double.infinity;

    return PopScope(
      canPop: !busy,
      child: Semantics(
        scopesRoute: true,
        explicitChildNodes: true,
        label: 'Cảnh báo giá trị bất thường trước khi lưu',
        child: Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.sheet),
          ),
          insetPadding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm + 4,
            vertical: AppSpacing.md,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: AppSizes.readableContentWidth,
              maxHeight: maxDialogHeight,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    AppSpacing.md,
                    AppSpacing.md,
                    AppSpacing.xs + 2,
                  ),
                  child: Row(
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
                          dimension: 38,
                          child: Icon(
                            Icons.warning_amber_rounded,
                            color: AppColors.of(context).warning,
                            size: 20,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Kiểm tra giá trị bất thường',
                              style: theme.textTheme.titleMedium?.copyWith(
                                color: AppColors.of(context).textPrimary,
                                fontWeight: FontWeight.w800,
                                height: 1.22,
                              ),
                            ),
                            if (warnings.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              M61eStatusPill(
                                label: '${warnings.length} cảnh báo',
                                icon: Icons.rule_rounded,
                                foregroundColor: AppColors.of(context).warning,
                                backgroundColor: AppColors.of(
                                  context,
                                ).warning.withValues(alpha: 0.10),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: AppColors.of(context).divider),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.md,
                      AppSpacing.sm,
                      AppSpacing.md,
                      AppSpacing.sm,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (historyNote != null) ...[
                          NouraInlineMessage(
                            message: historyNote!,
                            tone: NouraMessageTone.warning,
                          ),
                          const SizedBox(height: AppSpacing.sm),
                        ],
                        if (warnings.isEmpty)
                          const NouraInlineMessage(
                            message: 'Không có cảnh báo nào cần rà soát.',
                            tone: NouraMessageTone.warning,
                          )
                        else
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: AppColors.of(context).surfaceElevated,
                              borderRadius: BorderRadius.circular(
                                AppRadii.control,
                              ),
                              border: Border.all(
                                color: AppColors.of(
                                  context,
                                ).warning.withValues(alpha: 0.30),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (var i = 0; i < warnings.length; i++) ...[
                                  if (i > 0)
                                    Divider(
                                      height: 1,
                                      color: AppColors.of(context).divider,
                                    ),
                                  _WarningIssueTile(
                                    issue: warnings[i],
                                    draft: draft,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        const SizedBox(height: AppSpacing.xs + 2),
                        Text(
                          'Vẫn kiểm tra lại và không bỏ qua lỗi nhập liệu bắt buộc.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: AppColors.of(context).textSecondary,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Divider(height: 1, color: AppColors.of(context).divider),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    AppSpacing.sm,
                    AppSpacing.md,
                    AppSpacing.sm + 4,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      NouraOutlinedButton(
                        key: editButtonKey,
                        label: 'Quay lại chỉnh sửa',
                        leadingIcon: Icons.edit_outlined,
                        onPressed: busy ? null : onEdit,
                      ),
                      const SizedBox(height: AppSpacing.xs + 2),
                      NouraPrimaryButton(
                        key: confirmButtonKey,
                        label: 'Xác nhận vẫn lưu',
                        leadingIcon: Icons.check_rounded,
                        isLoading: busy,
                        onPressed: busy ? null : onConfirm,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WarningIssueTile extends StatelessWidget {
  const _WarningIssueTile({required this.issue, required this.draft});

  final WorkoutSessionDraft? draft;
  final WorkoutIssue issue;

  ({WorkoutExerciseDraft entry, String? detail})? get _resolvedTarget {
    final snapshot = draft;
    if (snapshot == null || issue.scope == WorkoutIssueScope.session) {
      return null;
    }
    for (final entry in snapshot.exercises) {
      if (issue.scope == WorkoutIssueScope.exercise &&
          entry.exerciseId == issue.resourceId) {
        return (entry: entry, detail: null);
      }
      if (issue.scope != WorkoutIssueScope.set) continue;
      final index = entry.sets.indexWhere((s) => s.id == issue.resourceId);
      if (index >= 0) {
        final side = switch (entry.side) {
          WorkoutSide.left => 'Trái • ',
          WorkoutSide.right => 'Phải • ',
          WorkoutSide.bilateral => '',
        };
        return (entry: entry, detail: '${side}Hiệp ${index + 1}');
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (scopeLabel, scopeIcon) = switch (issue.scope) {
      WorkoutIssueScope.session => ('Buổi tập', Icons.event_note_outlined),
      WorkoutIssueScope.exercise => ('Bài tập', Icons.fitness_center_rounded),
      WorkoutIssueScope.set => ('Hiệp', Icons.repeat_rounded),
    };
    final target = _resolvedTarget;

    return Semantics(
      container: true,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.sm + 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xxs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                M61eStatusPill(
                  label: scopeLabel,
                  icon: scopeIcon,
                  foregroundColor: AppColors.of(context).warning,
                  backgroundColor: AppColors.of(
                    context,
                  ).warning.withValues(alpha: 0.10),
                ),
                if (target?.detail case final detail?)
                  Text(
                    detail,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: AppColors.of(context).textSecondary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
            if (target?.entry case final entry?) ...[
              const SizedBox(height: AppSpacing.xs - 2),
              WorkoutExerciseTitle(
                entry.exerciseId,
                entry.displayName,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: AppColors.of(context).textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.xs - 2),
            Text(
              issue.message.replaceAll('kg·rep', 'kg·lần'),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: AppColors.of(context).textPrimary,
                height: 1.4,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
