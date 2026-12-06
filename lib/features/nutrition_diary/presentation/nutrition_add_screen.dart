import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/noura_page.dart';
import '../../food_logging/domain/food_diary.dart';
import '../application/nutrition_add_controller.dart';
import '../application/nutrition_diary_controller.dart';
import '../domain/nutrition_food.dart';

class NutritionAddScreen extends ConsumerWidget {
  const NutritionAddScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(nutritionAddControllerProvider);
    final controller = ref.read(nutritionAddControllerProvider.notifier);
    return NouraPage(
      key: const Key('nutrition-add-page'),
      title: 'Thêm món ăn',
      showBackButton: true,
      scrollable: true,
      child: switch (view.phase) {
        NutritionAddPhase.locked => const Text(
          'Đăng nhập và hoàn tất hồ sơ để thêm món.',
        ),
        NutritionAddPhase.unavailable => const Text(
          'Nguồn món chưa được kết nối.',
        ),
        NutritionAddPhase.restoring => const Center(
          child: CircularProgressIndicator(),
        ),
        NutritionAddPhase.queueFailed => Column(
          children: [
            Text(
              view.message ??
                  'Không đọc/lưu được trạng thái yêu cầu. Chưa gửi yêu cầu mới; cần phục hồi trước khi ghi tiếp.',
            ),
            OutlinedButton(
              onPressed: controller.retryQueue,
              child: const Text('Kiểm tra lại'),
            ),
          ],
        ),
        NutritionAddPhase.saving => const Column(
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('Đang xác minh và lưu mục ăn…'),
          ],
        ),
        NutritionAddPhase.unknown => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Chưa xác định kết quả lưu',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Text(
              '${view.pending!.foodName ?? view.pending!.foodId}\n'
              '${view.pending!.kind == 'catalog' ? 'Catalog đã công bố' : 'Món tự nhập • chưa kiểm chứng'}\n'
              '${view.pending!.date} • ${view.pending!.grams.decimal} g • '
              '${view.pending!.mealNumber == null ? 'Ăn phụ' : 'Bữa ${view.pending!.mealNumber}'}',
            ),
            const Text(
              'Yêu cầu được giữ nguyên để tránh ghi trùng. Không tạo mục ăn mới cho đến khi xác minh xong.',
            ),
            const SizedBox(height: 12),
            FilledButton(
              key: const Key('nutrition-retry-pending'),
              onPressed: controller.retryPending,
              child: const Text('Xác minh / gửi lại cùng yêu cầu'),
            ),
          ],
        ),
        _ => _NutritionAddForm(key: ValueKey(view.generation), view: view),
      },
    );
  }
}

class _NutritionAddForm extends ConsumerStatefulWidget {
  const _NutritionAddForm({required this.view, super.key});
  final NutritionAddState view;
  @override
  ConsumerState<_NutritionAddForm> createState() => _NutritionAddFormState();
}

class _NutritionAddFormState extends ConsumerState<_NutritionAddForm> {
  final grams = TextEditingController(text: '100');
  final detailsKey = GlobalKey();
  NutritionFood? selected;
  int meal = 1;
  bool usePortion = false;
  late String date;
  @override
  void initState() {
    super.initState();
    final selectedDate = ref.read(nutritionDiaryControllerProvider).date;
    final today = ref.read(nutritionDiaryClockProvider)();
    try {
      validateDiaryDate(selectedDate, today);
      date = selectedDate;
    } catch (_) {
      date = diaryDate(today);
    }
  }

