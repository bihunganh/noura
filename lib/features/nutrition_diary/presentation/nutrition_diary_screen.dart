import 'dart:async';
import 'package:flutter/material.dart';
import 'calorie_editor.dart';
import 'past_target_editor.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/vi_format.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/noura_empty_state.dart';
import '../../../core/widgets/noura_page.dart';
import '../../auth/application/auth_controller.dart';
import '../../food_logging/domain/food_diary.dart';
import '../../today/domain/day_greeting.dart';
import '../application/daily_goal_provider.dart';
import '../application/meal_labels.dart';
import '../application/nutrition_add_controller.dart';
import '../application/nutrition_diary_controller.dart';
import '../domain/nutrition_diary_read.dart';
import 'm6_1b_energy_card.dart';
import 'm6_1b_meal_section.dart';
import 'm6_1b_today_actions.dart';
import 'm6_1b_week_calendar.dart';
import 'meal_picker.dart';

class NutritionDiaryScreen extends ConsumerStatefulWidget {
  const NutritionDiaryScreen.today({super.key}) : showEntries = false;
  const NutritionDiaryScreen.diary({super.key}) : showEntries = true;

  final bool showEntries;

  @override
  ConsumerState<NutritionDiaryScreen> createState() => _DiaryScreenState();
}

class _DiaryScreenState extends ConsumerState<NutritionDiaryScreen>
    with WidgetsBindingObserver {
  Timer? _rollover;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future.microtask(_schedule);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _rollover?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _schedule();
      ref.invalidate(diaryGoalProvider);
      ref.invalidate(diaryWeekGoalProvider);
      setState(() {});
    }
  }

  void _schedule() {
    if (!mounted) return;
    _rollover?.cancel();
    final now = ref.read(nutritionDiaryCalendarProvider)();
    final next = DateTime.utc(now.year, now.month, now.day + 1);
    final civil = DateTime.utc(
      now.year,
      now.month,
      now.day,
      now.hour,
      now.minute,
      now.second,
      now.millisecond,
    );
    _rollover = Timer(
      next.difference(civil) + const Duration(milliseconds: 50),
      () {
        if (!mounted) return;
        _schedule();
        setState(() {});
      },
    );
    unawaited(
      ref.read(nutritionDiaryControllerProvider.notifier).checkDayBoundary(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final showEntries = widget.showEntries;
    final view = ref.watch(nutritionDiaryControllerProvider);
    final controller = ref.read(nutritionDiaryControllerProvider.notifier);
    final date = DateTime.parse(view.date);
    final today = ref.watch(nutritionDiaryCalendarProvider)();
    final active = view.phase != NutritionDiaryPhase.locked;
    return NouraPage(
      fitIconBarTitle: true,
      key: Key(showEntries ? 'nutrition-diary-page' : 'nutrition-today-page'),
      title: showEntries
          ? 'Nhật ký bữa ăn'
          : dayGreeting(
              localTime: ref.watch(nutritionDiaryCalendarProvider)(),
              nickname: ref.watch(
                authControllerProvider.select((a) => a.session.nickname),
              ),
            ),
      scrollable: true,
      actions: [
        if (showEntries)
          IconButton(
            key: const Key('diary-add'),
            tooltip: 'Thêm món ăn',
            icon: const Icon(Icons.add_circle_outline_rounded),
            onPressed: () => context.pushNamed(AppRoutes.addName),
          ),
        IconButton(
          tooltip: 'Tải lại',
          onPressed:
              view.phase == NutritionDiaryPhase.ready ||
                  view.phase == NutritionDiaryPhase.failed
              ? controller.reload
              : null,
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          M61bWeekCalendar(
            date: date,
            today: today,
            onSelect: (d) => controller.selectDate(diaryDate(d)),
          ),
          const SizedBox(height: 14),
          if (!showEntries && active && view.phase != NutritionDiaryPhase.ready)
            const Padding(
              padding: EdgeInsets.only(bottom: 16),
              child: M61bQuickActions(),
            ),
          switch (view.phase) {
            NutritionDiaryPhase.locked => const NouraEmptyState(
              key: Key('nutrition-session-locked'),
              icon: Icons.lock_outline_rounded,
              title: 'Nhật ký được bảo vệ',
              message: 'Đăng nhập và hoàn tất hồ sơ để xem dữ liệu của bạn.',
            ),
            NutritionDiaryPhase.unavailable => const NouraEmptyState(
              key: Key('nutrition-unavailable'),
              icon: Icons.cloud_off_outlined,
              title: 'Nhật ký chưa được kết nối',
              message: 'Hãy kiểm tra kết nối rồi mở lại nhật ký.',
              tone: NouraFeedbackTone.information,
            ),
            NutritionDiaryPhase.loading => const M61bLoadingSkeleton(),
            NutritionDiaryPhase.failed => Semantics(
              liveRegion: true,
              child: NouraEmptyState(
                key: const Key('nutrition-load-error'),
                icon: Icons.cloud_off_rounded,
                title: 'Chưa tải được nhật ký',
                message:
                    'Hãy thử lại. Số liệu chưa tải được sẽ không hiển thị.',
                tone: NouraFeedbackTone.error,
                action: OutlinedButton(
                  onPressed: controller.reload,
                  child: const Text('Thử lại'),
                ),
              ),
            ),
            NutritionDiaryPhase.ready => _DayContent(
              day: view.day!,
              showEntries: showEntries,
            ),
          },
          // Extra breathing room so bottom navigation and raised Add pill
          // never obscure the final interactive controls.
          const SizedBox(height: AppSpacing.xl),
        ],
      ),
    );
  }
}

final _dayLabels = FutureProvider.autoDispose
    .family<Set<String>, NutritionDiaryDay>(
      (ref, day) => readMealLabels(
        ref.watch(nutritionPendingStoreProvider),
        day.groups.values.expand((rows) => rows),
      ),
    );

class _DayContent extends ConsumerWidget {
  const _DayContent({required this.day, required this.showEntries});
  final NutritionDiaryDay day;
  final bool showEntries;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = day.groups.values.fold(0, (sum, items) => sum + items.length);
    final labels = count > 0
        ? ref.watch(_dayLabels(day)).asData?.value ?? const <String>{}
        : const <String>{};
    final large = MediaQuery.textScalerOf(context).scale(1) > 1.2;
    final hasReader = ref.watch(dailyGoalReaderProvider) != null;
    final state = hasReader ? ref.watch(diaryGoalProvider) : null;
    final goal = state?.asData?.value;
    final today =
        day.date == diaryDate(ref.watch(nutritionDiaryCalendarProvider)());
    final canEdit =
        today &&
        goal?.options != null &&
        ref.watch(dailyGoalWriterProvider) != null &&
        state?.isLoading == false;
    final unnamedNotice =
        showEntries &&
        day.groups.values.expand((r) => r).any((r) => !r.hasMealName(labels));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!showEntries && large)
          const Padding(
            padding: EdgeInsets.only(bottom: 16),
            child: M61bQuickActions(),
          ),
        M61bEnergyCard(
          day: day,
          goal: goal,
          onEdit: canEdit
              ? () => showCalorieEditor(context, ref, goal!, day.date)
              : null,
          compact: showEntries,
          onDay: showEntries
              ? null
              : ref.read(nutritionDiaryControllerProvider.notifier).selectDate,
          notice: state == null
              ? null
              : state.isLoading
              ? 'Đang tải mục tiêu…'
              : state.hasError
              ? 'Chưa tải được mục tiêu. Hãy thử lại.'
              : today
              ? 'Chưa có mục tiêu cho hôm nay. Hãy tải lại.'
              : 'Chưa có mục tiêu có hiệu lực cho ngày này.',
        ),
        if (showEntries) PastTargetButton(date: day.date, goal: goal),
        const SizedBox(height: AppSpacing.md),
        if (!showEntries) ...[
          if (!large) const M61bQuickActions(),
          const SizedBox(height: AppSpacing.md),
          if (count == 0)
            FilledButton.icon(
              key: const Key('today-beginner-banner'),
              onPressed: () => context.pushNamed(AppRoutes.addName),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Ghi món ăn đầu tiên'),
            ),
          if (count > 0) ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Nhật ký · $count món',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                TextButton.icon(
                  onPressed: () => context.pushNamed(AppRoutes.addName),
                  icon: const Icon(Icons.add),
                  label: const Text('Ghi món'),
                ),
              ],
            ),
            Card(
              child: Column(
                children: [
                  for (final meal in mealSections(day, labels).entries)
                    ListTile(
                      leading: CircleAvatar(
                        backgroundColor: AppColors.of(context).mint,
                        child: Icon(
                          meal.value.first.hasMealName(labels)
                              ? mealIcon(meal.value.first.slot)
                              : Icons.history_rounded,
                          color: AppColors.of(context).onAccent,
                        ),
                      ),
                      title: Text(meal.key),
                      subtitle: Text(
                        '${meal.value.length} món · ${viNumber(m61bSumMealNutrition(meal.value).values['kcal']!.display(1))} kcal',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => context.goNamed(AppRoutes.diaryName),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          M61bShortcutHub(count: count),
        ] else ...[
          if (unnamedNotice)
            Container(
              margin: const EdgeInsets.only(bottom: AppSpacing.sm),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.of(context).surfaceInteractive,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.of(context).divider),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    size: 18,
                    color: AppColors.of(context).fitnessSuccess,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      'Các nhóm được đánh số khi máy này chưa có tên bữa. Mỗi món vẫn được tính một lần.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
          if (count == 0) const M61bDiaryEmptyCard(),
          for (final group in mealSections(day, labels).entries)
            M61bMealSection(
              title: group.key,
              icon: group.value.first.hasMealName(labels)
                  ? mealIcon(group.value.first.slot)
                  : Icons.history_rounded,
              entries: group.value,
            ),
        ],
        const SizedBox(height: AppSpacing.md),
        const M61bNutritionGuide(),
      ],
    );
  }
}
