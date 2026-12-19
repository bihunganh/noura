import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/vi_format.dart';
import '../../../core/theme/app_tokens.dart';
import '../../food_logging/domain/food_diary.dart' show FoodAmount;
import '../application/daily_goal_provider.dart';
import '../application/diary_week.dart';
import 'energy_liquid.dart' show EnergyLevel;

class EnergyWeek extends ConsumerWidget {
  const EnergyWeek({super.key, required this.selected, required this.onDay});
  final String selected;
  final ValueChanged<String> onDay;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AppColors.of(context);
    final theme = Theme.of(context).textTheme;
    final goals = ref.watch(weeklyGoalReaderProvider) == null
        ? null
        : ref.watch(diaryWeekGoalProvider);
    return ref
        .watch(diaryWeekProvider)
        .when(
          skipLoadingOnRefresh: false,
          loading: () => const SizedBox(
            height: 190,
            child: Center(
              child: CircularProgressIndicator(semanticsLabel: 'Đang tải tuần'),
            ),
          ),
          error: (_, _) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 32),
            child: Column(
              children: [
                const Text('Chưa tải được cả tuần.'),
                TextButton.icon(
                  onPressed: () => ref.invalidate(diaryWeekProvider),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Thử lại'),
                ),
              ],
            ),
          ),
          data: (days) {
            final recorded = days.where((d) => d.count > 0).length;
            final week = goals?.isLoading == false
                ? goals?.asData?.value
                : null;
            final label =
                '${viDay(days.first.date).substring(0, 5)} – ${viDay(days.last.date).substring(0, 5)}';
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 12),
                Text(
                  'Đã nạp · $label',
                  style: theme.bodyMedium?.copyWith(color: c.textSecondary),
                ),
                _WeeklyEnergySummary(
                  days: days,
                  goals: goals,
                  retry: () => ref.invalidate(diaryWeekGoalProvider),
                ),
                const SizedBox(height: 16),
                for (final (index, day) in days.indexed)
                  _EnergyDay(
                    day: day,
                    weekday: index == 6 ? 'CN' : 'T${index + 2}',
                    target: week?.targets[day.date],
                    active: day.date == selected,
                    onDay: onDay,
                  ),
                const SizedBox(height: 8),
                Text(
                  'Đã ghi món trong $recorded/7 ngày',
                  textAlign: TextAlign.center,
                  style: theme.bodySmall?.copyWith(color: c.textSecondary),
                ),
              ],
            );
          },
        );
  }
}

class _WeeklyEnergySummary extends StatelessWidget {
  const _WeeklyEnergySummary({
    required this.days,
    required this.goals,
    required this.retry,
  });
  final List<WeekEnergy> days;
  final AsyncValue<WeekGoal?>? goals;
  final VoidCallback retry;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final state = goals;
    final goal = state?.isLoading == false ? state?.asData?.value : null;
    final covered =
        goal != null &&
        goal.end == days.last.date &&
        goal.start.compareTo(days.first.date) >= 0;
    final full = covered && goal.start == days.first.date;
    final amounts = days.map((day) => day.kcal).nonNulls;
    final all = amounts.isEmpty ? null : amounts.reduce((a, b) => a + b);
    final included = covered
        ? days
              .where((day) => goal.targets.containsKey(day.date))
              .map((day) => day.kcal)
              .nonNulls
        : const <FoodAmount>[];
    final sum = full
        ? all
        : included.isEmpty
        ? null
        : included.reduce((a, b) => a + b);
    final numeric = text.headlineSmall?.copyWith(
      fontWeight: FontWeight.w800,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!full)
          Text(
            '${all == null
                ? '—'
                : state == null
                ? viNumber(all.display(1))
                : _amount(all)} kcal',
            key: const Key('energy-week-total'),
            style: numeric,
          ),
        if (covered) ...[
          if (!full)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                goal.start == goal.end
                    ? 'Mục tiêu ngày ${viDay(goal.start).substring(0, 5)}'
                    : 'Mục tiêu từ ${viDay(goal.start).substring(0, 5)} đến ${viDay(goal.end).substring(0, 5)}',
                style: text.bodyMedium?.copyWith(color: c.textSecondary),
              ),
            ),
          if (sum != null)
            _GoalProgress(
              key: Key(full ? 'energy-week-total' : 'energy-period-total'),
              intake: sum,
              target: goal.calories,
            )
          else
            Text('${viInteger(goal.calories)} kcal · Chưa đến ngày bắt đầu'),
        ] else if (state != null)
          if (state.hasError)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const Key('energy-week-goal-retry'),
                onPressed: retry,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Tải lại mục tiêu tuần'),
              ),
            )
          else
            Text(
              state.isLoading
                  ? 'Đang tải mục tiêu tuần…'
                  : 'Tuần này chưa có mục tiêu.',
              style: text.bodySmall?.copyWith(color: c.textSecondary),
            ),
      ],
    );
  }
}

