import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/noura_buttons.dart';
import '../../../../core/widgets/noura_empty_state.dart';
import '../../../../core/widgets/noura_inline_message.dart';
import '../../../../core/widgets/noura_section_header.dart';
import '../../../../core/widgets/noura_surface.dart';
import '../../application/workout_history_controller.dart';
import '../../domain/workout.dart';
import '../../domain/workout_summary.dart';

/// Read-only presentation panel for completed workout history and scoped PRs.
///
/// Renders caller-supplied [WorkoutHistoryState] and snapshot [exerciseLabels]
/// without filtering, sorting, parsing, recalculating PR/volume, or touching
/// gateways/storage.
class WorkoutHistoryPanel extends StatelessWidget {
  const WorkoutHistoryPanel({
    required this.state,
    required this.exerciseLabels,
    required this.onRetry,
    required this.onOpenSession,
    this.enabled = true,
    super.key,
  });

  final WorkoutHistoryState state;
  final Map<WorkoutExerciseKey, String> exerciseLabels;
  final VoidCallback onRetry;
  final ValueChanged<String> onOpenSession;
  final bool enabled;

  static const scopeBannerKey = Key('workout-history-scope');
  static const lockedKey = Key('workout-history-locked');
  static const unavailableKey = Key('workout-history-unavailable');
  static const loadingKey = Key('workout-history-loading');
  static const failedKey = Key('workout-history-failed');
  static const retryButtonKey = Key('workout-history-retry');
  static const missingSummaryKey = Key('workout-history-missing-summary');
  static const emptyKey = Key('workout-history-empty');
  static const summaryCardKey = Key('workout-history-summary');

  static Key prCardKey(WorkoutExerciseKey key) =>
      ValueKey<WorkoutExerciseKey>(key);