  @override
  void dispose() {
    grams.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final view = widget.view;
    final controller = ref.read(nutritionAddControllerProvider.notifier);
    final currentFood = view.foods.any((food) => identical(food, selected))
        ? selected
        : null;
    FoodNutrition? preview;
    try {
      preview = currentFood?.per100g.forGrams(FoodAmount.grams(grams.text));
    } catch (_) {
      /* Inline validation appears below. */
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (view.phase == NutritionAddPhase.saved) ...[
          const Text(
            'Đã lưu mục ăn. Today và Diary đang cập nhật.',
            key: Key('nutrition-save-success'),
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 16),
        ],
        TextField(
          key: const Key('nutrition-food-search'),
          maxLength: 120,
          decoration: const InputDecoration(
            labelText: 'Tên món ăn',
            hintText: 'Tên, tên gọi khác hoặc không dấu',
          ),
          onChanged: (value) {
            setState(() => selected = null);
            controller.changeQuery(value);
          },
          onSubmitted: (_) => controller.search(),
        ),
        FilledButton(
          key: const Key('nutrition-search-submit'),
          onPressed: view.phase == NutritionAddPhase.searching
              ? null
              : controller.search,
          child: const Text('Tìm món'),
        ),
        if (view.message != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(view.message!, key: const Key('nutrition-add-error')),
          ),
        if (view.phase == NutritionAddPhase.searching)
          const Padding(
            padding: EdgeInsets.all(16),
            child: LinearProgressIndicator(),
          ),
        if (view.foods.isEmpty && view.phase == NutritionAddPhase.results)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Text(
              'Tìm món trong nguồn được phép. Nếu chưa có kết quả, thử tên khác; app không tự tạo dữ liệu món.',
            ),
          ),
        for (final food in view.foods)
          Card(
            child: ListTile(
              selected: identical(currentFood, food),
              title: Text(food.name),
              subtitle: Text(
                '${food.kind == 'catalog' ? 'Catalog đã công bố' : 'Món tự nhập • chưa kiểm chứng'}'
                '${food.estimated ? ' • Ước lượng' : ''}\n'
                '${food.per100g.values['kcal']!.display(1)} kcal / 100 g',
              ),
              trailing: identical(currentFood, food)
                  ? const Icon(Icons.check_circle)
                  : null,
              onTap: view.phase == NutritionAddPhase.searching
                  ? null
                  : () {
                      setState(() {
                        selected = food;
                        usePortion = false;
                        grams.text = food.kind == 'catalog' ? '' : '100';
                      });
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        final detailsContext = detailsKey.currentContext;
                        if (mounted && detailsContext != null) {
                          Scrollable.ensureVisible(
                            detailsContext,
                            duration: const Duration(milliseconds: 200),
                          );
                        }
                      });
                    },
            ),
          ),
        if (view.hasMore)
          OutlinedButton(
            key: const Key('nutrition-search-more'),
            onPressed: () => controller.search(more: true),
            child: const Text('Xem thêm món'),
          ),
        if (view.offset == 500)
          const Text('Đã đến giới hạn tìm kiếm; nhập tên cụ thể hơn.'),
        if (currentFood != null) ...[
          const Divider(height: 32),
          Text(
            'Mục ăn: ${currentFood.name}',
            key: detailsKey,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (currentFood.source case final source?) ...[
            Text('Chế biến/phạm vi nguồn: ${source.preparation}'),
            Text(
              'Nguồn ${source.type}: ${source.reference}\nPhiên bản: ${source.version}',
            ),
            if (source.attribution != null) Text(source.attribution!),
            const Text(
              'Danh mục demo phát triển • nhập gram phần ăn được; chưa có khẩu phần gia dụng được duyệt.',
            ),
          ],
          OutlinedButton.icon(
            key: const Key('nutrition-log-date'),
            onPressed: () async {
              final now = ref.read(nutritionDiaryClockProvider)();
              final today = DateTime(now.year, now.month, now.day);
              final first = DateTime(today.year, today.month, today.day - 365);
              final selectedDate = DateTime.parse(date);
              final initial = selectedDate.isBefore(first)
                  ? first
                  : selectedDate.isAfter(today)
                  ? today
                  : selectedDate;
              final picked = await showDatePicker(
                context: context,
                initialDate: initial,
                firstDate: first,
                lastDate: today,
                helpText: 'Ngày đã ăn',
                cancelText: 'Hủy',
                confirmText: 'Chọn',
              );
              if (picked != null && mounted) {
                setState(() => date = diaryDate(picked));
              }
            },
            icon: const Icon(Icons.calendar_today),
            label: Text(date),
          ),
          DropdownButtonFormField<int>(
            initialValue: meal,
            decoration: const InputDecoration(labelText: 'Bữa ăn'),
            items: [
              for (var i = 1; i <= 8; i++)
                DropdownMenuItem(value: i, child: Text('Bữa $i')),
              const DropdownMenuItem(value: 0, child: Text('Ăn phụ')),
            ],
            onChanged: (value) => setState(() => meal = value ?? 1),
          ),
          if (currentFood.portionId != null)
            CheckboxListTile(
              value: usePortion,
              title: Text(
                'Dùng phần có sẵn: ${currentFood.portionLabel}'
                '${currentFood.portionEstimated ? ' (ước lượng)' : ''}',
              ),
              subtitle: Text('${currentFood.portionGrams!.display(2)} g'),
              onChanged: (value) => setState(() {
                usePortion = value ?? false;
                if (usePortion) grams.text = currentFood.portionGrams!.decimal;
              }),
            ),
          TextField(
            key: const Key('nutrition-log-grams'),
            controller: grams,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            maxLength: 10,
            decoration: InputDecoration(
              labelText: 'Lượng ăn (g)',
              helperText: 'Trên 0 đến 5000 g; dùng dấu chấm, tối đa 4 số lẻ.',
              errorText: preview == null ? 'Lượng ăn chưa hợp lệ' : null,
            ),
            onChanged: (_) => setState(() => usePortion = false),
          ),
          if (preview != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                'Xem trước: ${preview.values['kcal']!.display(1)} kcal\n'
                'Đạm ${preview.values['protein']!.display(1)} g • '
                'Carb ${preview.values['carb']!.display(1)} g • Béo ${preview.values['fat']!.display(1)} g\n'
                'Máy chủ xác minh nguồn và tính snapshot khi lưu.',
              ),
            ),
          FilledButton(
            key: const Key('nutrition-log-confirm'),
            onPressed: preview == null
                ? null
                : () => controller.save(
                    food: currentFood,
                    date: date,
                    grams: grams.text,
                    mealNumber: meal == 0 ? null : meal,
                    usePortion: usePortion,
                  ),
            child: const Text('Xác nhận lưu mục ăn'),
          ),
        ],
      ],
    );
  }
}
