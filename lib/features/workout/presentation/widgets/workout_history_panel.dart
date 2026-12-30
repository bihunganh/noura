import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/bounded_rows.dart';
import '../../../../core/widgets/noura_buttons.dart';
import '../../../../core/widgets/noura_empty_state.dart';
import '../../../../core/widgets/noura_inline_message.dart';
import '../../../../core/widgets/noura_surface.dart';
import '../../application/workout_history_controller.dart';
import '../../domain/workout.dart';
import '../../domain/workout_summary.dart';
import 'workout_exercise_title.dart';
import 'workout_numbers.dart';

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
        _ScopeBanner(
          key: scopeBannerKey,
          scope: state.scope,
          exerciseLabels: state.phase == WorkoutHistoryPhase.ready
              ? exerciseLabels
              : const {},
        ),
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
            title: 'Đang tải lịch sử',
            message: state.receivedSessions > 0
                ? 'Đã nhận ${state.receivedSessions} buổi tập. '
                      'Đang tổng hợp kết quả…'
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
          color: AppColors.of(context).background,
          borderColor: AppColors.of(context).error.withValues(alpha: 0.45),
          padding: const EdgeInsets.all(AppSpacing.md),
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              NouraInlineMessage(
                message:
                    'Thiếu dữ liệu tổng hợp cho phạm vi đã chọn. Tạm thời '
                    'chưa thể hiển thị kết quả và kỷ lục. Hãy tải lại lịch sử.',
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
        title: 'Chưa có buổi tập hoàn thành',
        message: 'Hoàn thành buổi tập để xem các hiệp và kỷ lục của bạn ở đây.',
      );
    }

    final isAllTime = state.scope.from == null && state.scope.to == null;
    final volumeDisplay = summary.externalVolumeDecimal == null
        ? 'Không áp dụng'
        : '${workoutDisplayDecimal(summary.externalVolumeDecimal!)} kg·lần';

    final records = summary.perExercise.entries.toList();
    Widget recordAt(int index) {
      final item = records[index];
      final supplied = exerciseLabels[item.key]?.trim();
      final best = item.value.best;
      final exercise = best.session.exercises
          .where((e) => e.key == item.key && e.sets.contains(best.set))
          .firstOrNull;
      return _ExercisePrCard(
        key: prCardKey(item.key),
        exerciseKey: item.key,
        exerciseSummary: item.value,
        title: supplied != null && supplied.isNotEmpty
            ? supplied
            : exercise?.displayName ?? 'Bài tập',
      );
    }

    final theme = Theme.of(context).textTheme;
    final stack = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final metrics = [
      (label: 'Buổi tập', value: '${summary.sessionCount}'),
      (label: 'Hiệp chính', value: '${summary.workingSets}'),
      (label: 'Bài tập', value: '${summary.exerciseCount}'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NouraSurface(
          key: summaryCardKey,
          padding: const EdgeInsets.fromLTRB(14, 16, 14, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (stack)
                for (final metric in metrics)
                  Wrap(
                    spacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(metric.value, style: theme.titleLarge),
                      Text(metric.label, style: theme.bodyMedium),
                    ],
                  )
              else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final metric in metrics)
                      Expanded(
                        child: Column(
                          children: [
                            Text(
                              metric.value,
                              style: theme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: AppColors.of(context).fitnessSuccess,
                              ),
                            ),
                            Text(
                              metric.label,
                              style: theme.bodySmall,
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              const SizedBox(height: 12),
              const Divider(height: 1),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                shape: const Border(),
                title: Wrap(
                  spacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('Khối lượng tạ', style: theme.bodyMedium),
                    Text(volumeDisplay, style: theme.labelLarge),
                  ],
                ),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                childrenPadding: const EdgeInsets.only(bottom: 12),
                children: [
                  Text(
                    '${summary.loadedWorkingSets} hiệp có tải ngoài • ${summary.repsOnlyWorkingSets} hiệp tự trọng',
                    style: theme.labelMedium,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Một tạ 10 kg × 10 lần = 100 kg·lần. Chỉ cộng các hiệp chính đã tập, bỏ qua hiệp khởi động và cân nặng cơ thể.',
                    style: theme.bodySmall,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Kỷ lục được tính riêng theo bài, thiết bị, bên tập và cách tính tải.',
                    style: theme.bodySmall,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Semantics(
          header: true,
          child: Text(
            isAllTime ? 'Kỷ lục cá nhân' : 'Kỷ lục trong khoảng đã chọn',
            style: theme.titleLarge,
          ),
        ),
        const SizedBox(height: 10),
        if (records.isEmpty)
          const Text('Chưa có hiệp chính để ghi nhận kỷ lục.')
        else
          NouraSurface(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                recordAt(0),
                if (records.length > 1) ...[
                  const Divider(height: 1),
                  recordAt(1),
                ],
                if (records.length > 2)
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    shape: const Border(),
                    title: Text(
                      'Thêm ${records.length - 2} kỷ lục',
                      style: theme.labelLarge,
                    ),
                    children: [
                      boundedRows(
                        context,
                        List<int>.generate(records.length - 2, (i) => i + 2),
                        recordAt,
                      ),
                    ],
                  ),
              ],
            ),
          ),
        const SizedBox(height: 20),
        Semantics(
          header: true,
          child: Text('Buổi tập đã hoàn thành', style: theme.titleLarge),
        ),
        const SizedBox(height: 10),
        if (state.sessions.isEmpty)
          const Text('Chưa có buổi tập để mở.')
        else
          boundedRows(
            context,
            state.sessions.toList(),
            (session) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _HistorySessionTile(
                key: sessionCardKey(session.id),
                session: session,
                enabled: enabled,
                onOpen: () => onOpenSession(session.id),
              ),
            ),
          ),
      ],
    );
  }
}