  static Key sessionCardKey(String sessionId) =>
      ValueKey('workout-history-session-$sessionId');

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ScopeBanner(key: scopeBannerKey, scope: state.scope),
        const SizedBox(height: AppSpacing.md),
        switch (state.phase) {
          WorkoutHistoryPhase.locked => NouraEmptyState(
            key: lockedKey,
            icon: Icons.lock_outline_rounded,
            title: 'Lịch sử tập luyện đang được bảo vệ',
            message:
                state.message ??
                'Đăng nhập và hoàn tất hồ sơ để xem lịch sử các buổi tập đã '
                    'hoàn thành của bạn.',
          ),
          WorkoutHistoryPhase.unavailable => NouraEmptyState(
            key: unavailableKey,
            icon: Icons.cloud_off_outlined,
            tone: NouraFeedbackTone.information,
            title: 'Lịch sử tập luyện chưa sẵn sàng',
            message: state.message ?? 'Chưa kết nối nguồn lịch sử tập luyện.',
          ),
          WorkoutHistoryPhase.loading => NouraEmptyState(
            key: loadingKey,
            icon: Icons.hourglass_empty_rounded,
            isLoading: true,
            title: 'Đang tải lịch sử buổi tập đã hoàn thành',
            message: state.receivedSessions > 0
                ? 'Đã nhận ${state.receivedSessions} buổi tập. Đang hoàn tất '
                      'tải toàn bộ dữ liệu trước khi hiển thị tổng hợp và PR.'
                : 'Đang tải dữ liệu theo phạm vi đã chọn.',
          ),
          WorkoutHistoryPhase.failed => Semantics(
            liveRegion: true,
            child: NouraEmptyState(
              key: failedKey,
              icon: Icons.cloud_off_rounded,
              tone: NouraFeedbackTone.error,
              title: 'Chưa tải được lịch sử tập luyện',
              message:
                  state.message ??
                  'Chưa tải được lịch sử đầy đủ. Hãy thử tải lại.',
              action: NouraOutlinedButton(
                key: retryButtonKey,
                label: 'Thử lại',
                onPressed: enabled ? onRetry : null,
              ),
            ),
          ),
          WorkoutHistoryPhase.ready => _buildReadyBody(context),
        },
      ],
    );
  }

  Widget _buildReadyBody(BuildContext context) {
    final summary = state.summary;
    if (summary == null) {
      return Semantics(
        key: missingSummaryKey,
        container: true,
        enabled: false,
        child: NouraSurface(
          color: AppColors.background,
          borderColor: AppColors.error.withValues(alpha: 0.45),
          padding: const EdgeInsets.all(AppSpacing.md),
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              NouraInlineMessage(
                message:
                    'Thiếu dữ liệu tổng hợp cho phạm vi đã chọn. Tạm thời '
                    'chưa thể hiển thị tổng hợp và PR. Hãy tải lại lịch sử.',
                tone: NouraMessageTone.error,
              ),
            ],
          ),
        ),
      );
    }

    if (summary.sessionCount == 0 && state.sessions.isEmpty) {
      return const NouraEmptyState(
        key: emptyKey,
        icon: Icons.fitness_center_outlined,
        title: 'Chưa có buổi tập đã hoàn thành trong phạm vi này',
        message:
            'Không có buổi tập hoàn thành nào khớp phạm vi đang chọn. Bản '
            'nháp chưa hoàn thành không được tính vào lịch sử và PR.',
      );
    }

    final isAllTime = state.scope.from == null && state.scope.to == null;
    final volumeDisplay = summary.externalVolumeDecimal == null
        ? 'N/A'
        : '${summary.externalVolumeDecimal} kg·rep';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          key: summaryCardKey,
          container: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _HistoryMetricsGrid(
                items: [
                  _HistoryMetric(
                    label: 'Buổi hoàn thành',
                    value: '${summary.sessionCount}',
                    color: AppColors.primary,
                    icon: Icons.event_available_rounded,
                  ),
                  _HistoryMetric(
                    label: 'Hiệp chính',
                    value: '${summary.workingSets}',
                    color: AppColors.fitnessSuccess,
                    icon: Icons.repeat_rounded,
                  ),
                  _HistoryMetric(
                    label: 'Khối lượng ngoài',
                    value: volumeDisplay,
                    color: AppColors.secondary,
                    icon: Icons.scale_outlined,
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              NouraInlineMessage(
                message:
                    'Độ phủ hiệp chính: ${summary.loadedWorkingSets} hiệp có '
                    'tải ngoài • ${summary.repsOnlyWorkingSets} hiệp tự trọng '
                    '(khối lượng tải ngoài: N/A). Số bài đã thực hiện: '
                    '${summary.exerciseCount}. Đơn vị kg·rep chỉ tính hiệp '
                    'chính đã thực hiện ở buổi hoàn thành (không tính khởi '
                    'động, không suy cân nặng cơ thể).',
                tone: NouraMessageTone.information,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        NouraSectionHeader(
          title: isAllTime
              ? 'Kỷ lục cá nhân (PR) — Toàn bộ lịch sử'
              : 'Kỷ lục cá nhân (PR) — Trong khoảng ngày đã chọn',
          subtitle:
              'Nhóm riêng theo mã bài, cơ sở thiết bị, bên thực hiện và chế '
              'độ tải; không ước lượng e1RM.',
        ),
        const SizedBox(height: AppSpacing.sm),
        if (summary.perExercise.isEmpty)
          const NouraInlineMessage(
            message:
                'Chưa có hiệp chính hợp lệ để ghi nhận PR trong phạm vi này.',
            tone: NouraMessageTone.information,
          )
        else
          for (final entry in summary.perExercise.entries) ...[
            _ExercisePrCard(
              key: prCardKey(entry.key),
              exerciseKey: entry.key,
              exerciseSummary: entry.value,
              suppliedLabel: exerciseLabels[entry.key],
              isAllTime: isAllTime,
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
        const SizedBox(height: AppSpacing.md),
        NouraSectionHeader(
          title: 'Buổi tập đã hoàn thành (${state.sessions.length})',
          subtitle: 'Hiển thị theo đúng thứ tự nguồn trả về.',
        ),
        const SizedBox(height: AppSpacing.sm),
        if (state.sessions.isEmpty)
          const NouraInlineMessage(
            message: 'Không có danh sách buổi tập để mở trong trạng thái này.',
            tone: NouraMessageTone.information,
          )
        else
          for (var i = 0; i < state.sessions.length; i++) ...[
            _HistorySessionTile(
              key: sessionCardKey(state.sessions[i].id),
              session: state.sessions[i],
              enabled: enabled,
              onOpen: () => onOpenSession(state.sessions[i].id),
            ),
            if (i < state.sessions.length - 1)
              const SizedBox(height: AppSpacing.sm),
          ],
      ],
    );
  }
}

class _HistoryMetric {
  const _HistoryMetric({
    required this.label,
    required this.value,
    required this.color,
    required this.icon,
  });

  final String label;
  final String value;
  final Color color;
  final IconData icon;
}

class _HistoryMetricsGrid extends StatelessWidget {
  const _HistoryMetricsGrid({required this.items});

  final List<_HistoryMetric> items;

  @override
  Widget build(BuildContext context) {
    final stack =
        MediaQuery.sizeOf(context).width < 370 ||
        MediaQuery.textScalerOf(context).scale(1) > 1.35;
    if (stack) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            _HistoryMetricBox(item: items[i], stacked: true),
            if (i < items.length - 1) const SizedBox(height: AppSpacing.xs),
          ],
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < items.length; i++) ...[
          Expanded(child: _HistoryMetricBox(item: items[i], stacked: false)),
          if (i < items.length - 1) const SizedBox(width: AppSpacing.xs),
        ],
      ],
    );
  }
}

