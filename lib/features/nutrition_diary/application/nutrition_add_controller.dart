import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/application/auth_controller.dart';
import '../../auth/domain/auth_models.dart';
import '../../food_logging/domain/food_diary.dart';
import '../../food_logging/domain/private_food.dart';
import '../../food_logging/data/private_food_gateway.dart';
import '../domain/meal_names.dart';
import '../domain/nutrition_food.dart';
import 'nutrition_diary_controller.dart';
import 'recipe_draft.dart';

final ownedFoodListProvider = FutureProvider.autoDispose
    .family<List<OwnedFood>, int>((ref, generation) async {
      final session = ref.watch(
        authControllerProvider.select((a) => a.session),
      );
      final port = ref.watch(privateFoodPortProvider);
      final owner = session.userId;
      bool current() =>
          ref.mounted &&
          owner != null &&
          session.status == AuthStatus.signedInComplete &&
          identical(session, ref.read(authControllerProvider).session) &&
          ref.read(authenticationGatewayProvider).currentSession?.userId ==
              owner &&
          ref.read(nutritionAddControllerProvider).generation == generation;
      if (owner == null || port == null || !current()) {
        throw StateError('Phiên đã đổi.');
      }
      final foods = await port
          .listOwned(owner)
          .timeout(ref.read(nutritionDiaryTimeoutProvider));
      if (!current()) throw StateError('Phiên đã đổi.');
      return foods;
    });

final nutritionFoodGatewayProvider = Provider<NutritionFoodGateway?>(
  (ref) => null,
);
final nutritionPendingStoreProvider = Provider<NutritionPendingStore>(
  (ref) => MemoryNutritionPendingStore(),
);

/// The diary exposes lookup and explicit closure only. No execute capability.
enum DiaryRecovery { unknown, expired, closed, applied }

typedef DiaryRecoveryPort =
    Future<DiaryRecovery> Function({
      required String owner,
      required NutritionLogCommand pending,
      required NutritionPendingStore store,
      required bool Function() current,
      required bool closeExpired,
    });
final diaryRecoveryProvider = Provider<DiaryRecoveryPort?>((_) => null);

enum NutritionAddPhase {
  locked,
  unavailable,
  restoring,
  results,
  searching,
  searchFailed,
  saving,
  unknown,
  saved,
  queueFailed,
}

final class NutritionAddState {
  const NutritionAddState({
    required this.generation,
    required this.phase,
    this.query = '',
    this.foods = const [],
    this.shelfFood,
    this.hasMore = false,
    this.offset = 0,
    this.pending,
    this.canCloseExpired = false,
    this.receipt,
    this.confirmedMeal,
    this.message,
  });
  final int generation;
  final NutritionAddPhase phase;
  final String query;
  final List<NutritionFood> foods;

  // Only a fresh result from the current owner's gateway is selectable.
  // Keep this separate so opening a shelf never changes the catalog query or page.
  final NutritionFood? shelfFood;

  bool containsFood(NutritionFood food) =>
      identical(shelfFood, food) || foods.any((item) => identical(item, food));

  // Called only from editable states. A fresh choice ends any previous
  // save confirmation and must not inherit an unrelated search error.
  NutritionAddState withShelfFood(NutritionFood? food) => NutritionAddState(
    generation: generation,
    phase: NutritionAddPhase.results,
    query: query,
    foods: foods,
    shelfFood: food,
    hasMore: hasMore,
    offset: offset,
  );

  final bool hasMore;
  final int offset;
  final NutritionLogCommand? pending;
  final bool canCloseExpired;
  final NutritionLogReceipt? receipt;
  // The verified request owns the meal, even after restart or a day change.
  // Keep legacy numbered groups distinct from named meals and null snacks.
  final ({int? number, bool named})? confirmedMeal;
  final String? message;
}

final nutritionAddControllerProvider =
    NotifierProvider<NutritionAddController, NutritionAddState>(
      NutritionAddController.new,
    );

class NutritionAddController extends Notifier<NutritionAddState> {
  int _generation = 0;
  int _searchRequest = 0;
  bool _closed = false;
  bool _awaitingProfile = false;