class _GoalProgress extends StatelessWidget {
  const _GoalProgress({super.key, required this.intake, required this.target});
  final FoodAmount intake;
  final int target;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final progress = _compare(intake, target, colors);
    final (:label, :tone, :percentLabel, fraction: _, gradient: _) = progress;
    final actual = _amount(intake, target);
    final goal = viInteger(target);
    final digits = text.titleLarge?.copyWith(
      fontWeight: FontWeight.w800,
      letterSpacing: -.4,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Semantics(
      excludeSemantics: true,
      label: 'Đã nạp $actual trên $goal kcal. $label, $percentLabel.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 4),
          Text.rich(
            key: const Key('energy-week-ratio'),
            TextSpan(
              text: '$actual kcal',
              style: digits,
              children: [
                TextSpan(
                  text: ' / $goal kcal',
                  style: digits?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          _EnergyTrack(id: 'energy-week', progress: progress, height: 13),
          const SizedBox(height: 5),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            children: [
              Text(
                label,
                style: text.labelLarge?.copyWith(
                  color: tone,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                percentLabel,
                key: const Key('energy-week-percent'),
                style: text.labelLarge?.copyWith(
                  color: tone,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

String _amount(FoodAmount intake, [int? target]) {
  final rounded = intake.display(1);
  // Show extra precision only when rounding could imply zero or an exact hit.
  final boundary = rounded == '0.0' || rounded == '$target.0';
  return viNumber(
    (boundary ? intake.decimal : rounded).replaceFirst(RegExp(r'\.?0+$'), ''),
  );
}

typedef _Progress = ({
  double fraction,
  String label,
  String percentLabel,
  Color tone,
  List<Color> gradient,
});

_Progress _compare(FoodAmount intake, int target, NouraPalette colors) {
  // Compare original fixed-point values. A rounded display must never
  // produce a success state for a small overage or shortfall.
  final limit = BigInt.from(target) * BigInt.from(10000);
  final level = intake.units == limit
      ? EnergyLevel.met
      : intake.units > limit
      ? EnergyLevel.over
      : EnergyLevel.filling;
  final ratio = intake.units.toDouble() / limit.toDouble();
  final percent = (ratio * 100).round();
  final percentLabel = percent == 100 && level != EnergyLevel.met
      ? (level == EnergyLevel.over ? '>100%' : '<100%')
      : percent == 0 && intake.units > BigInt.zero
      ? '<1%'
      : '$percent%';
  final (label, tone, gradient) = switch (level) {
    EnergyLevel.filling => (
      'Mục tiêu',
      colors.primary,
      colors.isDark
          ? const [Color(0xff679bff), Color(0xff60ccff)]
          : const [Color(0xff1557de), Color(0xff2199f9)],
    ),
    EnergyLevel.met => (
      'Đạt mục tiêu',
      colors.fitnessSuccess,
      const [Color(0xff21ad7c), Color(0xff7de2ae)],
    ),
    EnergyLevel.over => (
      'Vượt mục tiêu',
      colors.error,
      const [Color(0xffd72f54), Color(0xffff7f73)],
    ),
  };

  return (
    fraction: ratio.clamp(0.0, 1.0),
    label: label,
    percentLabel: percentLabel,
    tone: tone,
    gradient: gradient,
  );
}

class _EnergyTrack extends StatelessWidget {
  const _EnergyTrack({
    required this.id,
    required this.progress,
    required this.height,
  });
  final String id;
  final _Progress? progress;
  final double height;
  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final status = progress;
    final end = status?.fraction ?? 0.0;
    Widget fill(double fraction) => FractionallySizedBox(
      key: Key('$id-progress-fill'),
      widthFactor: fraction,
      alignment: Alignment.centerLeft,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: status!.gradient),
          borderRadius: BorderRadius.circular(10),
        ),
      ),
    );
    return Container(
      key: Key('$id-progress'),
      height: height,
      decoration: BoxDecoration(
        color: colors.progressTrack,
        borderRadius: BorderRadius.circular(10),
      ),
      child: status == null
          ? null
          : MediaQuery.disableAnimationsOf(context) || end == 0
          ? fill(end)
          : TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: end),
              duration: const Duration(milliseconds: 540),
              curve: AppMotion.standardCurve,
              builder: (_, value, _) => fill(value),
            ),
    );
  }
}

class _EnergyDay extends StatelessWidget {
  const _EnergyDay({
    required this.day,
    required this.weekday,
    required this.target,
    required this.active,
    required this.onDay,
  });
  final WeekEnergy day;
  final String weekday;
  final int? target;
  final bool active;
  final ValueChanged<String> onDay;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final theme = Theme.of(context).textTheme;
    final value = day.kcal;
    final goal = target;
    final number = value == null ? '—' : _amount(value, goal);
    final progress = value == null || goal == null || day.count == 0
        ? null
        : _compare(value, goal, c);
    final id = 'energy-day-${day.date}';
    final date = Text(
      '$weekday  ${day.date.substring(8)}',
      style: theme.labelLarge?.copyWith(
        color: active ? c.primary : c.textSecondary,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    final intake = Text(
      number,
      textAlign: TextAlign.end,
      style: theme.titleSmall?.copyWith(
        color: value == null ? c.textSecondary : c.textPrimary,
        fontWeight: FontWeight.w800,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    final track = _EnergyTrack(id: id, progress: progress, height: 10);
    final label = [
      viDay(day.date),
      value == null ? 'chưa đến' : 'đã nạp $number kcal',
      if (goal != null) 'mục tiêu ${viInteger(goal)} kcal',
      if (progress != null) progress.percentLabel,
    ].join(', ');
    return Semantics(
      selected: active,
      button: value != null,
      label: label,
      child: InkWell(
        key: ValueKey(id),
        borderRadius: BorderRadius.circular(10),
        onTap: value == null ? null : () => onDay(day.date),
        child: ExcludeSemantics(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            constraints: const BoxConstraints(minHeight: 48),
            decoration: BoxDecoration(
              color: active ? c.surfaceSelected : null,
              borderRadius: BorderRadius.circular(10),
            ),
            child: LayoutBuilder(
              builder: (context, box) {
                final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
                if (box.maxWidth < 260 * scale || number.length > 9) {
                  return Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Row(
                        children: [
                          date,
                          const SizedBox(width: 8),
                          Expanded(child: intake),
                        ],
                      ),
                      const SizedBox(height: 6),
                      track,
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(flex: 2, child: date),
                    const SizedBox(width: 6),
                    Expanded(flex: 5, child: track),
                    const SizedBox(width: 8),
                    Expanded(flex: 3, child: intake),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
