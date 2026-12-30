import '../../../core/theme/app_colors.dart';
import 'package:flutter/material.dart';
import '../domain/detailed_nutrients.dart';
import 'nutrient_disclosure.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/vi_format.dart';
import 'food_photo.dart';
import 'm6_1f_food_detail.dart';
import '../../../core/widgets/bounded_rows.dart';
import 'food_mass_picker.dart';
import '../../food_logging/domain/food_diary.dart';
import '../application/nutrition_add_controller.dart';
import '../application/portion_reference.dart';
import '../application/recipe_draft.dart';
import '../application/diary_food_sentence.dart' show diaryFoodAlias;
import '../domain/meal_names.dart';
import '../domain/nutrition_food.dart';
import 'food_source_details.dart';
import 'portion_picker.dart';

class RecipeComposer extends ConsumerStatefulWidget {
  const RecipeComposer({
    required this.view,
    required this.date,
    required this.meal,
    required this.timing,
    required this.onStep,
    required this.topKey,
    required this.onExit,
    super.key,
  });
  final NutritionAddState view;
  final String date;
  final int meal;
  final Widget Function() timing;
  final VoidCallback onStep, onExit;
  final GlobalKey topKey;
  @override
  ConsumerState<RecipeComposer> createState() => _RecipeComposerState();
}

String _mass(FoodAmount value) => viNumber(
  value.decimal
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), ''),
);

enum _Step { library, edit, choose, amount, serve }

class _RecipeComposerState extends ConsumerState<RecipeComposer> {
  final items = <RecipeItem>[];
  final title = TextEditingController();
  final grams = TextEditingController();
  final query = TextEditingController();
  List<SavedRecipe> library = const [];
  String? recipeId, notice;
  var step = _Step.library;
  var servings = 1, halves = 2;
  var searched = false, loading = true, working = false;
  int lookup = 0;
  int? editing;
  NutritionFood? food;
  PortionEstimate? portion;
  bool estimated = false;
  RecipeCursor? pending;
  SavedRecipe? get selected =>
      library.where((r) => r.id == recipeId).firstOrNull;
  NutritionAddController get controller =>
      ref.read(nutritionAddControllerProvider.notifier);
  bool get busy => widget.view.phase == NutritionAddPhase.searching;
  bool get locked =>
      loading || working || widget.view.phase == NutritionAddPhase.saving;
  TextTheme get theme => Theme.of(context).textTheme;

  @override
  void initState() {
    super.initState();
    _loadLibrary();
  }

  @override
  void dispose() {
    title.dispose();
    grams.dispose();
    query.dispose();
    super.dispose();
  }

