import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/noura_empty_state.dart';
import '../../../core/widgets/noura_page.dart';
import '../../food_logging/domain/food_diary.dart';
import '../application/nutrition_diary_controller.dart';
import '../domain/nutrition_diary_read.dart';

class NutritionDiaryScreen extends ConsumerWidget {
  const NutritionDiaryScreen.today({super.key}) : showEntries = false;
  const NutritionDiaryScreen.diary({super.key}) : showEntries = true;

  final bool showEntries;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(nutritionDiaryControllerProvider);
    final controller = ref.read(nutritionDiaryControllerProvider.notifier);
    final date = DateTime.parse(view.date);
    final dateLabel =
        '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/${date.year.toString().padLeft(4, '0')}';
    return NouraPage(
      key: Key(showEntries ? 'nutrition-diary-page' : 'nutrition-today-page'),
      title: showEntries ? 'Nhật ký bữa ăn' : 'Dinh dưỡng trong ngày',
      scrollable: true,
      actions: [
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
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton.icon(
                key: const Key('nutrition-select-date'),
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
                    await controller.selectDate(diaryDate(selected));
                  }
                },
                icon: const Icon(Icons.calendar_today_outlined),
                label: Text(dateLabel),
              ),
              TextButton(
                onPressed: () => controller.selectDate(
                  diaryDate(ref.read(nutritionDiaryClockProvider)()),
                ),
                child: const Text('Hôm nay'),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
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
              message:
                  'Phần đọc dữ liệu đang chờ xác minh kết nối. '
                  'Số liệu dinh dưỡng sẽ xuất hiện khi kết nối sẵn sàng.',
              tone: NouraFeedbackTone.information,
            ),
            NutritionDiaryPhase.loading => const NouraEmptyState(
              key: Key('nutrition-loading'),
              icon: Icons.hourglass_empty_rounded,
              title: 'Đang tải nhật ký',
              message: 'Đang lấy dữ liệu cho ngày đã chọn.',
              isLoading: true,
            ),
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
        ],
      ),
    );
  }
}

class _DayContent extends StatelessWidget {
  const _DayContent({required this.day, required this.showEntries});

  final NutritionDiaryDay day;
  final bool showEntries;

  @override
  Widget build(BuildContext context) {
    final count = day.groups.values.fold(0, (sum, items) => sum + items.length);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          key: const Key('nutrition-summary'),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final single =
                    constraints.maxWidth < 290 ||
                    MediaQuery.textScalerOf(context).scale(1) > 1.35;
                final width = single
                    ? constraints.maxWidth
                    : (constraints.maxWidth - AppSpacing.md) / 2;
                const labels = {
                  'kcal': ('Năng lượng', 'kcal'),
                  'protein': ('Chất đạm', 'g'),
                  'carb': ('Tinh bột', 'g'),
                  'fat': ('Chất béo', 'g'),
                };
                return Wrap(
                  spacing: AppSpacing.md,
                  runSpacing: AppSpacing.md,
                  children: [
                    for (final nutrient in labels.entries)
                      SizedBox(
                        width: width,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(nutrient.value.$1),
                            Text(
                              '${day.totals.values[nutrient.key]!.display(1)} '
                              '${nutrient.value.$2}',
                              key: Key('nutrition-total-${nutrient.key}'),
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          count == 0
              ? 'Chưa có mục ăn trong ngày này.'
              : '$count mục ăn đã được ghi trong ngày.',
        ),
        const SizedBox(height: AppSpacing.xs),
        const Text('Tổng dinh dưỡng được cộng từ các mục đã lưu.'),
        if (!showEntries)
          TextButton.icon(
            onPressed: () => context.goNamed(AppRoutes.diaryName),
            icon: const Icon(Icons.receipt_long_outlined),
            label: const Text('Xem nhật ký bữa ăn'),
          ),
        if (showEntries)
          for (final group in day.groups.entries.where(
            (group) => group.value.isNotEmpty,
          )) ...[
            const SizedBox(height: AppSpacing.lg),
            Text(
              group.key.label,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            for (final entry in group.value)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.foodName,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        '${entry.grams.display(1)} g · '
                        '${entry.nutrition.values['kcal']!.display(1)} kcal',
                      ),
                    ],
                  ),
                ),
              ),
          ],
      ],
    );
  }
}