class _ScopeBanner extends StatelessWidget {
  const _ScopeBanner({
    required this.scope,
    required this.exerciseLabels,
    super.key,
  });
  final WorkoutHistoryScope scope;
  final Map<WorkoutExerciseKey, String> exerciseLabels;
  @override
  Widget build(BuildContext context) {
    final range = scope.from == null && scope.to == null
        ? 'Toàn bộ lịch sử'
        : 'Từ ${_formatWorkoutDate(scope.from!)} đến ${_formatWorkoutDate(scope.to!)} (bao gồm hai ngày biên)';
    final label = exerciseLabels.entries
        .where((entry) => entry.key.exerciseId == scope.exerciseId)
        .firstOrNull
        ?.value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(range, style: Theme.of(context).textTheme.titleMedium),
            Text(
              'Chỉ buổi tập đã hoàn thành',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        if (scope.exerciseId case final id?)
          if (label == null)
            const Text('Đang lọc theo bài tập')
          else if (workoutEnglishName(id, label) != null) ...[
            Text(
              'Đang lọc theo bài tập',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            WorkoutExerciseTitle(
              id,
              label,
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ] else
            Text('Đang lọc • $label'),
      ],
    );
  }
}

class _ExercisePrCard extends StatelessWidget {
  const _ExercisePrCard({
    required this.exerciseKey,
    required this.exerciseSummary,
    required this.title,
    super.key,
  });
  final WorkoutExerciseKey exerciseKey;
  final WorkoutExerciseSummary exerciseSummary;
  final String title;
  @override
  Widget build(BuildContext context) {
    final best = exerciseSummary.best;
    final load = best.set.load;
    final volume = exerciseSummary.externalVolumeHundredths;
    final value = load == null
        ? '${best.set.reps} lần'
        : '${workoutDisplayDecimal(load.decimal)} kg × ${best.set.reps} lần';
    final theme = Theme.of(context).textTheme;
    return Semantics(
      container: true,
      child: ExpansionTile(
        shape: const Border(),
        tilePadding: EdgeInsets.zero,
        leading: CircleAvatar(
          radius: 18,
          backgroundColor: AppColors.of(context).primary,
          foregroundColor: AppColors.of(context).onPrimary,
          child: Icon(Icons.emoji_events_outlined, size: 20),
        ),
        title: WorkoutExerciseTitle(
          exerciseKey.exerciseId,
          title,
          style: theme.titleMedium,
        ),
        subtitle: Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  load == null ? 'Số lần' : 'Mức tạ × số lần',
                  style: theme.labelLarge,
                ),
                Text(
                  value,
                  style: theme.labelMedium?.copyWith(
                    color: AppColors.of(context).fitnessSuccess,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            Text(_sideLabel(exerciseKey.side), style: theme.bodySmall),
          ],
        ),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        childrenPadding: const EdgeInsets.only(bottom: 12),
        children: [
          Text(
            'Đạt ngày ${_formatWorkoutDate(best.session.date)} • ${_modeLabel(exerciseKey.mode)}',
            style: theme.bodySmall,
          ),
          Text(
            '${exerciseSummary.workingSets} hiệp chính${volume == null ? '' : ' • ${workoutDisplayDecimal(workoutDecimal(volume))} kg·lần'}',
            style: theme.bodySmall,
          ),
        ],
      ),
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
    final exercises = session.exercises;
    final titles = {
      for (final exercise in exercises)
        (
          workoutEnglishName(exercise.exerciseId, exercise.displayName),
          exercise.displayName,
        ),
    };
    final names = [
      for (final (english, original) in titles)
        english == null ? original : '$english, $original',
    ].join(' · ');
    final primary = [
      for (final (english, original) in titles) english ?? original,
    ].join(' · ');
    final vietnamese = [
      for (final (english, original) in titles)
        if (english != null) original,
    ].join(' · ');
    final theme = Theme.of(context).textTheme;
    final semanticLabel =
        'Mở buổi tập đã hoàn thành ngày $dateLabel, ${exercises.length} bài tập. $names';

    return Semantics(
      container: true,
      button: true,
      enabled: enabled,
      label: semanticLabel,
      excludeSemantics: true,
      onTap: enabled ? onOpen : null,
      child: Material(
        color: enabled
            ? AppColors.of(context).surfacePrimary
            : AppColors.of(context).background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.card),
          side: BorderSide(color: AppColors.of(context).divider),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onOpen : null,
          focusColor: AppColors.of(context).focus.withValues(alpha: 0.14),
          hoverColor: AppColors.of(context).surfaceInteractive,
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
                  CircleAvatar(
                    radius: 20,
                    backgroundColor: AppColors.of(context).surfaceSelected,
                    foregroundColor: AppColors.of(context).fitnessSuccess,
                    child: Icon(Icons.check_rounded),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$dateLabel  ·  ${exercises.length} bài',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        if (primary.isNotEmpty)
                          Text(
                            primary,
                            style: theme.titleSmall,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        if (vietnamese.isNotEmpty)
                          Text(
                            vietnamese,
                            style: theme.bodySmall,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: enabled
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
  WorkoutLoadMode.externalTotal => 'Mức tạ mỗi lần',
  WorkoutLoadMode.repsOnly => 'Tự trọng — chỉ đếm số lần',
};