  Future<void> _loadLibrary() async {
    final generation = widget.view.generation;
    try {
      final cursor = await controller.cursor(generation);
      if (!mounted) return;
      if (cursor != null) {
        final recipe = SavedRecipe.decode(cursor.id, cursor.payload);
        if (cursor.index <= 0 || cursor.index > recipe.items.length) {
          throw const FormatException();
        }
        pending = cursor;
      }
      final loaded = await controller.loadRecipes(generation);
      if (mounted) library = loaded;
    } catch (_) {
      if (mounted) notice = 'Chưa mở được thư viện trên máy.';
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  void _go(_Step next) {
    FocusScope.of(context).unfocus();
    lookup++;
    controller.changeQuery('');
    notice = null;
    query.clear();
    searched = false;
    setState(() => step = next);
    widget.onStep();
  }

  void _open(SavedRecipe? recipe, {bool edit = false}) {
    recipeId = recipe?.id;
    title.text = recipe?.name ?? '';
    servings = recipe?.servings ?? 1;
    halves = 2;
    items
      ..clear()
      ..addAll(recipe?.items ?? const <RecipeItem>[]);
    _go(edit ? _Step.edit : _Step.serve);
  }

  Future<void> _saveTemplate() async {
    if (locked || items.isEmpty) return;
    final name = title.text.trim();
    if (name.isEmpty) {
      setState(() => notice = 'Nhập tên công thức.');
      widget.onStep();
      return;
    }
    setState(() => working = true);
    try {
      final recipe = SavedRecipe(
        recipeId ?? nutritionUuid(),
        name,
        servings,
        items,
      );
      await controller.saveRecipe(widget.view.generation, recipe);
      if (!mounted) return;
      library = [recipe, ...library.where((r) => r.id != recipe.id)];
      _go(_Step.library);
      notice = 'Đã lưu vào Công thức của tôi.';
    } catch (_) {
      if (mounted) notice = 'Chưa lưu được công thức. Hãy thử lại.';
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  void _back() {
    if (locked) return;
    switch (step) {
      case _Step.library:
        widget.onExit();
      case _Step.amount:
        _go(editing == null ? _Step.choose : _Step.edit);
      case _Step.choose:
        _go(_Step.edit);
      case _Step.edit || _Step.serve:
        _go(_Step.library);
    }
  }

  void _edit(NutritionFood selected, [int? index]) {
    editing = index;
    food = selected;
    portion = null;
    estimated = index != null && items[index].estimated;
    grams.text = index == null
        ? ''
        : _mass(items[index].mass).replaceAll('.', '');
    _go(_Step.amount);
  }

  Future<void> _closeRun() async {
    final cursor = pending;
    if (cursor == null || locked) return;
    setState(() => working = true);
    try {
      await controller.discard(widget.view.generation, cursor);
      if (!mounted) return;
      pending = null;
      _go(_Step.library);
    } catch (_) {
      if (mounted) notice = 'Chưa đóng được tiến độ.';
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> _log(SavedRecipe portion) async {
    if (locked || busy) return;
    final start =
        pending ??
        (
          id: nutritionUuid(),
          payload: portion.encode(),
          day: widget.date,
          meal: widget.meal,
          index: 0,
        );
    final generation = widget.view.generation;
    FocusScope.of(context).unfocus();
    setState(() {
      working = true;
      notice = null;
    });
    try {
      await controller.addRecipePortion(
        generation,
        start,
        active: () =>
            mounted && widget.view.generation == generation && working,
        confirmed: (n) {
          pending = (
            id: start.id,
            payload: start.payload,
            day: start.day,
            meal: start.meal,
            index: n,
          );
        },
      );
      if (!mounted) return;
      if (pending?.index == portion.items.length) {
        await controller.discard(generation, pending!);
        if (!mounted) return;
        pending = null;
        _go(_Step.library);
        notice =
            'Đã thêm vào ${mealName(start.meal).toLowerCase()} · ${viDay(start.day)}.';
      } else if (pending != null) {
        notice = 'Chỉ những nguyên liệu đã xác nhận mới được ghi.';
      }
    } on FormatException {
      if (mounted) {
        notice = 'Nguyên liệu đã thay đổi. Hãy kiểm tra lại công thức.';
      }
    } catch (_) {
      if (mounted) {
        notice = pending?.index == portion.items.length
            ? 'Đã ghi đủ. Đóng tiến độ để tiếp tục.'
            : 'Chưa hoàn tất. Kiểm tra kết nối và thử lại.';
      }
    } finally {
      if (mounted) {
        setState(() => working = false);
        widget.onStep();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<void>(
      canPop: false,
      onPopInvokedWithResult: (popped, result) {
        if (!popped && mounted) _back();
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(key: widget.topKey),
          if (locked) ...[
            const LinearProgressIndicator(),
            const SizedBox(height: 14),
            Text(
              loading
                  ? 'Đang mở thư viện…'
                  : step == _Step.serve
                  ? 'Đang cập nhật bữa ăn…'
                  : 'Đang lưu công thức…',
            ),
          ] else ...[
            Text(switch (step) {
              _Step.library => 'Công thức của tôi',
              _Step.edit =>
                recipeId == null ? 'Thêm công thức' : 'Sửa công thức',
              _Step.choose => 'Thêm nguyên liệu',
              _Step.amount => 'Lượng cho cả công thức',
              _Step.serve =>
                pending == null
                    ? title.text
                    : SavedRecipe.decode(pending!.id, pending!.payload).name,
            }, style: theme.headlineSmall),
            const SizedBox(height: 12),
            if (notice case final info?)
              Semantics(
                liveRegion: true,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(info),
                ),
              ),
            if (widget.view.message case final message?) Text(message),
            ...switch (step) {
              _Step.library => _library(),
              _Step.edit => _editor(),
              _Step.choose => _choose(),
              _Step.amount => _amount(),
              _Step.serve => _serve(),
            },
            const SizedBox(height: 8),
            TextButton(
              key: const Key('recipe-back'),
              onPressed: _back,
              child: Text(switch (step) {
                _Step.library => 'Quay lại',
                _Step.edit => 'Hủy chỉnh sửa',
                _Step.serve => 'Về công thức của tôi',
                _ => 'Quay lại',
              }),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _library() => [
    if (pending != null) ...[
      FilledButton.tonalIcon(
        key: const Key('recipe-resume'),
        onPressed: () => _go(_Step.serve),
        icon: const Icon(Icons.history_rounded),
        label: const Text('Xem tiến độ ghi bữa ăn'),
      ),
      const SizedBox(height: 12),
    ],
    if (library.isEmpty && notice == null && pending == null) ...[
      const SizedBox(height: 28),
      Icon(
        Icons.menu_book_rounded,
        size: 64,
        color: AppColors.of(context).primary,
      ),
      const SizedBox(height: 12),
      Text(
        'Chưa có công thức nào',
        textAlign: TextAlign.center,
        style: theme.titleMedium,
      ),
      const SizedBox(height: 20),
    ],
    FilledButton.icon(
      key: const Key('recipe-new'),
      onPressed: () => _open(null, edit: true),
      icon: const Icon(Icons.add_rounded),
      label: const Text('Thêm công thức'),
    ),
    if (library.isNotEmpty) ...[
      const SizedBox(height: 12),
      Text('Đã lưu trên thiết bị này', style: theme.labelLarge),
      const SizedBox(height: 6),
      boundedRows(context, library, (recipe) {
        final first = recipe.items.first.food;
        final kcal = viNumber(
          recipeNutrition(
            recipe.items,
            recipe.servings,
          )!.values['kcal']!.display(1),
        );
        return Card(
          child: ListTile(
            key: Key('recipe-reuse-${recipe.id}'),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 6,
            ),
            leading: FoodPhoto(first.name, first.source?.reference, size: 44),
            title: Text(recipe.name),
            subtitle: Text('$kcal kcal/phần · ${recipe.servings} phần'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => _open(recipe, edit: pending != null),
          ),
        );
      }),
    ],
  ];
  List<Widget> _choose() {
    Future<void> search([String? name]) async {
      FocusScope.of(context).unfocus();
      if (name != null) {
        query.text = name;
        controller.changeQuery(name);
      }
      final turn = ++lookup;
      final original = query.text.trim();
      final alias = diaryFoodAlias(original);
      setState(() => searched = true);
      await controller.search();
      if (!mounted ||
          lookup != turn ||
          alias == null ||
          step != _Step.choose ||
          query.text.trim() != original) {
        return;
      }
      final live = ref.read(nutritionAddControllerProvider);
      if (live.generation == widget.view.generation &&
          live.phase == NutritionAddPhase.results &&
          live.query == original &&
          live.foods.isEmpty &&
          live.pending == null) {
        query.text = alias;
        controller.changeQuery(alias);
        await controller.search();
      }
    }

    final results = widget.view.foods;
    return [
      TextField(
        key: const Key('recipe-search'),
        controller: query,
        maxLength: 120,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          labelText: 'Tìm nguyên liệu',
          counterText: '',
          suffixIcon: IconButton.filled(
            key: const Key('recipe-search-submit'),
            tooltip: 'Tìm',
            onPressed: busy ? null : () => search(),
            icon: const Icon(Icons.search),
          ),
        ),
        onChanged: (v) {
          lookup++;
          setState(() => searched = false);
          controller.changeQuery(v);
        },
        onSubmitted: busy ? null : (_) => search(),
      ),
      const SizedBox(height: 12),
      if (!searched && query.text.isEmpty)
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final name in [
              'Cơm gạo trắng',
              'Trứng',
              'Ức gà',
              'Chuối',
              'Dầu ô liu',
            ])
              ActionChip(
                key: Key('recipe-quick-$name'),
                label: Text(name),
                onPressed: () => search(name),
              ),
          ],
        ),
      if (busy) const LinearProgressIndicator(),
      if (searched &&
          results.isEmpty &&
          widget.view.phase == NutritionAddPhase.results)
        Text(
          widget.view.hasMore
              ? 'Chưa thấy nguyên liệu ở trang này.'
              : 'Chưa tìm thấy nguyên liệu. Hãy thử tên khác.',
        ),
      boundedRows(
        context,
        results,
        (result) => Card(
          child: ListTile(
            leading: FoodPhoto(result.name, result.source?.reference, size: 44),
            title: Text(result.name),
            subtitle: Text(
              '${viNumber(result.per100g.values['kcal']!.display(1))} kcal / 100 g${result.kind == 'user' ? ' · Tự nhập' : ''}${result.estimated ? ' · Ước tính' : ''}',
            ),
            onTap: busy
                ? null
                : () {
                    final index = items.indexWhere(
                      (i) => i.food.identity == result.identity,
                    );
                    if (index >= 0) {
                      _edit(result, index);
                    } else {
                      _edit(result);
                    }
                  },
          ),
        ),
      ),
      if (widget.view.hasMore)
        OutlinedButton(
          onPressed: busy ? null : () => controller.search(more: true),
          child: const Text('Xem thêm'),
        ),
      const SizedBox(height: 16),
    ];
  }

  List<Widget> _amount() {
    final selected = food!;
    final choices = PortionReference.values
        .where((p) => p.matches(selected))
        .toList();
    FoodAmount? parse() {
      try {
        return FoodAmount.grams(grams.text.trim().replaceAll(',', '.'));
      } on FormatException {
        return null;
      }
    }

    final weight = parse();
    return [
      if (selected.kind == 'catalog') ...[
        Center(
          child: SizedBox.square(
            dimension: 136,
            child: FoodPhoto(selected.name, selected.source?.reference),
          ),
        ),
        const SizedBox(height: 8),
      ],
      Text(selected.name, style: theme.titleMedium),
      NutrientDisclosure(
        key: ObjectKey(selected),
        basis: weight == null
            ? 'Trên 100 g'
            : 'Khẩu phần · ${viNumber(weight.display(2))} g',
        load: () => DetailedNutrients.forFood(
          selected,
          weight ?? FoodAmount.grams('100'),
        ),
      ),
      if (editing != null)
        const Text('Đã có nguyên liệu này. Sửa tổng lượng dùng bên dưới.'),
      const SizedBox(height: 12),
      if (choices.isNotEmpty)
        PortionPicker(
          choices: choices,
          selected: portion,
          onSelect: (v) => setState(() {
            estimated = true;
            portion = v;
            grams.text = v.grams.replaceAll('.', ',');
          }),
        ),
      FoodMassPicker(
        fieldKey: const Key('recipe-grams'),
        controller: grams,
        onChanged: () => setState(() {
          estimated = false;
          portion = null;
        }),
      ),
      const SizedBox(height: 14),
      FilledButton(
        key: const Key('recipe-apply'),
        onPressed: weight == null
            ? null
            : () {
                final item = RecipeItem(
                  selected,
                  weight,
                  estimated: estimated || selected.estimated,
                );
                final index = editing;
                if (index == null) {
                  items.add(item);
                } else {
                  items[index] = item;
                }
                _go(_Step.edit);
              },
        child: Text(editing == null ? 'Thêm vào công thức' : 'Cập nhật lượng'),
      ),
      if (selected.source case final source?)
        FoodSourceDetails(source)
      else
        const Text('Món tự nhập · Chưa kiểm chứng'),
    ];
  }

  Widget _nutrition(List<RecipeItem> rows, int count, String basis) {
    final total = recipeNutrition(rows, count);
    final empty = FoodNutrition({
      for (final key in FoodNutrition.keys) key: '0',
    });
    return M61fNutritionCard(
      nutrition: total ?? empty,
      summary: rows.any((i) => i.estimated || i.food.kind == 'user')
          ? '$basis · Ước tính'
          : basis,
      details: total == null
          ? null
          : NutrientDisclosure(
              basis: basis,
              load: () => DetailedNutrients.forRecipe([
                for (final row in rows) (row.food, row.perServing(count)!),
              ]),
            ),
    );
  }

  Widget _counter({
    required String label,
    required String key,
    required VoidCallback? less,
    required VoidCallback? more,
  }) => Row(
    children: [
      IconButton.filledTonal(
        key: Key('$key-less'),
        tooltip: 'Giảm số phần',
        onPressed: less,
        icon: const Icon(Icons.remove_rounded),
      ),
      Expanded(
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: theme.titleMedium,
        ),
      ),
      IconButton.filledTonal(
        key: Key('$key-more'),
        tooltip: 'Tăng số phần',
        onPressed: more,
        icon: const Icon(Icons.add_rounded),
      ),
    ],
  );

  List<Widget> _editor() {
    final all = recipeNutrition(items, 1);
    final one = recipeNutrition(items, servings);
    return [
      TextField(
        key: const Key('recipe-name'),
        controller: title,
        maxLength: 100,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(
          labelText: 'Tên công thức',
          hintText: 'Ví dụ: Cơm trứng',
          counterText: '',
        ),
      ),
      const SizedBox(height: 14),
      _counter(
        label: 'Chia $servings phần',
        key: 'recipe',
        less: servings <= 1 ? null : () => setState(() => servings--),
        more: servings >= 99 ? null : () => setState(() => servings++),
      ),
      const SizedBox(height: 12),
      if (one == null && items.isNotEmpty)
        const Text('Lượng quá nhỏ. Hãy giảm số phần.')
      else
        _nutrition(items, servings, 'Dinh dưỡng mỗi phần'),
      if (servings > 1 && all != null)
        Text(
          'Cả công thức · ${viNumber(all.values['kcal']!.display(1))} kcal',
          textAlign: TextAlign.center,
        ),
      const SizedBox(height: 18),
      Text('Nguyên liệu', style: theme.titleLarge),
      if (items.isNotEmpty)
        boundedRows(context, items.indexed.toList(), (entry) {
          final (i, item) = entry;
          return Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                  child: Text(item.food.name, style: theme.titleSmall),
                ),
                Row(
                  children: [
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        '${item.estimated ? '≈ ' : ''}${_mass(item.mass)} g',
                      ),
                    ),
                    IconButton(
                      key: Key('recipe-edit-$i'),
                      tooltip: 'Sửa lượng',
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () => _edit(item.food, i),
                    ),
                    IconButton(
                      key: Key('recipe-remove-$i'),
                      tooltip: 'Bỏ nguyên liệu',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => setState(() => items.removeAt(i)),
                    ),
                  ],
                ),
              ],
            ),
          );
        }),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        key: const Key('recipe-add'),
        onPressed: () => _go(_Step.choose),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Thêm nguyên liệu'),
      ),
      const SizedBox(height: 12),
      FilledButton(
        key: const Key('recipe-save'),
        onPressed: one == null ? null : _saveTemplate,
        child: Text(recipeId == null ? 'Lưu công thức' : 'Cập nhật công thức'),
      ),
    ];
  }

