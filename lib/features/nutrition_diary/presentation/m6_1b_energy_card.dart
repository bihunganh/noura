import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/vi_format.dart';
import '../../onboarding/domain/fiber_target.dart';
import '../../progress_review/domain/nutrition_adherence.dart' show DailyGoal;
import '../domain/detailed_nutrients.dart';
import '../domain/nutrition_diary_read.dart';
import 'energy_liquid.dart';
import 'energy_week.dart';
import 'nutrient_disclosure.dart';

class M61bEnergyCard extends StatefulWidget {
  const M61bEnergyCard({
    required this.day,
    required this.goal,
    required this.notice,
    this.compact = false,
    this.onDay,
    this.onEdit,
    super.key,
  });
  final NutritionDiaryDay day;
  final DailyGoal? goal;
  final String? notice;
  final bool compact;
  final VoidCallback? onEdit;
  final ValueChanged<String>? onDay;
  @override
  State<M61bEnergyCard> createState() => _EnergyState();
}

class _EnergyState extends State<M61bEnergyCard> {
  bool week = false;
  late DetailedNutrient fiber = DetailedNutrients.fiberForDay(widget.day);
  @override
  void didUpdateWidget(M61bEnergyCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.day != widget.day) {
      fiber = DetailedNutrients.fiberForDay(widget.day);
      week = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final theme = Theme.of(context).textTheme;
    final day = widget.day;
    final compact = widget.compact;
    final canCompare = !compact && widget.onDay != null;
    final count = day.groups.values.fold<int>(
      0,
      (n, items) => n + items.length,
    );
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    return Material(
      key: const Key('nutrition-summary'),
      color: c.surfacePrimary,
      borderRadius: BorderRadius.circular(22),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          compact ? 12 : 14,
          compact ? 12 : 10,
          compact ? 12 : 14,
          2,
        ),
        child: LayoutBuilder(
          builder: (context, box) {
            final wide = box.maxWidth >= 272 * scale;
            final title = Text(
              'Calo & dinh dưỡng',
              style: theme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
                fontSize: 16,
                letterSpacing: -.35,
              ),
            );
            final toggle = DecoratedBox(
              decoration: BoxDecoration(
                color: c.surfaceInteractive,
                borderRadius: BorderRadius.circular(30),
              ),
              child: Wrap(
                children: [
                  for (final isWeek in [false, true])
                    Semantics(
                      selected: week == isWeek,
                      child: TextButton(
                        key: Key(isWeek ? 'energy-week' : 'energy-day'),
                        style: TextButton.styleFrom(
                          foregroundColor: week == isWeek
                              ? c.onPrimary
                              : c.textSecondary,
                          backgroundColor: week == isWeek
                              ? c.primary
                              : Colors.transparent,
                          shape: const StadiumBorder(),
                          minimumSize: const Size(53, 48),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          padding: const EdgeInsets.symmetric(horizontal: 9),
                          textStyle: theme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        onPressed: () => setState(() => week = isWeek),
                        child: Text(isWeek ? 'Tuần' : 'Ngày'),
                      ),
                    ),
                ],
              ),
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!compact) ...[
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 4,
                    runSpacing: 6,
                    children: [title, if (canCompare) toggle],
                  ),
                  const SizedBox(height: 6),
                ],
                _EnergyView(
                  week: week && canCompare,
                  child: week && canCompare
                      ? Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: EnergyWeek(
                            selected: day.date,
                            onDay: (date) {
                              setState(() => week = false);
                              if (date != day.date) widget.onDay!(date);
                            },
                          ),
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _EnergyReadout(
                              day: day,
                              goal: widget.goal,
                              notice: widget.notice,
                              count: count,
                              compact: compact,
                              onEdit: widget.onEdit,
                            ),
                            const SizedBox(height: 10),
                            Divider(height: 1, color: c.divider),
                            const SizedBox(height: 10),
                            _Nutrients(
                              day: day,
                              goal: widget.goal,
                              fiber: fiber,
                              count: count,
                              columns:
                                  wide || (box.maxWidth >= 240 && scale <= 1.06)
                                  ? 2
                                  : 1,
                            ),
                            NutrientDisclosure(
                              key: ValueKey(day.date),
                              basis: 'Tổng đã ghi · ${viDay(day.date)}',
                              load: () => DetailedNutrients.forDay(day),
                            ),
                          ],
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _EnergyReadout extends StatelessWidget {
  const _EnergyReadout({
    required this.day,
    required this.goal,
    required this.count,
    required this.notice,
    required this.compact,
    required this.onEdit,
  });
  final NutritionDiaryDay day;
  final DailyGoal? goal;
  final String? notice;
  final int count;
  final bool compact;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final theme = Theme.of(context).textTheme;
    final total = day.totals.values['kcal']!;
    final consumed = double.parse(total.display(1));
    final display = '${viNumber(total.display(1))} kcal';
    final target = goal;
    final delta = target == null ? null : target.calories - consumed;
    final ratio = target == null ? null : consumed / target.calories;
    final over = delta != null && delta < 0;
    final met = delta == 0;
    final percent = ((ratio ?? 0) * 100).round();
    final percentText = percent == 100 && !met
        ? (over ? '>100%' : '<100%')
        : '$percent%';
    final tone = over
        ? c.metricProtein
        : met
        ? c.metricCarbohydrate
        : c.primary;
    final numeric = theme.titleMedium?.copyWith(
      fontWeight: FontWeight.w800,
      fontSize: 17,
      height: 1.18,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    Widget stat(
      IconData icon,
      Color color,
      String label,
      String value, {
      Key? key,
      bool editable = false,
    }) {
      return Row(
        children: [
          Icon(icon, size: 22, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 4,
                  children: [
                    Text(
                      label,
                      key: key,
                      style: theme.bodySmall?.copyWith(
                        color: c.textSecondary,
                        height: 1.26,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (editable)
                      Icon(Icons.edit_rounded, size: 16, color: c.primary),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: numeric?.copyWith(
                    color: key == null ? c.textPrimary : c.accentCoral,
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final info = notice;
    final absent = info != null && info.startsWith('Chưa có mục tiêu');
    final numbers = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (target != null && ratio != null && delta != null) ...[
          InkWell(
            key: const Key('edit-daily-calories'),
            onTap: onEdit,
            borderRadius: BorderRadius.circular(10),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: stat(
                Icons.bolt_rounded,
                c.metricCarbohydrate,
                'Mục tiêu',
                '${viInteger(target.calories)} kcal',
                editable: onEdit != null,
              ),
            ),
          ),
          const SizedBox(height: 10),
          if (met)
            Row(
              children: [
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 650),
                  builder: (context, t, child) => Transform.scale(
                    scale:
                        .72 +
                        .28 *
                            const Interval(
                              .52,
                              1,
                              curve: Curves.easeOutBack,
                            ).transform(t),
                    child: child,
                  ),
                  child: Icon(
                    Icons.check_circle_rounded,
                    color: tone,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('Đã đạt', style: numeric?.copyWith(color: tone)),
                ),
              ],
            )
          else
            stat(
              over
                  ? Icons.local_fire_department_rounded
                  : Icons.restaurant_rounded,
              tone,
              over ? 'Vượt mục tiêu' : 'Còn lại',
              '${viNumber(delta.abs().toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), ''))} kcal',
              key: over ? const Key('nutrition-over-target-badge') : null,
            ),
          const SizedBox(height: 9),
          Semantics(
            label: 'Đã nạp $percentText mục tiêu',
            excludeSemantics: true,
            child: Row(
              children: [
                Expanded(
                  child: _animatedBar(
                    context,
                    ratio,
                    (progress) => LinearProgressIndicator(
                      key: const Key('nutrition-energy-ring'),
                      value: progress,
                      minHeight: 7,
                      borderRadius: BorderRadius.circular(9),
                      color: tone,
                      backgroundColor: c.progressTrack,
                    ),
                  ),
                ),
                const SizedBox(width: 7),
                Flexible(
                  child: Text(
                    percentText,
                    style: theme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: tone,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ] else ...[
          stat(Icons.restaurant_rounded, c.primary, 'Đã ghi', '$count món'),
          if (info != null) ...[
            const SizedBox(height: 6),
            if (absent)
              TextButton(
                key: const Key('goal-info'),
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  alignment: Alignment.centerLeft,
                  foregroundColor: c.textSecondary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  showDragHandle: true,
                  isScrollControlled: true,
                  useSafeArea: true,
                  builder: (context) => SafeArea(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Mục tiêu calo', style: theme.titleLarge),
                          const SizedBox(height: 10),
                          Text(info, style: theme.bodyLarge),
                          const SizedBox(height: 18),
                          FilledButton(
                            onPressed: () => Navigator.pop(context),
                            child: const Text('Đã hiểu'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.info_outline_rounded, size: 21),
                    SizedBox(width: 8),
                    Expanded(child: Text('Chưa có mục tiêu')),
                  ],
                ),
              )
            else
              Text(
                info,
                style: theme.bodySmall?.copyWith(color: c.textSecondary),
              ),
          ],
        ],
      ],
    );
    return LayoutBuilder(
      builder: (context, box) {
        final stacked =
            scale > 1.23 || box.maxWidth < 235 || display.length > 13;
        final gaugeSize = stacked
            ? (box.maxWidth < 185 ? box.maxWidth : 185.0)
            : (box.maxWidth * .46).clamp(104.0, compact ? 119.0 : 158.0);
        final outside = scale > 1.5 || display.length > 13;
        final ink = outside
            ? c.textPrimary
            : over
            ? const Color(0xff490f22)
            : met
            ? const Color(0xff033527)
            : c.textPrimary;
        final caption = Text(
          'Đã nạp',
          style: theme.labelLarge?.copyWith(
            fontWeight: FontWeight.w600,
            color: ink,
            height: 1,
          ),
        );
        final amount = Text(
          display,
          key: const Key('nutrition-total-kcal'),
          textAlign: TextAlign.center,
          style: numeric?.copyWith(
            fontSize: compact ? 19 : 23,
            color: ink,
            letterSpacing: -.6,
            height: 1,
          ),
        );
        final value = Semantics(
          label: 'Đã nạp $display',
          excludeSemantics: true,
          child: outside
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [caption, const SizedBox(height: 6), amount],
                )
              : Stack(
                  fit: StackFit.expand,
                  children: [
                    Align(
                      alignment: const Alignment(0, -.54),
                      child: SizedBox(
                        width: gaugeSize * .62,
                        height: gaugeSize * .135,
                        child: FittedBox(fit: BoxFit.scaleDown, child: caption),
                      ),
                    ),
                    Center(
                      child: FittedBox(fit: BoxFit.scaleDown, child: amount),
                    ),
                  ],
                ),
        );
        final gauge = LiquidEnergyGauge(
          key: ValueKey('gauge-${day.date}'),
          size: gaugeSize,
          ratio: ratio,
          child: outside ? const SizedBox.shrink() : value,
        );
        if (stacked) {
          return Column(
            children: [
              gauge,
              if (outside) ...[const SizedBox(height: 8), value],
              const SizedBox(height: 12),
              numbers,
            ],
          );
        }
        return Row(
          children: [
            gauge,
            SizedBox(width: box.maxWidth > 300 ? 20 : 10),
            Expanded(child: numbers),
          ],
        );
      },
    );
  }
}

class _Nutrients extends StatelessWidget {
  const _Nutrients({
    required this.day,
    required this.goal,
    required this.fiber,
    required this.count,
    required this.columns,
  });
  final NutritionDiaryDay day;
  final DailyGoal? goal;
  final DetailedNutrient fiber;
  final int count, columns;
  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final theme = Theme.of(context).textTheme;
    final tight = columns == 2 && MediaQuery.sizeOf(context).width < 365;
    Widget nutrient(String id, String label, IconData icon, Color color) {
      final target = switch (id) {
        'protein' => goal?.protein,
        'carb' => goal?.carbs,
        'fat' => goal?.fat,
        'fiber' => goal == null ? null : fiberTargetGrams(goal!.calories),
        _ => null,
      };
      final amount = id == 'fiber'
          ? (count == 0 ? 0.0 : fiber.value)
          : double.parse(day.totals.values[id]!.decimal);
      final display = id == 'fiber'
          ? (count == 0
                ? '0'
                : amount == null
                ? '—'
                : fiber.display)
          : viNumber(day.totals.values[id]!.display(1));
      final value = target != null && target > 0
          ? '$display / ${viInteger(target)} g'
          : amount == null
          ? '—'
          : '$display g';
      final note = id == 'fiber' && fiber.partial
          ? '${fiber.knownCount}/$count món có số liệu'
          : null;
      return Semantics(
        excludeSemantics: true,
        label:
            '$label · ${value.replaceFirst('—', 'Chưa có dữ liệu')}${note == null ? '' : ' · $note'}',
        child: Row(
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: color.withValues(alpha: c.isDark ? 0.16 : .105),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Padding(
                padding: EdgeInsets.all(tight ? 4 : 7),
                child: Icon(icon, size: 21, color: color),
              ),
            ),
            SizedBox(width: tight ? 5 : 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: theme.bodySmall?.copyWith(
                      color: c.textSecondary,
                      fontWeight: FontWeight.w600,
                      height: 1.28,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    tight
                        ? value
                              .replaceAll(' / ', '/')
                              .replaceAll(' g', '\u00a0g')
                        : value,
                    key: Key('nutrition-total-$id'),
                    style: theme.titleSmall?.copyWith(
                      fontSize: tight ? 13 : 14,
                      fontWeight: FontWeight.w800,
                      height: 1.18,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (target != null && target > 0 && amount != null) ...[
                    const SizedBox(height: 5),
                    _animatedBar(
                      context,
                      amount / target,
                      (progress) => LinearProgressIndicator(
                        key: Key('progress-$id'),
                        value: progress,
                        color: color,
                        minHeight: 4,
                        backgroundColor: color.withValues(alpha: .16),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ],
                  if (note != null)
                    Text(
                      note,
                      style: theme.labelSmall?.copyWith(color: c.textSecondary),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final items = [
      nutrient('carb', 'Tinh bột', Icons.grass_rounded, c.metricFat),
      nutrient('protein', 'Chất đạm', Icons.egg_alt_rounded, c.metricProtein),
      nutrient('fat', 'Chất béo', Icons.water_drop_rounded, c.accentViolet),
      nutrient('fiber', 'Chất xơ', Icons.eco_rounded, c.metricCarbohydrate),
    ];
    return Column(
      children: [
        for (int i = 0; i < items.length; i += columns) ...[
          if (i != 0) const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: items[i]),
              if (columns == 2) ...[
                const SizedBox(width: 10),
                Expanded(child: items[i + 1]),
              ],
            ],
          ),
        ],
      ],
    );
  }
}

Widget _animatedBar(
  BuildContext context,
  double fraction,
  Widget Function(double value) bar,
) {
  final end = fraction.clamp(0.0, 1.0);
  if (MediaQuery.disableAnimationsOf(context) || end == 0) return bar(end);
  return RepaintBoundary(
    child: TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: end),
      duration: const Duration(milliseconds: 480),
      curve: AppMotion.standardCurve,
      builder: (_, value, _) => bar(value),
    ),
  );
}

/// Only the current view stays mounted. Leaving Week cancels its reads.
class _EnergyView extends StatelessWidget {
  const _EnergyView({required this.week, required this.child});
  final bool week;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return AnimatedSize(
      alignment: Alignment.topCenter,
      clipBehavior: Clip.hardEdge,
      duration: AppDurations.selection,
      curve: AppMotion.standardCurve,
      child: TweenAnimationBuilder<double>(
        key: ValueKey(week),
        tween: Tween(begin: 0, end: 1),
        duration: AppDurations.selection,
        curve: AppMotion.standardCurve,
        builder: (context, t, child) => Transform.translate(
          offset: Offset((week ? 8 : -8) * (1 - t), 0),
          child: child,
        ),
        child: child,
      ),
    );
  }
}