class _HistoryMetricBox extends StatelessWidget {
  const _HistoryMetricBox({required this.item, required this.stacked});

  final _HistoryMetric item;
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final iconBox = Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: item.color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppRadii.small),
      ),
      child: Icon(item.icon, color: item.color, size: AppSizes.iconMedium),
    );

    return Semantics(
      container: true,
      label: '${item.label}: ${item.value}',
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: item.color.withValues(alpha: 0.11),
          borderRadius: BorderRadius.circular(AppRadii.card),
          border: Border.all(color: item.color.withValues(alpha: 0.28)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: stacked
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    iconBox,
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.label,
                            style: Theme.of(context).textTheme.labelMedium,
                          ),
                          const SizedBox(height: AppSpacing.xxs),
                          Text(
                            item.value,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ],
                      ),
                    ),
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    iconBox,
                    const SizedBox(height: AppSpacing.xs),
                    SizedBox(
                      width: double.infinity,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          item.label,
                          maxLines: 1,
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    SizedBox(
                      width: double.infinity,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          item.value,
                          maxLines: 1,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _ScopeBanner extends StatelessWidget {
  const _ScopeBanner({required this.scope, super.key});

  final WorkoutHistoryScope scope;

  @override
  Widget build(BuildContext context) {
    final isAllTime = scope.from == null && scope.to == null;
    final rangeLabel = isAllTime
        ? 'Toàn bộ lịch sử'
        : 'Từ ${_formatWorkoutDate(scope.from!)} đến '
              '${_formatWorkoutDate(scope.to!)} (bao gồm hai ngày biên)';

    return Semantics(
      container: true,
      child: NouraSurface(
        color: AppColors.surfaceInteractive,
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                const _ScopePill(
                  icon: Icons.verified_outlined,
                  label: 'Chỉ buổi tập đã hoàn thành',
                  color: AppColors.primary,
                ),
                _ScopePill(
                  icon: isAllTime
                      ? Icons.history_rounded
                      : Icons.date_range_rounded,
                  label: rangeLabel,
                  color: AppColors.secondary,
                ),
                if (scope.exerciseId != null)
                  _ScopePill(
                    icon: Icons.filter_alt_outlined,
                    label: 'Mã bài tập: ${scope.exerciseId}',
                    color: AppColors.fitnessSuccess,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ScopePill extends StatelessWidget {
  const _ScopePill({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xxs + 2,
      ),
      decoration: BoxDecoration(
        color: AppColors.surfacePrimary,
        borderRadius: BorderRadius.circular(AppRadii.small),
        border: Border.all(color: color.withValues(alpha: 0.28)),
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

class _ExercisePrCard extends StatelessWidget {
  const _ExercisePrCard({
    required this.exerciseKey,
    required this.exerciseSummary,
    required this.suppliedLabel,
    required this.isAllTime,
    super.key,
  });

  final WorkoutExerciseKey exerciseKey;
  final WorkoutExerciseSummary exerciseSummary;
  final String? suppliedLabel;
  final bool isAllTime;

  @override
  Widget build(BuildContext context) {
    final trimmed = suppliedLabel?.trim();
    final title = (trimmed != null && trimmed.isNotEmpty)
        ? trimmed
        : exerciseKey.exerciseId;
    final sideLabel = _sideLabel(exerciseKey.side);
    final modeLabel = _modeLabel(exerciseKey.mode);
    final best = exerciseSummary.best;
    final bestLoad = best.set.load;
    final isRepsOnly =
        exerciseKey.mode == WorkoutLoadMode.repsOnly || bestLoad == null;
    final scopeTag = isAllTime ? 'toàn bộ lịch sử' : 'trong khoảng ngày';
    final prText = isRepsOnly
        ? 'PR tự trọng ($scopeTag): ${best.set.reps} lần'
        : 'PR tải ngoài ($scopeTag): ${bestLoad.decimal} kg × '
              '${best.set.reps} lần';
    final volumeText =
        isRepsOnly || exerciseSummary.externalVolumeHundredths == null
        ? 'N/A'
        : '${workoutDecimal(exerciseSummary.externalVolumeHundredths!)} kg·rep';

    return Semantics(
      container: true,
      child: NouraSurface(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xxs,
              children: [
                _GroupingTag(label: 'ID: ${exerciseKey.exerciseId}'),
                _GroupingTag(label: 'Cơ sở: ${exerciseKey.basisId}'),
                _GroupingTag(label: sideLabel),
                _GroupingTag(label: modeLabel),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xs,
              ),
              decoration: BoxDecoration(
                color: AppColors.surfaceSelected,
                borderRadius: BorderRadius.circular(AppRadii.control),
                border: Border.all(
                  color: AppColors.fitnessSuccess.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.emoji_events_outlined,
                    size: AppSizes.iconMedium,
                    color: AppColors.fitnessSuccess,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      prText,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: AppColors.fitnessSuccess,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              '${exerciseSummary.workingSets} hiệp chính • Khối lượng ngoài: '
              '$volumeText • Đạt ngày ${_formatWorkoutDate(best.session.date)}',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ],
        ),
      ),
    );
  }
}

class _GroupingTag extends StatelessWidget {
  const _GroupingTag({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xs,
        vertical: AppSpacing.xxs,
      ),
      decoration: BoxDecoration(
        color: AppColors.surfaceInteractive,
        borderRadius: BorderRadius.circular(AppRadii.small),
        border: Border.all(color: AppColors.divider),
      ),
      child: Text(label, style: Theme.of(context).textTheme.labelSmall),
    );
  }
}

class _HistorySessionTile extends StatelessWidget {
  const _HistorySessionTile({
    required this.session,
    required this.enabled,
    required this.onOpen,
    super.key,
  });

  final WorkoutSession session;
  final bool enabled;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final dateLabel = _formatWorkoutDate(session.date);
    final semanticLabel =
        'Mở buổi tập đã hoàn thành ngày $dateLabel, mã buổi ${session.id}, '
        '${session.exercises.length} mục bài tập';

    return Semantics(
      container: true,
      button: true,
      enabled: enabled,
      label: semanticLabel,
      excludeSemantics: true,
      onTap: enabled ? onOpen : null,
      child: Material(
        color: enabled ? AppColors.surfacePrimary : AppColors.background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.card),
          side: const BorderSide(color: AppColors.divider),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onOpen : null,
          focusColor: AppColors.focus.withValues(alpha: 0.14),
          hoverColor: AppColors.surfaceInteractive,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: AppSizes.touchTarget,
              minHeight: AppSizes.touchTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Buổi tập ngày $dateLabel',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(
                                color: enabled
                                    ? AppColors.textPrimary
                                    : AppColors.textDisabled,
                              ),
                        ),
                        const SizedBox(height: AppSpacing.xxs),
                        Text(
                          'Mã buổi: ${session.id} • '
                          '${session.exercises.length} mục bài tập',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: AppSpacing.xxs),
                        Text(
                          'Đã hoàn thành • ${session.timezoneIana}',
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: enabled
                        ? AppColors.textSecondary
                        : AppColors.textDisabled,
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

String _formatWorkoutDate(WorkoutDate date) {
  final parts = date.value.split('-');
  return '${parts[2]}/${parts[1]}/${parts[0]}';
}

String _sideLabel(WorkoutSide side) => switch (side) {
  WorkoutSide.bilateral => 'Hai bên',
  WorkoutSide.left => 'Trái',
  WorkoutSide.right => 'Phải',
};

String _modeLabel(WorkoutLoadMode mode) => switch (mode) {
  WorkoutLoadMode.externalTotal => 'Tổng tải ngoài',
  WorkoutLoadMode.repsOnly => 'Tự trọng — chỉ đếm số lần',
};
