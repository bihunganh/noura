import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/noura_buttons.dart';
import '../../../../core/widgets/noura_inline_message.dart';
import '../../domain/workout.dart';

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
    super.key,
  });

  final List<WorkoutIssue> warnings;
  final VoidCallback onEdit;
  final VoidCallback onConfirm;
  final bool busy;

  static const editButtonKey = Key('workout-warning-edit-button');
  static const confirmButtonKey = Key('workout-warning-confirm-button');

  @override
  Widget build(BuildContext context) {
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
          insetPadding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.lg,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: AppSizes.readableContentWidth,
              maxHeight: maxDialogHeight,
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
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: AppColors.warning.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(AppRadii.control),
                          border: Border.all(
                            color: AppColors.warning.withValues(alpha: 0.32),
                          ),
                        ),
                        child: const Icon(
                          Icons.warning_amber_rounded,
                          color: AppColors.warning,
                          size: AppSizes.iconStandard,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          'Kiểm tra giá trị bất thường trước khi lưu',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'Một số thông số vượt ngưỡng thông thường. Hãy rà soát kỹ '
                    'trước khi tiếp tục.',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  const NouraInlineMessage(
                    message:
                        'Xác nhận cảnh báo không bỏ qua lỗi nhập liệu bắt buộc; '
                        'hệ thống sẽ kiểm tra lại toàn bộ dữ liệu khi lưu.',
                    tone: NouraMessageTone.information,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  if (warnings.isEmpty)
                    const NouraInlineMessage(
                      message: 'Không có cảnh báo nào cần rà soát.',
                      tone: NouraMessageTone.warning,
                    )
                  else
                    for (var i = 0; i < warnings.length; i++) ...[
                      _WarningIssueTile(issue: warnings[i]),
                      if (i < warnings.length - 1)
                        const SizedBox(height: AppSpacing.sm),
                    ],
                  const SizedBox(height: AppSpacing.lg),
                  NouraOutlinedButton(
                    key: editButtonKey,
                    label: 'Quay lại chỉnh sửa',
                    onPressed: busy ? null : onEdit,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  NouraPrimaryButton(
                    key: confirmButtonKey,
                    label: 'Xác nhận vẫn lưu',
                    isLoading: busy,
                    onPressed: busy ? null : onConfirm,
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

class _WarningIssueTile extends StatelessWidget {
  const _WarningIssueTile({required this.issue});

  final WorkoutIssue issue;

  @override
  Widget build(BuildContext context) {
    final (scopeLabel, scopeIcon) = switch (issue.scope) {
      WorkoutIssueScope.session => ('Buổi tập', Icons.event_note_outlined),
      WorkoutIssueScope.exercise => ('Bài tập', Icons.fitness_center_rounded),
      WorkoutIssueScope.set => ('Hiệp', Icons.repeat_rounded),
    };

    return Semantics(
      container: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(AppSpacing.sm),
        decoration: BoxDecoration(
          color: AppColors.warning.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(AppRadii.control),
          border: Border.all(color: AppColors.warning.withValues(alpha: 0.30)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xxs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Icon(
                  scopeIcon,
                  size: AppSizes.iconSmall,
                  color: AppColors.warning,
                ),
                Text(
                  scopeLabel,
                  style: Theme.of(
                    context,
                  ).textTheme.labelLarge?.copyWith(color: AppColors.warning),
                ),
                Text(
                  '• Mã: ${issue.resourceId}',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              issue.message,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: AppColors.textPrimary),
            ),
          ],
        ),
      ),
    );
  }
}