  @override
  NutritionAddState build() {
    final subscription = ref
        .read(authenticationGatewayProvider)
        .sessionChanges
        .listen(
          (_) => _invalidate(),
          onError: (Object e, StackTrace s) => _invalidate(),
        );
    ref.onDispose(() {
      _closed = true;
      _generation++;
      unawaited(subscription.cancel());
    });
    ref.listen(authControllerProvider, (previous, next) {
      if (identical(previous?.session, next.session)) return;
      _awaitingProfile = false;
      _restart();
    });
    ref.listen(nutritionFoodGatewayProvider, (_, next) => _restart());
    ref.listen(diaryRecoveryProvider, (_, next) => _restart());
    ref.listen(nutritionPendingStoreProvider, (_, next) => _restart());
    Future.microtask(() {
      if (!_closed && ref.mounted) _restart();
    });
    return const NutritionAddState(
      generation: 0,
      phase: NutritionAddPhase.locked,
    );
  }

  String? get _owner {
    if (_closed || !ref.mounted || _awaitingProfile) return null;
    final auth = ref.read(authControllerProvider).session;
    return auth.status == AuthStatus.signedInComplete &&
            auth.userId != null &&
            ref.read(authenticationGatewayProvider).currentSession?.userId ==
                auth.userId
        ? auth.userId
        : null;
  }

  bool _current(int generation, String owner) =>
      !_closed && ref.mounted && generation == _generation && _owner == owner;
  bool get _editable =>
      state.phase == NutritionAddPhase.results ||
      state.phase == NutritionAddPhase.searchFailed ||
      state.phase == NutritionAddPhase.saved;

  void _invalidate() {
    if (_closed || !ref.mounted) return;
    _awaitingProfile = true;
    _generation++;
    _searchRequest++;
    state = NutritionAddState(
      generation: _generation,
      phase: NutritionAddPhase.locked,
    );
  }

  void _restart() {
    if (_closed || !ref.mounted) return;
    final generation = ++_generation;
    _searchRequest++;
    final owner = _owner;
    final gateway = ref.read(nutritionFoodGatewayProvider);
    state = NutritionAddState(
      generation: generation,
      phase: owner == null
          ? NutritionAddPhase.locked
          : gateway == null
          ? NutritionAddPhase.unavailable
          : NutritionAddPhase.restoring,
    );
    if (owner != null && gateway != null) {
      unawaited(_restore(generation, owner));
    }
  }

  Future<void> _restore(int generation, String owner) async {
    try {
      final pending = await ref.read(nutritionPendingStoreProvider).load(owner);
      if (!_current(generation, owner)) return;
      state = NutritionAddState(
        generation: generation,
        phase: pending == null
            ? NutritionAddPhase.results
            : NutritionAddPhase.unknown,
        pending: pending,
      );
    } on UnsupportedError {
      if (_current(generation, owner)) {
        state = NutritionAddState(
          generation: generation,
          phase: NutritionAddPhase.queueFailed,
          message:
              'Lưu nhật ký hiện hỗ trợ Android. Bạn vẫn có thể xem Today và Diary trên nền tảng này.',
        );
      }
    } catch (_) {
      if (_current(generation, owner)) {
        state = NutritionAddState(
          generation: generation,
          phase: NutritionAddPhase.queueFailed,
        );
      }
    }
  }

  Future<List<SavedRecipe>> loadRecipes(int generation) async {
    final owner = _owner;
    final store = ref.read(nutritionPendingStoreProvider);
    if (owner == null ||
        !_current(generation, owner) ||
        store is! RecipeStorage) {
      throw StateError('Recipe library unavailable');
    }
    final rows = await (store as RecipeStorage).readRecipes(owner);
    if (!_current(generation, owner)) throw StateError('Session changed');
    return [for (final e in rows.entries) SavedRecipe.decode(e.key, e.value)];
  }

  Future<void> saveRecipe(int generation, SavedRecipe recipe) async {
    final owner = _owner;
    final store = ref.read(nutritionPendingStoreProvider);
    if (owner == null ||
        !_current(generation, owner) ||
        !_editable ||
        store is! RecipeStorage) {
      throw StateError('Recipe library unavailable');
    }
    await (store as RecipeStorage).writeRecipe(
      owner,
      recipe.id,
      recipe.encode(),
    );
    if (!_current(generation, owner)) throw StateError('Session changed');
  }

  Future<T> _library<T>(
    int generation,
    Future<T> Function(FoodLibrary, String) action,
  ) async {
    final owner = _owner;
    final store = ref.read(nutritionPendingStoreProvider);
    if (owner == null ||
        !_current(generation, owner) ||
        store is! FoodLibrary) {
      throw StateError('Library unavailable');
    }
    final value = await action(store as FoodLibrary, owner);
    if (!_current(generation, owner)) throw StateError('Session changed');
    return value;
  }

  Future<List<ShelfItem>> shelf(int generation) =>
      _library(generation, (s, o) => s.shelf(o));