  List<Widget> _serve() {
    final run = pending;
    final frozen = run != null;
    final recipe = frozen ? SavedRecipe.decode(run.id, run.payload) : selected!;
    final chosen = frozen ? recipe : recipe.portion(halves);
    final label = halves.isEven ? '${halves ~/ 2}' : '${halves ~/ 2},5';
    final slot = run?.meal ?? widget.meal;
    final complete = frozen && run.index == recipe.items.length;
    return [
      if (!frozen) ...[
        widget.timing(),
        const SizedBox(height: 12),
        _counter(
          label: '$label phần ăn',
          key: 'recipe-portion',
          less: halves <= 1 ? null : () => setState(() => halves--),
          more: halves >= recipe.servings * 2
              ? null
              : () => setState(() => halves++),
        ),
      ] else
        Text(
          '${mealName(slot)} · ${viDay(run.day)} · Đã ghi ${run.index}/${recipe.items.length}',
        ),
      const SizedBox(height: 12),
      if (chosen == null)
        const Text('Khẩu phần quá nhỏ. Hãy tăng lượng ăn.')
      else ...[
        _nutrition(chosen.items, chosen.servings, 'Khẩu phần đã chọn'),
        const SizedBox(height: 12),
        if (!complete)
          FilledButton(
            key: const Key('recipe-confirm'),
            onPressed: () => _log(chosen),
            child: Text(
              frozen
                  ? 'Thêm phần còn lại'
                  : 'Thêm vào ${mealName(slot).toLowerCase()}',
            ),
          ),
        const SizedBox(height: 8),
        ExpansionTile(
          title: Text('Nguyên liệu (${chosen.items.length})'),
          children: [
            boundedRows(context, chosen.items.indexed.toList(), (entry) {
              final (i, item) = entry;
              return ListTile(
                title: Text(item.food.name),
                subtitle: Text('${_mass(item.perServing(chosen.servings)!)} g'),
                trailing: i < (run?.index ?? 0)
                    ? const Icon(Icons.check_circle_outline)
                    : null,
              );
            }),
          ],
        ),
      ],
      if (!frozen)
        TextButton.icon(
          key: const Key('recipe-modify'),
          onPressed: () => _open(recipe, edit: true),
          icon: const Icon(Icons.edit_outlined),
          label: const Text('Sửa công thức'),
        )
      else
        TextButton(
          key: const Key('recipe-discard-rest'),
          onPressed: _closeRun,
          child: Text(complete ? 'Xong' : 'Dừng tại đây, giữ các món đã ghi'),
        ),
    ];
  }
}
