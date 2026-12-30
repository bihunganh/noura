import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform;
import 'package:flutter/material.dart';
import '../domain/detailed_nutrients.dart';
import '../domain/catalog_thumbnails.dart';
import 'nutrient_disclosure.dart';
import 'package:flutter/services.dart';
import '../../food_logging/presentation/barcode_lookup.dart';
import '../../food_logging/presentation/private_food_editor.dart';
import '../../auth/application/auth_controller.dart';
import '../../food_logging/domain/private_food.dart';
import '../../food_logging/presentation/private_food_actions.dart';
import '../../food_logging/data/private_food_gateway.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/noura_page.dart';
import '../../../core/vi_format.dart';
import '../../assistant/domain/assistant_action.dart';
import '../../assistant/application/review_assistant.dart' show foldVietnamese;
import '../../food_logging/domain/food_diary.dart';
import '../application/diary_food_sentence.dart';
import '../application/nutrition_add_controller.dart';
import '../application/nutrition_diary_controller.dart';
import '../domain/nutrition_food.dart';
import 'diary_food_draft_editor.dart';
import '../domain/meal_names.dart';
import 'm6_1f_food_detail.dart';
import 'portion_picker.dart';
import 'recipe_composer.dart';
import '../../../core/widgets/bounded_rows.dart';
import '../application/portion_reference.dart';
import 'food_photo.dart';
import '../../food_logging/presentation/retail_photo.dart';
import 'gram_ruler.dart';

enum FoodEntry { search, assistant, barcode, recipe, owned, recent, favorites }

class NutritionAddScreen extends ConsumerWidget {
  const NutritionAddScreen({super.key, this.entry = FoodEntry.search});
  final FoodEntry entry;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(nutritionAddControllerProvider);
    final controller = ref.read(nutritionAddControllerProvider.notifier);
    final body = switch (view.phase) {
      NutritionAddPhase.locked => const Text(
        'Đăng nhập và hoàn tất hồ sơ để thêm món.',
      ),
      NutritionAddPhase.unavailable => const Text(
        'Chưa kết nối được với danh sách món ăn.',
      ),
      NutritionAddPhase.restoring => const Center(
        child: CircularProgressIndicator(),
      ),
      NutritionAddPhase.queueFailed => Column(
        children: [
          Text(
            view.message ??
                'Chưa kiểm tra được lần lưu trước. Hãy thử lại trước khi thêm món mới.',
          ),
          OutlinedButton(
            onPressed: controller.retryQueue,
            child: const Text('Kiểm tra lại'),
          ),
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
            '${view.pending!.foodName ?? 'Món ăn đang chờ'}\n'
            '${view.pending!.kind == 'catalog' ? 'Danh mục đã duyệt' : 'Món tự nhập • chưa kiểm chứng'}\n'
            '${viDay(view.pending!.date)} • ${viNumber(view.pending!.grams.decimal.replaceFirst(RegExp(r'\.?0+$'), ''))} g • '
            '${storedMealName(view.pending!.mealNumber, named: view.pending!.namedMeal)}',
          ),
          const Text('Hãy kiểm tra lần lưu trước để tránh ghi trùng.'),
          const SizedBox(height: 12),
          if (view.pending!.assistant) ...[
            const Text(
              'Món này đang chờ Trợ lý xác nhận. Đừng nhập lại bằng tay.',
            ),
            if (view.message != null) Text(view.message!),
            if (ref.watch(diaryRecoveryProvider) != null) ...[
              OutlinedButton(
                onPressed: () => controller.checkAssistant(view.pending!),
                child: const Text('Kiểm tra kết quả lưu'),
              ),
              if (view.canCloseExpired)
                OutlinedButton(
                  onPressed: () => controller.checkAssistant(
                    view.pending!,
                    closeExpired: true,
                  ),
                  child: const Text('Đóng yêu cầu đã hết hạn'),
                ),
            ] else
              const Text('Chưa thể kiểm tra. Yêu cầu vẫn được giữ trên máy.'),
          ] else
            FilledButton(
              key: const Key('nutrition-retry-pending'),
              onPressed: controller.retryPending,
              child: const Text('Kiểm tra và thử lại lần lưu này'),
            ),
        ],
      ),
      _ => null,
    };
    if (body == null) {
      return _NutritionAddForm(
        key: ValueKey(view.generation),
        view: view,
        entry: entry,
      );
    }
    return _page(body);
  }
}

Widget _page(Widget body, {Widget? footer, String title = 'Thêm món ăn'}) =>
    NouraPage(
      key: const Key('nutrition-add-page'),
      title: title,
      showBackButton: true,
      scrollable: true,
      bottomNavigationBar: footer,
      child: body,
    );

class _NutritionAddForm extends ConsumerStatefulWidget {
  const _NutritionAddForm({required this.view, required this.entry, super.key});
  final FoodEntry entry;
  final NutritionAddState view;
  @override
  ConsumerState<_NutritionAddForm> createState() => _NutritionAddFormState();
}

class _NutritionAddFormState extends ConsumerState<_NutritionAddForm> {
  final grams = TextEditingController();
  final sentence = TextEditingController();
  late final TextEditingController query;
  _FoodTab tab = _FoodTab.foods;
  final shelfFilter = TextEditingController();
  List<ShelfItem> shelf = const [];
  int _shelfVersion = 0;
  bool savingFavorite = false;
  String? favoriteError;
  Future<void> _readShelf() async {
    final version = ++_shelfVersion;
    try {
      final rows = await ref
          .read(nutritionAddControllerProvider.notifier)
          .shelf(widget.view.generation);
      if (mounted && version == _shelfVersion) setState(() => shelf = rows);
    } catch (_) {
      if (mounted && version == _shelfVersion) {
        setState(() => favoriteError = 'Chưa mở được món yêu thích trên máy.');
      }
    }
  }

  bool _favorite(NutritionFood food) =>
      shelf.any((row) => row.identity == food.identity && row.favorite);

  Future<void> _toggleFavorite(NutritionFood food) async {
    if (savingFavorite) return;
    setState(() {
      savingFavorite = true;
      favoriteError = null;
    });
    try {
      await ref
          .read(nutritionAddControllerProvider.notifier)
          .favorite(widget.view.generation, food, !_favorite(food));
      if (mounted) await _readShelf();
    } catch (_) {
      if (mounted) {
        setState(() => favoriteError = 'Chưa lưu được thay đổi trên máy.');
      }
    } finally {
      if (mounted) setState(() => savingFavorite = false);
    }
  }

  String? openingIdentity;
  String? shelfError;
  int shelfRequest = 0;

  void _cancelLookup() {
    shelfRequest++;
    openingIdentity = null;
    shelfError = null;
  }

  Future<void> _openShelf(ShelfItem item) async {
    if (openingIdentity != null || !canLookup || selected != null) return;
    FocusScope.of(context).unfocus();
    final request = ++shelfRequest;
    final origin = tab;
    bool current() =>
        mounted &&
        request == shelfRequest &&
        tab == origin &&
        !composing &&
        !recipe &&
        barcode == null &&
        !mine &&
        selected == null &&
        canLookup;
    setState(() {
      openingIdentity = item.identity;
      shelfError = null;
    });
    try {
      final food = await ref
          .read(nutritionAddControllerProvider.notifier)
          .resolveShelfFood(
            widget.view.generation,
            item,
            stillSelected: current,
          );
      if (!current()) return;
      if (food == null) {
        setState(
          () => shelfError =
              'Món này không còn trong danh sách hiện tại. Hãy kiểm tra lại tên món.',
        );
        return;
      }
      _selectFood(food);
    } catch (_) {
      if (current()) {
        setState(
          () => shelfError =
              'Chưa tải được thông tin món. Chạm vào món để thử lại.',
        );
      }
    } finally {
      if (mounted && request == shelfRequest) {
        setState(() => openingIdentity = null);
      }
    }
  }