  Future<NutritionFood?> resolveShelfFood(
    int generation,
    ShelfItem item, {
    required bool Function() stillSelected,
  }) async {
    final owner = _owner;
    final gateway = ref.read(nutritionFoodGatewayProvider);
    if (owner == null ||
        gateway == null ||
        !_editable ||
        !_current(generation, owner)) {
      return null;
    }
    final initial = state;
    final request = ++_searchRequest;
    bool current() =>
        _current(generation, owner) &&
        request == _searchRequest &&
        identical(initial, state) &&
        stillSelected();
    final name = String.fromCharCodes(item.name.runes.take(120)).trim();
    if (name.isEmpty) return null;
    final timeout = ref.read(nutritionDiaryTimeoutProvider);
    final elapsed = Stopwatch()..start();
    for (var offset = 0; offset <= 500 && current(); offset += 20) {
      final remaining = timeout - elapsed.elapsed;
      if (remaining <= Duration.zero) throw TimeoutException('Food lookup');
      final page = await gateway
          .search(ownerId: owner, query: name, offset: offset)
          .timeout(remaining);
      if (!current()) return null;
      if (page.length > 21) throw StateError('Invalid search page.');
      final matches = page.where((food) => food.identity == item.identity);
      if (matches.isNotEmpty) {
        final food = matches.single;
        state = state.withShelfFood(food);
        return food;
      }
      if (page.length < 21) break;
    }
    return null;
  }

  void closeShelfFood(int generation) {
    if (_editable &&
        state.generation == generation &&
        state.shelfFood != null) {
      state = state.withShelfFood(null);
    }
  }

  Future<void> favorite(int generation, NutritionFood food, bool enabled) =>
      _library(generation, (s, o) {
        if (!_editable || !state.containsFood(food)) {
          throw StateError('Food changed');
        }
        return s.favorite(o, food, enabled);
      });

  Future<RecipeCursor?> cursor(int generation) =>
      _library(generation, (s, o) => s.cursor(o));
  Future<void> discard(int generation, RecipeCursor step) =>
      _library(generation, (s, o) {
        if (!_editable) throw StateError('Busy');
        return s.discard(o, step);
      });

  void retryQueue() => _restart();

  /// A warm M1 form may outlive the Review route. Never interrupt an in-flight
  /// manual send or read another account's journal on an old notification.
  void assistantJournalChanged(String owner) {
    if (_owner != owner || state.phase == NutritionAddPhase.saving) return;
    _restart();
  }

  void changeQuery(String value) {
    if (!_editable && state.phase != NutritionAddPhase.searching) return;
    _searchRequest++;
    state = NutritionAddState(
      generation: _generation,
      phase: NutritionAddPhase.results,
      query: value,
    );
  }

  Future<void> search({bool more = false}) async {
    final owner = _owner;
    final gateway = ref.read(nutritionFoodGatewayProvider);
    if (owner == null ||
        gateway == null ||
        !_editable ||
        (more && !state.hasMore)) {
      return;
    }
    final query = state.query.trim();
    if (query.runes.length > 120) return;
    final generation = _generation;
    final request = ++_searchRequest;
    final offset = more ? state.offset + 20 : 0;
    final previous = more ? state.foods : const <NutritionFood>[];
    state = NutritionAddState(
      generation: generation,
      phase: NutritionAddPhase.searching,
      query: query,
      foods: previous,
      offset: more ? state.offset : 0,
    );
    try {
      final result = await gateway
          .search(ownerId: owner, query: query, offset: offset)
          .timeout(ref.read(nutritionDiaryTimeoutProvider));
      if (!_current(generation, owner) || request != _searchRequest) return;
      if (result.length > 21) throw StateError('Invalid search page.');
      final combined = [...previous, ...result.take(20)];
      if (combined.map((food) => food.identity).toSet().length !=
          combined.length) {
        throw StateError('Search result changed; start a new search.');
      }
      state = NutritionAddState(
        generation: generation,
        phase: NutritionAddPhase.results,
        query: query,
        foods: List.unmodifiable(combined),
        offset: offset,
        hasMore: result.length == 21 && offset < 500,
      );
    } catch (_) {
      if (_current(generation, owner) && request == _searchRequest) {
        _searchRequest++;
        state = NutritionAddState(
          generation: generation,
          phase: NutritionAddPhase.searchFailed,
          query: query,
          message: 'Không tải được danh sách món. Hãy tìm lại.',
        );
      }
    }
  }

