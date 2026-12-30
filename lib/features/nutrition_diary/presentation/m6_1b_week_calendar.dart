import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/vi_format.dart';
import '../../food_logging/domain/food_diary.dart';

class M61bWeekCalendar extends StatelessWidget {
  const M61bWeekCalendar({
    required this.date,
    required this.today,
    required this.onSelect,
    super.key,
  });

  final DateTime date;
  final DateTime today;
  final ValueChanged<DateTime> onSelect;

  void _selectIfDifferent(DateTime target) {
    if (DateUtils.isSameDay(target, date)) return;
    HapticFeedback.selectionClick();
    onSelect(target);
  }

  @override
  Widget build(BuildContext context) {
    final isToday = DateUtils.isSameDay(date, today);
    final theme = Theme.of(context).textTheme;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final start = DateTime.utc(
      date.year,
      date.month,
      date.day - date.weekday + 1,
    );
    final big = MediaQuery.textScalerOf(context).scale(1) > 1.3;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const Key('nutrition-select-date'),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, AppSizes.touchTarget),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                  icon: const Icon(Icons.calendar_month_rounded, size: 19),
                  label: Text(
                    viDay(diaryDate(date)),
                    style: theme.labelLarge?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  onPressed: () async {
                    final selected = await showDatePicker(
                      context: context,
                      initialDate: date,
                      firstDate: DateTime(1),
                      lastDate: DateTime(9999, 12, 31),
                      helpText: 'Chọn ngày xem nhật ký',
                      cancelText: 'Hủy',
                      confirmText: 'Xem',
                    );
                    if (selected != null && context.mounted) {
                      _selectIfDifferent(selected);
                    }
                  },
                ),
              ),
            ),
            if (!isToday && !big)
              Padding(
                padding: const EdgeInsets.only(right: AppSpacing.xxs),
                child: TextButton(
                  key: const Key('nutrition-jump-today'),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, AppSizes.compactControlHeight),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                    ),
                    backgroundColor: AppColors.of(context).paleMint,
                    foregroundColor: AppColors.of(context).primary,
                    shape: const StadiumBorder(),
                  ),
                  onPressed: () => _selectIfDifferent(today),
                  child: const Text(
                    'Về hôm nay',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            if (!big)
              IconButton(
                tooltip: 'Tuần trước',
                onPressed: date.year <= 1
                    ? null
                    : () => _selectIfDifferent(
                        DateTime.utc(date.year, date.month, date.day - 7),
                      ),
                icon: const Icon(Icons.chevron_left_rounded),
              ),
            if (!big)
              IconButton(
                tooltip: 'Tuần sau',
                onPressed: date.year >= 9999
                    ? null
                    : () => _selectIfDifferent(
                        DateTime.utc(date.year, date.month, date.day + 7),
                      ),
                icon: const Icon(Icons.chevron_right_rounded),
              ),
          ],
        ),
        if (!isToday && big)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              key: const Key('nutrition-jump-today'),
              onPressed: () => _selectIfDifferent(today),
              child: const Text('Về hôm nay'),
            ),
          ),
        if (!big && date.year > 1 && date.year < 9999) ...[
          const SizedBox(height: AppSpacing.xxs),
          Container(
            padding: const EdgeInsets.all(AppSpacing.xxs),
            decoration: BoxDecoration(
              color: AppColors.of(
                context,
              ).surfacePrimary.withValues(alpha: 0.78),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.of(context).divider),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = (constraints.maxWidth / 7).clamp(
                  48.0,
                  double.infinity,
                );
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  reverse: date.weekday > 4,
                  key: ValueKey('week-${date.weekday > 4}'),
                  child: Row(
                    children: List.generate(7, (index) {
                      final day = start.add(Duration(days: index));
                      final selected = DateUtils.isSameDay(day, date);
                      final current = DateUtils.isSameDay(day, today);
                      return SizedBox(
                        width: width,
                        child: Semantics(
                          button: true,
                          selected: selected,
                          label: viDay(diaryDate(day)),
                          excludeSemantics: true,
                          onTap: () => _selectIfDifferent(day),
                          child: Material(
                            type: MaterialType.transparency,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(16),
                              splashFactory: NoSplash.splashFactory,
                              hoverColor: AppColors.of(
                                context,
                              ).surfaceInteractive,
                              onTap: () => _selectIfDifferent(day),
                              child: AnimatedContainer(
                                duration: reduceMotion
                                    ? Duration.zero
                                    : AppDurations.selection,
                                curve: AppMotion.standardCurve,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: selected
                                      ? AppColors.of(context).primary
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(16),
                                  border: current && !selected
                                      ? Border.all(
                                          color: AppColors.of(context)
                                              .fitnessSuccess
                                              .withValues(alpha: 0.35),
                                        )
                                      : null,
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      index == 6 ? 'CN' : 'T${index + 2}',
                                      style: theme.labelSmall?.copyWith(
                                        color: selected
                                            ? AppColors.of(context).onPrimary
                                            : AppColors.of(
                                                context,
                                              ).textSecondary,
                                        fontWeight: selected
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      '${day.day}',
                                      style: theme.titleMedium?.copyWith(
                                        fontWeight: FontWeight.w800,
                                        color: selected
                                            ? AppColors.of(context).onPrimary
                                            : AppColors.of(context).textPrimary,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    SizedBox.square(
                                      dimension: 5,
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: current
                                              ? AppColors.of(context).onPrimary
                                              : Colors.transparent,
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
                    }),
                  ),
                );
              },
            ),
          ),
        ],
      ],
    );
  }
}