  void _changeFood() {
    FocusScope.of(context).unfocus();
    ref
        .read(nutritionAddControllerProvider.notifier)
        .closeShelfFood(widget.view.generation);
    setState(() => selected = null);
    _showTop();
  }

  void _changeTab(_FoodTab next) {
    FocusScope.of(context).unfocus();
    setState(() {
      _cancelLookup();
      tab = next;
      shelfFilter.clear();
    });
  }

  Future<void> _archiveFood(String id) async {
    final port = ref.read(privateFoodPortProvider);
    if (port is! PrivateFoodArchivePort ||
        !canLookup ||
        openingIdentity != null) {
      return;
    }
    FocusScope.of(context).unfocus();
    final session = ref.read(authControllerProvider).session;
    final generation = widget.view.generation;
    final result = await showDialog<ArchiveOutcome>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          PrivateFoodArchiveDialog(id: id, session: session, port: port),
    );
    if (result == null ||
        !mounted ||
        !identical(session, ref.read(authControllerProvider).session) ||
        generation != ref.read(nutritionAddControllerProvider).generation) {
      return;
    }
    final removed = result == ArchiveOutcome.removed;
    setState(() {
      _cancelLookup();
      _searchVersion++;
      selected = null;
      _previousDetail = null;
      editing = null;
      appliedPortion = null;
      usePortion = false;
      grams.clear();
      searched = false;
      query.clear();
      tab = _FoodTab.owned;
      shelfFilter.clear();
      if (removed) {
        _shelfVersion++;
        shelf = shelf.where((item) => item.identity != 'user:$id').toList();
      }
    });
    ref.read(nutritionAddControllerProvider.notifier).changeQuery('');
    ref.invalidate(ownedFoodListProvider(generation));
    _showTop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          removed
              ? 'Đã xóa khỏi Món của tôi.'
              : 'Chưa xác nhận được việc xóa. Hãy kiểm tra lại danh sách.',
        ),
      ),
    );
  }

  Widget _owned() {
    final archiveEnabled =
        ref.watch(privateFoodPortProvider) is PrivateFoodArchivePort;
    final provider = ownedFoodListProvider(widget.view.generation);
    final library = ref.watch(provider);
    final filter = foldVietnamese(shelfFilter.text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton.icon(
          key: const Key('private-create'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(58),
            backgroundColor: AppColors.of(context).paleMint,
            foregroundColor: AppColors.of(context).fitnessSuccess,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            side: BorderSide(color: AppColors.of(context).divider),
          ),
          onPressed: openingIdentity == null ? () => _private() : null,
          icon: const Icon(Icons.add_circle_outline_rounded),
          label: const Text('Tạo món mới'),
        ),
        const SizedBox(height: 12),
        if (shelfError != null)
          Text(shelfError!, key: const Key('food-shelf-error')),
        library.when(
          skipLoadingOnRefresh: false,
          loading: () => const LinearProgressIndicator(),
          error: (_, _) => Column(
            children: [
              const Text('Chưa tải được món của bạn.'),
              TextButton.icon(
                onPressed: () => ref.invalidate(provider),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Thử lại'),
              ),
            ],
          ),
          data: (rows) {
            final matches = rows.where(
              (row) =>
                  foldVietnamese('${row.name} ${row.brand}').contains(filter),
            );
            if (matches.isEmpty) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Text(
                  rows.isEmpty
                      ? 'Bạn chưa có món riêng. Những món bạn tạo sẽ hiện ở đây.'
                      : 'Không tìm thấy món riêng phù hợp.',
                  textAlign: TextAlign.center,
                ),
              );
            }
            return Column(
              key: const Key('owned-food-list'),
              children: [
                boundedRows(
                  context,
                  matches.toList(),
                  (row) => _foodTile(
                    name: row.name,
                    catalog: false,
                    caption: [
                      if (row.brand.isNotEmpty) row.brand,
                      '${viNumber(row.kcal.display(1))} kcal / 100 g',
                    ].join(' · '),
                    actions: PopupMenuButton<String>(
                      key: Key('owned-actions-${row.id}'),
                      tooltip: 'Tùy chọn cho ${row.name}',
                      enabled: openingIdentity == null,
                      onSelected: (action) {
                        if (action == 'edit') {
                          _private(food: (id: row.id, label: '', grams: ''));
                        } else if (action == 'archive') {
                          _archiveFood(row.id);
                        }
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(
                          value: 'edit',
                          child: Text('Sửa món'),
                        ),
                        if (archiveEnabled)
                          const PopupMenuItem(
                            value: 'archive',
                            child: Text('Xóa món'),
                          ),
                      ],
                    ),
                    loading: openingIdentity == 'user:${row.id}',
                    onTap: openingIdentity == null
                        ? () => _openShelf((
                            identity: 'user:${row.id}',
                            name: row.name,
                            favorite: false,
                            recent: 0,
                          ))
                        : null,
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _shelf() {
    final favorites = tab == _FoodTab.favorites;
    final filter = foldVietnamese(shelfFilter.text);
    final rows = shelf
        .where((i) => favorites ? i.favorite : i.recent > 0)
        .toList();
    // An archived definition may still have local favorites or meal history.
    // Keep historical snapshots, but only offer active definitions for reuse.
    if (rows.any((item) => item.identity.startsWith('user:')) &&
        ref.watch(privateFoodPortProvider) is PrivateFoodArchivePort) {
      final provider = ownedFoodListProvider(widget.view.generation);
      final owned = ref.watch(provider);
      if (owned.isLoading) return const LinearProgressIndicator();
      if (owned.hasError) {
        return TextButton.icon(
          onPressed: () => ref.invalidate(provider),
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('Tải lại danh sách món'),
        );
      }
      final names = {
        for (final row in owned.requireValue) 'user:${row.id}': row.name,
      };
      rows.removeWhere(
        (item) =>
            item.identity.startsWith('user:') &&
            !names.containsKey(item.identity),
      );
      for (var i = 0; i < rows.length; i++) {
        final item = rows[i];
        final name = names[item.identity];
        if (name != null) {
          rows[i] = (
            identity: item.identity,
            name: name,
            recent: item.recent,
            favorite: item.favorite,
          );
        }
      }
    }
    if (!favorites) rows.sort((a, b) => b.recent.compareTo(a.recent));
    final shown = rows.where((i) => foldVietnamese(i.name).contains(filter));
    if (shown.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Text(
          favoriteError ??
              (rows.isNotEmpty
                  ? 'Không có món nào khớp với từ khóa này.'
                  : favorites
                  ? 'Nhấn trái tim ở chi tiết món ăn để thêm vào Yêu thích.'
                  : 'Các món bạn đã ghi trên máy này sẽ hiện ở đây.'),
          textAlign: TextAlign.center,
        ),
      );
    }
    return Column(
      key: const Key('food-shelf-list'),
      children: [
        if (shelfError != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(shelfError!, key: const Key('food-shelf-error')),
          ),
        boundedRows(
          context,
          shown.toList(),
          (i) => _foodTile(
            name: i.name,
            reference: catalogThumbnails[i.name],
            catalog: i.identity.startsWith('catalog:'),
            caption: i.identity.startsWith('user:') ? 'Món riêng' : 'Danh mục',
            loading: openingIdentity == i.identity,
            onTap: openingIdentity == null ? () => _openShelf(i) : null,
          ),
        ),
      ],
    );
  }

  Widget _foodTile({
    required String name,
    required bool catalog,
    required String caption,
    required VoidCallback? onTap,
    bool loading = false,
    String? reference,
    Widget? actions,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Card(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        leading: catalog || RetailPhoto.forName(name) != null
            ? FoodPhoto(name, reference, size: 48)
            : null,
        title: Text(name, style: Theme.of(context).textTheme.titleMedium),
        subtitle: Text(caption),
        trailing: loading
            ? const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  semanticsLabel: 'Đang tải món',
                ),
              )
            : actions ?? const Icon(Icons.chevron_right_rounded),
        onTap: onTap,
      ),
    ),
  );

  bool composing = false;
  bool recipe = false;
  bool mine = false;
  String personalCode = '';
  Map<String, String>? phoPrefill;
  (String, int)? phoTiming;
  void _fromPho(PhoServing v, String day, int slot) {
    final sample = v.kind;
    final scale = v.quarters;
    final size = scale == 3
        ? 'nhỏ'
        : scale == 5
        ? 'lớn'
        : 'vừa';
    final amount = sample.noodles + sample.meat + sample.onion + 3;
    // USDA beef broth, 240 g per US customary cup (~237 ml).
    final weight = sample == PhoSample.chicken
        ? ''
        : (((amount * 237 + sample.broth * 240) * scale + 474) ~/ 948)
              .toString();
    String dec(int n) =>
        ((n * scale + 2) ~/ 4 / 10).toStringAsFixed(1).replaceAll('.', ',');
    FocusScope.of(context).unfocus();
    setState(() {
      mine = true;
      editing = null;
      personalCode = '';
      phoTiming = (day, slot);
      phoPrefill = {
        'name': 'Phở ${sample.label.toLowerCase()} · tô $size (ước tính)',
        'label': '1 tô $size',
        'grams': weight,
        'kcal': ((sample.kcal * scale + 2) ~/ 4).toString(),
        'protein': dec(sample.protein10),
        'carb': dec(sample.carb10),
        'fat': dec(sample.fat10),
      };
    });
    _showTop();
  }

  NutritionFoodSelection? editing;
  void _private({NutritionFoodSelection? food, String code = ''}) {
    if (!canLookup || ref.read(privateFoodPortProvider) == null) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _cancelLookup();
      barcode = null;
      mine = true;
      editing = food;
      personalCode = code;
      phoPrefill = null;
      phoTiming = null;
    });
    _showTop();
  }

  String? barcode;
  bool get canLookup =>
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      draft == null &&
      remaining.isEmpty &&
      !draftMemory.hasPending;
  void _openBarcode(String initial) {
    if (!canLookup) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _searchVersion++;
      _cancelLookup();
      barcode = initial;
    });
    _showTop();
  }

  String? appliedSentence;
  FoodInput? draft;
  Map<FoodInput, PortionEstimate> estimates = {};
  PortionEstimate? appliedPortion;
  PortionReference? quickRef;
  String? quickToday;
  bool quickQueue = false;

  void _editSentence() {
    if (remaining.isNotEmpty) return;
    final controller = ref.read(nutritionAddControllerProvider.notifier);
    setState(() {
      _searchVersion++;
      quickRef = null;
      quickToday = null;
      quickQueue = false;
      draft = null;
      appliedSentence = null;
      selected = null;
      estimates.clear();
      appliedPortion = null;
      grams.clear();
      query.clear();
      searched = false;
      composing = true;
    });
    controller.changeQuery('');
    _showTop();
  }

  String _lookup(FoodInput input) =>
      estimates[input]?.ref.lookup ?? diaryFoodLookup(input.query);
  List<FoodInput> remaining = const [];
  final topKey = GlobalKey();
  bool searched = false;
  int _searchVersion = 0;
  NutritionFood? selected;
  late int meal;
  final draftMemory = DiaryFoodDraftMemory();
  bool usePortion = false;
  late String date;
  @override
  void initState() {
    super.initState();
    query = TextEditingController(text: widget.view.query);
    _readShelf();
    if (widget.view.pending == null &&
        widget.view.phase != NutritionAddPhase.searching) {
      switch (widget.entry) {
        case FoodEntry.assistant:
          composing = true;
        case FoodEntry.recipe:
          recipe = true;
        case FoodEntry.barcode:
          if (canLookup) barcode = '';
        case FoodEntry.owned:
          if (canLookup) tab = _FoodTab.owned;
        case FoodEntry.recent:
          if (canLookup) tab = _FoodTab.recent;
        case FoodEntry.favorites:
          if (canLookup) tab = _FoodTab.favorites;
        case FoodEntry.search:
          break;
      }
    }
    final selectedDate = ref.read(nutritionDiaryControllerProvider).date;
    final today = ref.read(nutritionDiaryCalendarProvider)();
    meal = suggestedMeal(today);
    try {
      validateDiaryDate(selectedDate, today);
      date = selectedDate;
    } catch (_) {
      date = diaryDate(today);
    }
  }

  @override
  void dispose() {
    shelfFilter.dispose();
    query.dispose();
    sentence.dispose();
    grams.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(_NutritionAddForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.view.phase == NutritionAddPhase.saved &&
        oldWidget.view.phase != NutritionAddPhase.saved) {
      _readShelf();
    }
    if (recipe) return;
    if (oldWidget.view.phase == NutritionAddPhase.saving &&
        widget.view.phase == NutritionAddPhase.results &&
        widget.view.foods.isEmpty &&
        widget.view.shelfFood == null) {
      selected = null;
    }
    if (widget.view.phase == NutritionAddPhase.saved &&
        oldWidget.view.phase != NutritionAddPhase.saved) {
      _cancelLookup();
      selected = null;
      quickRef = null;
      quickToday = null;
      _previousDetail = null;
      estimates.remove(draft);
      if (draft != null || appliedSentence != null) sentence.clear();
      draft = null;
      appliedPortion = null;
      query.clear();
      draftMemory.clear();
      searched = false;
      appliedSentence = null;
      usePortion = false;
      _showTop();
    }
  }

  Future<void> _useDraft(List<FoodInput> inputs, {bool quick = false}) async {
    if (inputs.isEmpty) return;
    final input = inputs.first;
    final live = ref.read(nutritionAddControllerProvider);
    if ((!composing && !remaining.contains(input)) ||
        !identical(live, widget.view) ||
        live.pending != null ||
        live.phase == NutritionAddPhase.searching) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _searchVersion++;
      composing = false;
      tab = _FoodTab.foods;
      shelfFilter.clear();
      _previousDetail = null;
      draft = input;
      draftMemory.clear();
      remaining = inputs.skip(1).toList();
      searched = true;
      appliedSentence = sentence.text;
      selected = null;
      usePortion = false;
      appliedPortion = null;
      quickQueue = quick;
      quickRef = quick
          ? estimates[input]?.ref ??
                PortionReference.forDraft(input.query, null)
          : null;
      quickToday = quick
          ? diaryDate(ref.read(nutritionDiaryCalendarProvider)())
          : null;
      query.text = quickRef?.catalogName ?? _lookup(input);
      date = input.day;
      meal = visibleMealSlot(input.meal);
    });
    final controller = ref.read(nutritionAddControllerProvider.notifier);
    controller.changeQuery(query.text);
    final request = _searchVersion;
    final expected = quickRef;
    _showTop();
    await controller.search();
    if (!mounted ||
        expected == null ||
        request != _searchVersion ||
        !identical(input, draft) ||
        quickRef != expected ||
        composing) {
      return;
    }
    final result = ref.read(nutritionAddControllerProvider);
    if (result.generation != live.generation ||
        result.pending != null ||
        result.query != expected.catalogName ||
        result.phase == NutritionAddPhase.searching) {
      return;
    }
    final matches = result.foods.where(expected.matches);
    if (result.phase == NutritionAddPhase.results &&
        matches.length == 1 &&
        !result.hasMore &&
        diaryDate(ref.read(nutritionDiaryCalendarProvider)()) == quickToday) {
      _selectFood(matches.single);
    } else {
      setState(() => quickRef = null);
    }
  }

  // Only resume the exact draft line and result that Back just closed.
  // Switching food, submitting another sentence or reloading cannot reuse it.
  ({
    FoodInput line,
    NutritionFood food,
    String grams,
    bool portion,
    PortionEstimate? estimate,
  })?
  _previousDetail;
  bool _askingToLeave = false;

  Future<void> _confirmLeaveDraft() async {
    if (_askingToLeave || ModalRoute.of(context)?.isCurrent != true) return;
    _askingToLeave = true;
    try {
      final leave = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          scrollable: true,
          title: const Text('Bỏ các món chưa lưu?'),
          content: const Text(
            'Nếu thoát, bạn sẽ phải nhập lại các món chưa lưu. '
            'Các món đã lưu vẫn còn trong nhật ký.',
          ),
          actions: [
            TextButton(
              key: const Key('meal-draft-stay'),
              onPressed: () => Navigator.of(dialog).pop(false),
              child: const Text('Tiếp tục nhập'),
            ),
            TextButton(
              key: const Key('meal-draft-leave'),
              onPressed: () => Navigator.of(dialog).pop(true),
              child: const Text('Bỏ và thoát'),
            ),
          ],
        ),
      );
      if (leave != true ||
          !mounted ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      final live = ref.read(nutritionAddControllerProvider);
      if (live.generation != widget.view.generation ||
          live.pending != null ||
          live.phase == NutritionAddPhase.saving) {
        return;
      }
      Navigator.of(context).pop();
    } finally {
      _askingToLeave = false;
    }
  }

  void _switchMode(bool value) {
    FocusScope.of(context).unfocus();
    setState(() {
      _cancelLookup();
      composing = value;
      quickRef = null;
    });
    _showTop();
  }

  void _showTop() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final start = topKey.currentContext;
      if (mounted && start != null) Scrollable.ensureVisible(start);
    });
  }

  Future<void> _search([String? example]) async {
    if (tab != _FoodTab.foods) _changeTab(_FoodTab.foods);
    final version = ++_searchVersion;
    FocusScope.of(context).unfocus();
    final controller = ref.read(nutritionAddControllerProvider.notifier);
    if (example != null) {
      query.text = example;
      controller.changeQuery(example);
    }
    setState(() => searched = true);
    final original = query.text.trim();
    final alias = diaryFoodAlias(original);
    await controller.search();
    if (!mounted ||
        version != _searchVersion ||
        alias == null ||
        composing ||
        query.text.trim() != original) {
      return;
    }
    final result = ref.read(nutritionAddControllerProvider);
    if (result.generation != widget.view.generation ||
        result.phase != NutritionAddPhase.results ||
        result.query != original ||
        result.foods.isNotEmpty ||
        result.pending != null) {
      return;
    }
    // Retain exact private/alias matches. Only fall back when none were found.
    query.text = alias;
    controller.changeQuery(alias);
    await controller.search();
  }

  void _selectFood(NutritionFood food) {
    FocusScope.of(context).unfocus();
    setState(() {
      selected = food;
      final previous = _previousDetail;
      _previousDetail = null;
      if (previous != null &&
          identical(previous.line, draft) &&
          identical(previous.food, food)) {
        usePortion = previous.portion;
        appliedPortion = previous.estimate;
        grams.text = previous.grams;
        return;
      }
      usePortion = false;
      final estimate = estimates[draft];
      appliedPortion = estimate != null && estimate.ref.matches(food)
          ? estimate
          : null;
      grams.text = draft != null && (estimate == null || appliedPortion != null)
          ? diaryDraftGrams(draft!)
          : '';
    });
    _showTop();
  }

  Future<void> _pickDate() async {
    final now = ref.read(nutritionDiaryCalendarProvider)();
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
  }

  Widget _timing() => M61fTimingBar(
    meal: meal,
    date: date,
    onMealChanged: (value) => setState(() => meal = value),
    onPickDate: _pickDate,
  );

  @override
  Widget build(BuildContext context) {
    // Keep a single save action. On short windows, allow it to scroll with
    // the detail so a keyboard or large text cannot block the quantity field.
    final canDock =
        MediaQuery.sizeOf(context).height >= 600 &&
        MediaQuery.viewInsetsOf(context).bottom == 0 &&
        MediaQuery.textScalerOf(context).scale(1) <= 1.4;
    Widget? footer;
    final body = _body(
      canDock
          ? (button) {
              footer = SafeArea(
                top: false,
                minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Center(
                  heightFactor: 1,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: AppSizes.readableContentWidth,
                    ),
                    child: button,
                  ),
                ),
              );
            }
          : null,
    );
    return _page(
      body,
      footer: footer,
      title: recipe ? 'Công thức' : 'Thêm món ăn',
    );
  }

  Widget _body(ValueChanged<Widget>? dock) {
    final view = widget.view;
    final searching = view.phase == NutritionAddPhase.searching;
    final privateEnabled = ref.watch(privateFoodPortProvider) != null;
    if (mine && privateEnabled) {
      return KeyedSubtree(
        key: topKey,
        child: PrivateFoodEditor(
          initialName:
              editing == null &&
                  tab == _FoodTab.foods &&
                  !RegExp(r'^[0-9 ]+$').hasMatch(query.text)
              ? query.text
              : '',
          initialCode: personalCode,
          prefill: phoPrefill,
          selection: editing,
          onTop: _showTop,
          onClose: () {
            setState(() {
              mine = false;
              editing = null;
            });
            _showTop();
          },
          onSearch: (name) {
            if (!mounted ||
                !identical(
                  ref.read(nutritionAddControllerProvider),
                  widget.view,
                )) {
              return;
            }
            setState(() {
              mine = false;
              composing = false;
              if (phoTiming case final timing?) {
                date = timing.$1;
                meal = visibleMealSlot(timing.$2);
                draftMemory.clear();
                sentence.clear();
              }
              phoTiming = null;
              phoPrefill = null;
              editing = null;
              selected = null;
              grams.clear();
              appliedPortion = null;
              usePortion = false;
            });
            if (tab == _FoodTab.owned) {
              shelfFilter.text = name;
              ref.invalidate(ownedFoodListProvider(widget.view.generation));
              ref.read(nutritionAddControllerProvider.notifier).changeQuery('');
              query.clear();
              searched = false;
            } else {
              _search(name);
            }
            _showTop();
          },
        ),
      );
    }
    if (barcode case final initial?) {
      void close({bool showFood = false}) {
        FocusScope.of(context).unfocus();
        setState(() {
          barcode = null;
          if (showFood) composing = false;
        });
        _showTop();
      }

      return KeyedSubtree(
        key: topKey,
        child: BarcodeLookup(
          initial: initial,
          returnToAssistant: composing,
          onExit: close,
          onCreate: privateEnabled ? (code) => _private(code: code) : null,
          onProduct: (food) {
            if (!mounted || !canLookup || barcode == null) return;
            final live = ref.read(nutritionAddControllerProvider);
            if (live.generation != widget.view.generation ||
                !live.containsFood(food) ||
                live.pending != null) {
              return;
            }
            close(showFood: true);
            _selectFood(food);
            if (food.portionGrams case final weight?) {
              grams.text = weight
                  .display(2)
                  .replaceFirst(RegExp(r'\.00$'), '')
                  .replaceAll('.', ',');
            }
          },
          onFind: (name) {
            if (!mounted ||
                !canLookup ||
                !identical(
                  ref.read(nutritionAddControllerProvider),
                  widget.view,
                )) {
              return;
            }
            close(showFood: true);
            selected = null;
            grams.clear();
            appliedPortion = null;
            usePortion = false;
            _search(name);
          },
        ),
      );
    }
    if (recipe) {
      return RecipeComposer(
        view: view,
        date: date,
        meal: meal,
        timing: _timing,
        onStep: _showTop,
        topKey: topKey,
        onExit: () {
          FocusScope.of(context).unfocus();
          ref
              .read(nutritionAddControllerProvider.notifier)
              .changeQuery(query.text);
          setState(() {
            _searchVersion++;
            selected = null;
            appliedPortion = null;
            grams.clear();
            searched = false;
            usePortion = false;
            recipe = false;
          });
          _showTop();
        },
      );
    }
    if (view.phase == NutritionAddPhase.saving) {
      return const Column(
        children: [
          CircularProgressIndicator(),
          SizedBox(height: 16),
          Text('Đang kiểm tra kết quả lưu…'),
        ],
      );
    }
    final inShelfDetail = tab != _FoodTab.foods && selected != null;
    final hasDraft =
        draft != null ||
        remaining.isNotEmpty ||
        draftMemory.hasPending ||
        sentence.text.trim().isNotEmpty;
    final allowTools =
        selected == null &&
        draft == null &&
        remaining.isEmpty &&
        !draftMemory.hasPending;
    return PopScope<void>(
      canPop: !composing && !inShelfDetail && !hasDraft,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop || !mounted) return;
        if (composing) {
          _switchMode(false);
        } else if (inShelfDetail || (hasDraft && selected != null)) {
          if (draft case final line?) {
            _previousDetail = (
              line: line,
              food: selected!,
              grams: grams.text,
              portion: usePortion,
              estimate: appliedPortion,
            );
          }
          quickRef = null;
          _changeFood();
        } else if (hasDraft) {
          _confirmLeaveDraft();
        }
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _FoodNavigation(
            key: topKey,
            primary: true,
            items: [
              _FoodAction(
                'nutrition-manual-open',
                'Tìm món',
                icon: Icons.search_rounded,
                active: !composing && quickRef == null,
                onTap: searching ? null : () => _switchMode(false),
              ),
              _FoodAction(
                'nutrition-draft-open',
                'Trợ lý',
                icon: Icons.auto_awesome_rounded,
                active: composing || quickRef != null,
                onTap: searching ? null : () => _switchMode(true),
              ),
              if (allowTools)
                _FoodAction(
                  'recipe-open',
                  'Công thức',
                  icon: Icons.soup_kitchen_outlined,
                  onTap: searching
                      ? null
                      : () {
                          FocusScope.of(context).unfocus();
                          ref
                              .read(nutritionAddControllerProvider.notifier)
                              .changeQuery('');
                          setState(() {
                            _searchVersion++;
                            _cancelLookup();
                            recipe = true;
                          });
                          _showTop();
                        },
                ),
              if (allowTools && canLookup)
                _FoodAction(
                  'barcode-open',
                  'Quét mã',
                  icon: Icons.qr_code_scanner_rounded,
                  onTap: searching
                      ? null
                      : () => _openBarcode(
                          !composing &&
                                  tab == _FoodTab.foods &&
                                  RegExp(
                                    r'^[0-9 ]{8,24}$',
                                  ).hasMatch(query.text.trim())
                              ? query.text.trim()
                              : '',
                        ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs + 2),
          if (composing)
            DiaryFoodDraftEditor(
              memory: draftMemory,
              onPause: () => _switchMode(false),
              text: sentence,
              today: ref.read(nutritionDiaryCalendarProvider),
              date: date,
              meal: meal,
              replacing:
                  selected != null ||
                  query.text.isNotEmpty ||
                  remaining.isNotEmpty,
              onEstimates: (values) => estimates = values,
              onUse: _useDraft,
              onQuick: draft == null && remaining.isEmpty
                  ? (items) => _useDraft(items, quick: true)
                  : null,
              onPho:
                  privateEnabled &&
                      draft == null &&
                      remaining.isEmpty &&
                      selected == null
                  ? _fromPho
                  : null,
              onCancel: () {
                sentence.text = appliedSentence ?? '';
                _switchMode(false);
              },
            )
          else
            _manual(dock),
        ],
      ),
    );
  }

  Widget _manual(ValueChanged<Widget>? dock) {
    final view = widget.view;
    final controller = ref.read(nutritionAddControllerProvider.notifier);
    final searching = view.phase == NutritionAddPhase.searching;
    final theme = Theme.of(context).textTheme;
    final showTabs = canLookup;
    final inShelf = showTabs && tab != _FoodTab.foods;
    // Prioritize only the exact preparation chosen in the draft. Keep alternatives
    // visible, but never transfer the estimated mass to a different food.
    final expected = estimates[draft]?.ref;
    final results = expected == null
        ? view.foods
        : [
            ...view.foods.where(expected.matches),
            ...view.foods.where((item) => !expected.matches(item)),
          ];
    final choice = selected;
    final currentFood = choice != null && view.containsFood(choice)
        ? choice
        : null;
    final choices = currentFood == null
        ? <PortionReference>[]
        : PortionReference.values.where((p) => p.matches(currentFood)).toList();
    final input = grams.text.trim().replaceAll(',', '.');
    FoodNutrition? preview;
    try {
      preview = currentFood?.per100g.forGrams(FoodAmount.grams(input));
    } catch (_) {
      /* Inline validation appears below. */
    }
    final fast = quickRef;
    if (fast != null && searching) {
      return Column(
        children: [
          const SizedBox(height: 32),
          const LinearProgressIndicator(),
          const SizedBox(height: 14),
          Text(fast.title, style: theme.titleLarge),
          if (remaining.isEmpty && sentence.text.isNotEmpty)
            TextButton(onPressed: _editSentence, child: const Text('Sửa câu')),
        ],
      );
    }
    final saveButton = currentFood == null
        ? null
        : FilledButton(
            key: const Key('nutrition-log-confirm'),
            style: FilledButton.styleFrom(
              minimumSize: const Size(double.infinity, AppSizes.controlHeight),
            ),
            onPressed: preview == null
                ? null
                : () {
                    if (fast != null &&
                        quickToday !=
                            diaryDate(
                              ref.read(nutritionDiaryCalendarProvider)(),
                            )) {
                      setState(() => quickRef = null);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Đã sang ngày mới. Kiểm tra lại ngày ăn.',
                          ),
                        ),
                      );
                      return;
                    }
                    HapticFeedback.lightImpact();
                    controller.save(
                      food: currentFood,
                      date: date,
                      grams: input,
                      mealNumber: meal == 0 ? null : meal,
                      usePortion: usePortion,
                    );
                  },
            child: Text(
              fast != null
                  ? 'Thêm vào ${mealName(meal).toLowerCase()}'
                  : appliedPortion == null
                  ? 'Thêm vào ${mealName(meal)}'
                  : 'Lưu ước tính · ${mealName(meal)}',
            ),
          );
    if (saveButton != null) dock?.call(saveButton);
    if (fast != null &&
        currentFood != null &&
        fast.matches(currentFood) &&
        preview != null &&
        saveButton != null) {
      final portion = appliedPortion;
      final kcal = viNumber(
        preview.values['kcal']!.display(1).replaceFirst(RegExp(r'\.0$'), ''),
      );
      void adjust(int delta) {
        if (portion == null) return;
        final next = PortionEstimate.from(fast, portion.hundredths + delta);
        if (next == null) return;
        setState(() {
          appliedPortion = next;
          grams.text = next.grams.replaceAll('.', ',');
        });
      }

      return Column(
        key: const Key('quick-meal-preview'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _timing(),
          const SizedBox(height: 12),
          Material(
            color: AppColors.of(context).surfacePrimary,
            borderRadius: BorderRadius.circular(20),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      FoodPhoto(
                        currentFood.name,
                        currentFood.source?.reference,
                        size: 64,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(fast.title, style: theme.titleMedium),
                            Semantics(
                              liveRegion: true,
                              child: Text(
                                '$kcal kcal',
                                style: theme.headlineSmall?.copyWith(
                                  color: AppColors.of(context).primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      if (portion != null)
                        IconButton.filledTonal(
                          key: const Key('quick-minus'),
                          tooltip: 'Giảm khẩu phần',
                          onPressed: portion.hundredths > 100
                              ? () => adjust(-100)
                              : null,
                          icon: const Icon(Icons.remove_rounded),
                        ),
                      Expanded(
                        child: Text(
                          portion?.summary ?? '${viNumber(input)} g',
                          textAlign: TextAlign.center,
                          style: theme.titleSmall,
                        ),
                      ),
                      if (portion != null)
                        IconButton.filledTonal(
                          key: const Key('quick-plus'),
                          tooltip: 'Tăng khẩu phần',
                          onPressed:
                              PortionEstimate.from(
                                    fast,
                                    portion.hundredths + 100,
                                  ) ==
                                  null
                              ? null
                              : () => adjust(100),
                          icon: const Icon(Icons.add_rounded),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    alignment: WrapAlignment.spaceEvenly,
                    children: [
                      TextButton(
                        onPressed: () => setState(() => quickRef = null),
                        child: const Text('Sửa khẩu phần'),
                      ),
                      TextButton(
                        onPressed: () {
                          quickRef = null;
                          _changeFood();
                        },
                        child: const Text('Đổi món'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (remaining.isNotEmpty)
            Text(
              'Còn ${remaining.length} món chưa lưu',
              style: theme.bodyMedium,
            )
          else if (appliedSentence?.isNotEmpty == true)
            TextButton.icon(
              key: const Key('quick-edit-sentence'),
              onPressed: _editSentence,
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: Text(
                appliedSentence!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          if (view.message != null) Text(view.message!),
          if (dock == null) saveButton,
          TextButton(
            onPressed: () {
              setState(() {
                _searchVersion++;
                quickRef = null;
                quickToday = null;
                quickQueue = false;
                draft = null;
                remaining = const [];
                estimates.clear();
                appliedSentence = null;
                appliedPortion = null;
                selected = null;
                searched = false;
                grams.clear();
                query.clear();
                sentence.clear();
                composing = true;
              });
              controller.changeQuery('');
            },
            child: const Text('Hủy bản nháp'),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (view.confirmedMeal case final savedMeal?) ...[
          Text(
            'Đã lưu vào ${storedMealName(savedMeal.number, named: savedMeal.named)}.',
            key: const Key('nutrition-save-success'),
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 16),
        ],

        if (draftMemory.hasPending)
          TextButton.icon(
            onPressed: searching ? null : () => _switchMode(true),
            icon: const Icon(Icons.edit_note),
            label: const Text('Tiếp tục bản nháp trong Trợ lý'),
          ),
        if ((!inShelf ||
                view.shelfFood != null ||
                (view.query.isEmpty && view.foods.isEmpty)) &&
            view.message != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(view.message!, key: const Key('nutrition-add-error')),
          ),
        if (remaining.isNotEmpty && draft == null && !searching) ...[
          Text('Món chưa lưu', style: theme.titleMedium),
          const SizedBox(height: 8),
          for (var i = 0; i < remaining.length; i++)
            OutlinedButton(
              key: Key('nutrition-draft-next-$i'),
              onPressed: () {
                final pending = [...remaining];
                final next = pending.removeAt(i);
                _useDraft([next, ...pending], quick: quickQueue);
              },
              child: Text(
                '${quickQueue ? 'Xem' : 'Tìm'} ${estimates[remaining[i]]?.ref.title ?? _lookup(remaining[i])} · ${estimates.containsKey(remaining[i]) ? '≈ ' : ''}${diaryDraftGrams(remaining[i])} g',
              ),
            ),
          const SizedBox(height: 16),
        ],
        if (currentFood == null) ...[
          _timing(),
          const SizedBox(height: AppSpacing.sm),
          if (inShelf)
            TextField(
              key: const Key('food-shelf-filter'),
              controller: shelfFilter,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                labelText: tab == _FoodTab.owned
                    ? 'Tìm món của tôi'
                    : 'Tìm trong ${tab.label}',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: shelfFilter.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Xóa từ khóa',
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => setState(() {
                          _cancelLookup();
                          shelfFilter.clear();
                        }),
                      ),
              ),
              onChanged: (_) => setState(_cancelLookup),
            )
          else
            TextField(
              key: const Key('nutrition-food-search'),
              controller: query,
              maxLength: 120,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                labelText: 'Tìm món ăn',
                hintText: 'Cơm, trứng, phở...',
                counterText: '',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: Padding(
                  padding: const EdgeInsets.all(4),
                  child: IconButton.filled(
                    key: const Key('nutrition-search-submit'),
                    tooltip: 'Tìm món',
                    style: IconButton.styleFrom(
                      minimumSize: const Size.square(48),
                      backgroundColor: AppColors.of(context).primary,
                      foregroundColor: AppColors.of(context).onPrimary,
                    ),
                    icon: const Icon(Icons.arrow_forward_rounded),
                    onPressed: searching ? null : () => _search(),
                  ),
                ),
              ),
              onChanged: (value) {
                setState(() {
                  _searchVersion++;
                  searched = false;
                  selected = null;
                  // A lookup edit refines the current draft. Invalidate the old
                  // pick, never the meal context or the explicit gram quantity.
                  _previousDetail = null;
                  appliedPortion = null;
                  quickRef = null;
                  quickToday = null;
                  usePortion = false;
                  grams.clear();
                });
                controller.changeQuery(value);
              },
              onSubmitted: searching ? null : (_) => _search(),
            ),
          const SizedBox(height: AppSpacing.sm + 2),
          if (showTabs) ...[
            _FoodNavigation(
              items: [
                for (final choice in _FoodTab.values)
                  _FoodAction(
                    choice.key,
                    choice.label,
                    active: tab == choice,
                    onTap: searching ? null : () => _changeTab(choice),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          if (inShelf && tab == _FoodTab.owned)
            if (ref.watch(privateFoodPortProvider) != null)
              _owned()
            else
              const Text('Đang chờ kết nối với kho món riêng.')
          else if (inShelf)
            _shelf()
          else ...[
            if (PhoSample.forDish(query.text) case final sample?)
              PhoSampleCard(
                sample,
                key: ValueKey(query.text),
                onCreate:
                    canLookup && ref.watch(privateFoodPortProvider) != null
                    ? (v) => _fromPho(v, date, meal)
                    : null,
              ),
            if (!searched && view.foods.isEmpty && query.text.isEmpty) ...[
              Text('Tìm nhanh', style: theme.titleSmall),
              const SizedBox(height: AppSpacing.xs),
              LayoutBuilder(
                builder: (context, box) {
                  final wide =
                      MediaQuery.textScalerOf(context).scale(14) <= 19 &&
                      box.maxWidth >= 270;
                  return Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    children: [
                      for (final food in ['Cơm', 'Ức gà', 'Trứng', 'Chuối'])
                        SizedBox(
                          width: wide ? (box.maxWidth - 8) / 2 : box.maxWidth,
                          child: Material(
                            color: AppColors.of(context).surfacePrimary,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                              side: BorderSide(
                                color: AppColors.of(context).divider,
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              key: Key('quick-$food'),
                              onTap: () {
                                HapticFeedback.selectionClick();
                                _search(food);
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.sm,
                                  vertical: AppSpacing.xs,
                                ),
                                child: Row(
                                  children: [
                                    FoodPhoto(
                                      food,
                                      const {
                                        'Cơm': 'fdc:169757',
                                        'Trứng': 'fdc:173424',
                                        'Ức gà': 'fdc:171477',
                                        'Chuối': 'fdc:1105314',
                                      }[food],
                                      size: 40,
                                    ),
                                    const SizedBox(width: AppSpacing.xs + 2),
                                    Flexible(
                                      child: Text(
                                        food,
                                        style: theme.titleSmall?.copyWith(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
            if (searching) const LinearProgressIndicator(),
            if (searched &&
                view.foods.isEmpty &&
                view.phase == NutritionAddPhase.results)
              const Text(
                'Chưa thấy món phù hợp. Thử tên ngắn hơn hoặc không dấu.',
              ),
            if (view.foods.isNotEmpty) ...[
              if (diaryFoodAlias(query.text) case final alias?)
                TextButton(
                  key: const Key('nutrition-search-alternate'),
                  onPressed: searching ? null : () => _search(alias),
                  child: Text('Tìm thêm “$alias”'),
                ),
              Text('Chọn món', style: theme.titleMedium),
              const SizedBox(height: 8),
              boundedRows(
                context,
                results.toList(),
                (food) => _foodTile(
                  name: food.name,
                  catalog: food.kind == 'catalog',
                  reference: food.source?.reference,
                  caption: _caption(food),
                  onTap: searching ? null : () => _selectFood(food),
                ),
              ),
            ],
            if (view.hasMore)
              OutlinedButton(
                key: const Key('nutrition-search-more'),
                onPressed: () => controller.search(more: true),
                child: const Text('Xem thêm món'),
              ),
            if (view.offset == 500)
              const Text('Đã đến giới hạn tìm kiếm. Hãy nhập tên cụ thể hơn.'),
          ],
        ] else ...[
          LayoutBuilder(
            builder: (context, constraints) {
              final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
              final compactHeader =
                  constraints.maxWidth < 300 || textScale >= 1.35;
              final secondaryTag = currentFood.kind != 'catalog'
                  ? 'Món tự nhập • chưa kiểm chứng'
                  : currentFood.estimated
                  ? 'Ước lượng'
                  : null;
              final identity = Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          currentFood.name,
                          style: theme.titleMedium?.copyWith(
                            fontSize: 15.5,
                            height: 1.25,
                            fontWeight: FontWeight.w800,
                            color: AppColors.of(context).textPrimary,
                          ),
                        ),
                        if (secondaryTag != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            secondaryTag,
                            style: theme.bodySmall?.copyWith(
                              color: AppColors.of(context).textSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              );
              final actions = <Widget>[
                if (canLookup)
                  IconButton(
                    key: const Key('food-toggle-favorite'),
                    tooltip: _favorite(currentFood)
                        ? 'Bỏ yêu thích trên máy'
                        : 'Yêu thích trên máy',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: AppSizes.touchTarget,
                      minHeight: AppSizes.touchTarget,
                    ),
                    color: _favorite(currentFood)
                        ? AppColors.of(context).accentCoral
                        : AppColors.of(context).textSecondary,
                    onPressed: savingFavorite
                        ? null
                        : () => _toggleFavorite(currentFood),
                    icon: Icon(
                      _favorite(currentFood)
                          ? Icons.favorite_rounded
                          : Icons.favorite_outline_rounded,
                    ),
                  ),
                IconButton(
                  key: const Key('nutrition-change-food'),
                  tooltip: 'Đổi món',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: AppSizes.touchTarget,
                    minHeight: AppSizes.touchTarget,
                  ),
                  color: AppColors.of(context).secondary,
                  onPressed: _changeFood,
                  icon: const Icon(Icons.swap_horiz_rounded),
                ),
              ];
              if (currentFood.kind == 'catalog' ||
                  RetailPhoto.forName(currentFood.name) != null) {
                final photo = RepaintBoundary(
                  child: FoodPhoto(
                    currentFood.name,
                    currentFood.source?.reference,
                  ),
                );
                final info = Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    identity,
                    const SizedBox(height: 6),
                    Wrap(children: actions),
                  ],
                );
                return Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.of(context).paleMint,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: compactHeader
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Center(child: SizedBox(width: 136, child: photo)),
                            info,
                          ],
                        )
                      : Row(
                          children: [
                            Expanded(child: info),
                            const SizedBox(width: 8),
                            SizedBox(width: 136, child: photo),
                          ],
                        ),
                );
              }
              if (compactHeader) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    identity,
                    Wrap(
                      alignment: WrapAlignment.end,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: actions,
                    ),
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: identity),
                  ...actions,
                ],
              );
            },
          ),
          if (canLookup && favoriteError != null) ...[
            const SizedBox(height: AppSpacing.xxs),
            Text(
              favoriteError!,
              style: theme.bodySmall?.copyWith(
                color: AppColors.of(context).error,
              ),
            ),
          ],
          if (currentFood.kind == 'user' &&
              canLookup &&
              ref.watch(privateFoodPortProvider) != null)
            Wrap(
              children: [
                TextButton.icon(
                  key: const Key('private-edit'),
                  onPressed: () => _private(
                    food: (
                      id: currentFood.id,
                      label: currentFood.portionLabel ?? '',
                      grams: currentFood.portionGrams?.decimal ?? '',
                    ),
                  ),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('Sửa món của tôi'),
                ),
                if (ref.watch(privateFoodPortProvider)
                    is PrivateFoodArchivePort)
                  TextButton.icon(
                    key: const Key('private-archive'),
                    onPressed: savingFavorite
                        ? null
                        : () => _archiveFood(currentFood.id),
                    style: TextButton.styleFrom(
                      foregroundColor: Theme.of(context).colorScheme.error,
                    ),
                    icon: const Icon(Icons.delete_outline_rounded, size: 18),
                    label: const Text('Xóa món'),
                  ),
              ],
            ),
          const SizedBox(height: AppSpacing.xs + 2),
          M61fTimingBar(
            meal: meal,
            date: date,
            onMealChanged: (v) => setState(() => meal = v),
            onPickDate: _pickDate,
          ),
          M61fNutritionCard(
            nutrition: preview ?? currentFood.per100g,
            details: NutrientDisclosure(
              showRatio: true,
              key: ObjectKey(currentFood),
              basis: preview == null
                  ? 'Trên 100 g'
                  : 'Khẩu phần · ${viNumber(input)} g',
              load: () => DetailedNutrients.forFood(
                currentFood,
                FoodAmount.grams(preview == null ? '100' : input),
              ),
            ),

            summary: preview != null
                ? appliedPortion == null
                      ? 'Dinh dưỡng'
                      : 'Ước tính · ${viNumber(input)} g'
                : 'Trên 100 g',

            per100g: currentFood.per100g,
            source: currentFood.source,
          ),
          const SizedBox(height: AppSpacing.xs + 2),
          if (estimates[draft] != null &&
              !estimates[draft]!.ref.matches(currentFood) &&
              input.isEmpty) ...[
            Text(
              'Món đã chọn khác với món ước tính. Hãy đổi món hoặc nhập số gam.',
              style: theme.bodySmall?.copyWith(
                color: AppColors.of(context).warning,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
          ],
          if (choices.isNotEmpty)
            PortionPicker(
              choices: choices,
              selected: appliedPortion,
              onSelect: (value) => setState(() {
                usePortion = false;
                appliedPortion = value;
                grams.text = value.grams.replaceAll('.', ',');
              }),
            ),
          if (currentFood.portionId != null)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: usePortion,
              title: Text(
                'Dùng phần có sẵn: ${currentFood.portionLabel}'
                '${currentFood.portionEstimated ? ' (ước lượng)' : ''}',
              ),
              subtitle: usePortion
                  ? null
                  : Text('${viNumber(currentFood.portionGrams!.display(2))} g'),
              onChanged: (value) => setState(() {
                usePortion = value ?? false;
                if (usePortion) {
                  appliedPortion = null;
                  grams.text = currentFood.portionGrams!.decimal
                      .replaceFirst(RegExp(r'0+$'), '')
                      .replaceFirst(RegExp(r'\.$'), '')
                      .replaceAll('.', ',');
                }
              }),
            ),
          GramRuler(
            fieldKey: const Key('nutrition-log-grams'),
            controller: grams,
            invalid: grams.text.isNotEmpty && preview == null,
            showButtons: appliedPortion == null,
            onChanged: () => setState(() {
              usePortion = false;
              appliedPortion = null;
            }),
          ),
          const SizedBox(height: AppSpacing.sm),
          if (saveButton != null && dock == null) saveButton,
        ],
        if (draft != null && remaining.isNotEmpty)
          Text('Còn ${remaining.length} món. Xác nhận riêng từng món để lưu.'),
        if ((draft != null || remaining.isNotEmpty) && !searching)
          TextButton(
            key: const Key('nutrition-draft-discard'),
            onPressed: () {
              setState(() {
                draft = null;
                remaining = const [];
                estimates.clear();
                appliedPortion = null;
                searched = false;
                appliedSentence = null;
                selected = null;
                sentence.clear();
                draftMemory.clear();
                query.clear();
                usePortion = false;
              });
              controller.changeQuery('');
            },
            child: const Text('Hủy bản nháp'),
          ),
      ],
    );
  }
}

String _caption(NutritionFood food) {
  final calories = viNumber(food.per100g.values['kcal']!.display(1));
  final parts = <String>[
    '$calories kcal / 100 g',
    if (food.kind != 'catalog') 'Món tự nhập • chưa kiểm chứng',
    if (food.estimated) 'Ước lượng',
  ];
  return parts.join(' · ');
}

enum _FoodTab {
  foods('food-catalog', 'Thực phẩm'),
  recent('food-recent', 'Gần đây'),
  favorites('food-favorites', 'Yêu thích'),
  owned('food-owned', 'Của tôi');

  const _FoodTab(this.key, this.label);
  final String key;
  final String label;
}

class _FoodAction {
  const _FoodAction(
    this.key,
    this.label, {
    this.icon,
    this.active = false,
    required this.onTap,
  });
  final String key;
  final String label;
  final IconData? icon;
  final bool active;
  final VoidCallback? onTap;
}

class _FoodNavigation extends StatelessWidget {
  const _FoodNavigation({super.key, this.primary = false, required this.items});
  final bool primary;
  final List<_FoodAction> items;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: primary ? const EdgeInsets.all(4) : null,
      decoration: primary
          ? BoxDecoration(
              color: AppColors.of(context).surfaceInteractive,
              borderRadius: BorderRadius.circular(18),
            )
          : BoxDecoration(
              border: Border(
                bottom: BorderSide(color: AppColors.of(context).divider),
              ),
            ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final item in items)
              Expanded(
                flex: item.label == 'Thực phẩm' ? 12 : 10,
                child: _button(context, item),
              ),
          ],
        ),
      ),
    );
  }

  Widget _button(BuildContext context, _FoodAction item) {
    final c = AppColors.of(context);
    final active = item.active;
    final foreground = active
        ? (primary ? c.onPrimary : c.primary)
        : c.textPrimary;
    final fill = active && primary ? c.primary : Colors.transparent;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: !primary && active
            ? Border(bottom: BorderSide(color: c.primary, width: 3))
            : null,
      ),
      child: Semantics(
        selected: active,
        child: TextButton(
          key: Key(item.key),
          style: TextButton.styleFrom(
            minimumSize: const Size(0, AppSizes.touchTarget),
            padding: const EdgeInsets.symmetric(horizontal: 1, vertical: 7),
            foregroundColor: foreground,
            backgroundColor: fill,
            disabledForegroundColor: active ? foreground : Colors.black54,
            disabledBackgroundColor: fill,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(primary ? 14 : 8),
            ),
          ),
          onPressed: active || item.onTap == null
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  item.onTap!();
                },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (item.icon case final icon?) ...[
                Icon(icon, size: 20),
                const SizedBox(height: 4),
              ],
              Text(
                item.label,
                semanticsLabel: item.key == 'nutrition-draft-open'
                    ? 'Trợ lý NOURA'
                    : null,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.24,
                  letterSpacing: 0,
                  fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