  /// One confirmation covers the displayed portion. Resolve every remaining
  /// ingredient before staging the first command. Each receipt advances the
  /// existing durable cursor, so a partial failure is never replayed as a meal.
  Future<void> addRecipePortion(
    int generation,
    RecipeCursor start, {
    required bool Function() active,
    required void Function(int) confirmed,
  }) async {
    final owner = _owner;
    if (owner == null ||
        !_current(generation, owner) ||
        !_editable ||
        !active()) {
      return;
    }
    final recipe = SavedRecipe.decode(start.id, start.payload);
    final checked = <NutritionFood>[];
    bool current() => _current(generation, owner) && active();
    if (start.index < 0 || start.index >= recipe.items.length) {
      throw const FormatException();
    }
    for (final item in recipe.items.skip(start.index)) {
      final food = await resolveShelfFood(generation, (
        identity: item.food.identity,
        name: item.food.name,
        favorite: false,
        recent: 0,
      ), stillSelected: active);
      if (!current()) return;
      if (food == null || !item.matches(food)) {
        throw const FormatException('Ingredient changed');
      }
      checked.add(food);
    }
    for (final (offset, food) in checked.indexed) {
      if (!current() || !_editable) return;
      final index = start.index + offset;
      final step = (
        id: start.id,
        payload: start.payload,
        day: start.day,
        meal: start.meal,
        index: index,
      );
      final amount = recipe.items[index].perServing(recipe.servings)!;
      state = state.withShelfFood(food);
      await save(
        food: food,
        date: start.day,
        grams: amount.decimal,
        mealNumber: start.meal == 0 ? null : start.meal,
        step: step,
      );
      if (!current() ||
          state.phase != NutritionAddPhase.saved ||
          state.receipt == null) {
        return;
      }
      confirmed(index + 1);
    }
  }

  Future<void> save({
    required NutritionFood food,
    required String date,
    required String grams,
    required int? mealNumber,
    bool usePortion = false,
    RecipeCursor? step,
  }) async {
    final owner = _owner;
    if (owner == null || !_editable || !state.containsFood(food)) {
      return;
    }
    final generation = _generation;
    final NutritionLogCommand command;
    try {
      validateDiaryDate(date, ref.read(nutritionDiaryCalendarProvider)());
      command = NutritionLogCommand(
        key: nutritionUuid(),
        foodId: food.id,
        kind: food.kind,
        date: date,
        grams: FoodAmount.grams(grams),
        mealNumber: mealNumberForNewLog(mealNumber),
        namedMeal: true,
        foodName: food.name,
        portionId: usePortion ? food.portionId : null,
      );
      if (step != null) {
        final recipe = SavedRecipe.decode(step.id, step.payload);
        final item = recipe.items[step.index];
        if (step.day != date ||
            step.meal != (mealNumber ?? 0) ||
            !item.matches(food) ||
            item.perServing(recipe.servings)!.units != command.grams.units ||
            usePortion) {
          throw const FormatException();
        }
      }
      if (usePortion && food.portionId == null) throw const FormatException();
    } catch (_) {
      state = NutritionAddState(
        generation: generation,
        phase: NutritionAddPhase.results,
        query: state.query,
        foods: state.foods,
        shelfFood: state.shelfFood,
        hasMore: state.hasMore,
        offset: state.offset,
        message:
            'Kiểm tra ngày, bữa và lượng ăn (trên 0 đến 5000 g, tối đa 4 số lẻ).',
      );
      return;
    }
    _searchRequest++;
    state = NutritionAddState(
      generation: generation,
      phase: NutritionAddPhase.saving,
      pending: command,
    );
    try {
      // Persist before transmission; failure never falls back to an untracked write.
      final store = ref.read(nutritionPendingStoreProvider);
      if (step == null) {
        await store.save(owner, command);
      } else {
        await (store as FoodLibrary).stage(owner, command, step);
      }
    } catch (_) {
      if (_current(generation, owner)) {
        state = NutritionAddState(
          generation: generation,
          phase: NutritionAddPhase.queueFailed,
        );
      }
      return;
    }
    if (_current(generation, owner)) await _execute(generation, owner, command);
  }

  Future<void> checkAssistant(
    NutritionLogCommand shown, {
    bool closeExpired = false,
  }) async {
    final owner = _owner, port = ref.read(diaryRecoveryProvider);
    if (owner == null ||
        port == null ||
        !shown.assistant ||
        state.phase != NutritionAddPhase.unknown ||
        !identical(shown, state.pending) ||
        (closeExpired && !state.canCloseExpired)) {
      return;
    }
    final generation = _generation,
        store = ref.read(nutritionPendingStoreProvider);
    bool current() =>
        _current(generation, owner) &&
        identical(port, ref.read(diaryRecoveryProvider)) &&
        identical(store, ref.read(nutritionPendingStoreProvider));
    state = NutritionAddState(
      generation: generation,
      phase: NutritionAddPhase.saving,
      pending: shown,
    );
    var result = DiaryRecovery.unknown;
    try {
      result = await port(
        owner: owner,
        pending: shown,
        store: store,
        current: current,
        closeExpired: closeExpired,
      );
    } catch (_) {
      /* Keep the journal. No retry or fallback write. */
    }
    if (!_current(generation, owner)) return;
    if (!current()) {
      _restart();
      return;
    }
    if (result == DiaryRecovery.applied || result == DiaryRecovery.closed) {
      if (result == DiaryRecovery.applied) {
        unawaited(
          ref
              .read(nutritionDiaryControllerProvider.notifier)
              .selectDate(shown.date),
        );
      }
      await _restore(generation, owner);
      if (current() && state.phase == NutritionAddPhase.results) {
        state = NutritionAddState(
          generation: generation,
          phase: NutritionAddPhase.results,
          message: result == DiaryRecovery.applied
              ? 'Đã đối chiếu biên nhận. Kiểm tra Nhật ký và tải lại Tổng kết.'
              : 'Đã đóng yêu cầu hết hạn. Không ghi món mới.',
        );
      }
      return;
    }
    if (result == DiaryRecovery.unknown) {
      await _restore(generation, owner);
      if (!current() ||
          state.phase != NutritionAddPhase.unknown ||
          state.pending?.key != shown.key) {
        return;
      }
    }
    final expired = result == DiaryRecovery.expired;
    state = NutritionAddState(
      generation: generation,
      phase: NutritionAddPhase.unknown,
      pending: expired ? shown : state.pending,
      canCloseExpired: expired,
      message: expired
          ? 'Yêu cầu đã hết hạn và chưa ghi. Bạn có thể đóng yêu cầu này.'
          : 'Chưa xác minh được biên nhận. Không gửi lại.',
    );
  }

  Future<void> retryPending() async {
    final owner = _owner;
    final command = state.pending;
    if (owner == null ||
        command == null ||
        command.assistant ||
        state.phase != NutritionAddPhase.unknown) {
      return;
    }
    state = NutritionAddState(
      generation: _generation,
      phase: NutritionAddPhase.saving,
      pending: command,
    );
    final generation = _generation;
    try {
      await ref.read(nutritionPendingStoreProvider).save(owner, command);
    } catch (_) {
      _unknown(generation, owner, command);
      return;
    }
    if (_current(generation, owner)) {
      await _execute(generation, owner, command, recovering: true);
    }
  }

  Future<void> _execute(
    int generation,
    String owner,
    NutritionLogCommand command, {
    bool recovering = false,
  }) async {
    final store = ref.read(nutritionPendingStoreProvider);
    final gateway = ref.read(nutritionFoodGatewayProvider)!;
    try {
      final receipt = await gateway
          .log(ownerId: owner, command: command)
          .timeout(ref.read(nutritionDiaryTimeoutProvider));
      if (!_current(generation, owner)) return;
      await rememberMeal(store, owner, command, receipt);
      if (!_current(generation, owner)) return;
      if (store is FoodLibrary) {
        await (store as FoodLibrary).finish(owner, command);
      } else {
        await store.remove(owner, command.key);
      }
      if (!_current(generation, owner)) return;
      state = NutritionAddState(
        generation: generation,
        phase: NutritionAddPhase.saved,
        receipt: receipt,
        confirmedMeal: (number: command.mealNumber, named: command.namedMeal),
      );
      unawaited(
        ref
            .read(nutritionDiaryControllerProvider.notifier)
            .selectDate(command.date),
      );
    } on NutritionLogRejected {
      if (!_current(generation, owner)) return;
      if (recovering) {
        // A rejected retry does not establish that the earlier attempt failed.
        _unknown(generation, owner, command);
        return;
      }
      try {
        await store.remove(owner, command.key);
        if (!_current(generation, owner)) return;
        state = NutritionAddState(
          generation: generation,
          phase: NutritionAddPhase.results,
          message:
              'Máy chủ từ chối mục ăn. Hãy tìm và chọn món lại; chưa ghi dữ liệu.',
        );
      } catch (_) {
        _unknown(generation, owner, command);
      }
    } catch (_) {
      _unknown(generation, owner, command);
    }
  }

  void _unknown(int generation, String owner, NutritionLogCommand command) {
    if (_current(generation, owner)) {
      state = NutritionAddState(
        generation: generation,
        phase: NutritionAddPhase.unknown,
        pending: command,
      );
    }
  }
}
