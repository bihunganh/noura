import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/application/auth_controller.dart';
import '../../auth/domain/auth_models.dart';
import '../../food_logging/domain/food_diary.dart';
import '../domain/nutrition_food.dart';
import 'nutrition_diary_controller.dart';

final nutritionFoodGatewayProvider = Provider<NutritionFoodGateway?>(
  (ref) => null,
);
final nutritionPendingStoreProvider = Provider<NutritionPendingStore>(
  (ref) => MemoryNutritionPendingStore(),
);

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
    this.hasMore = false,
    this.offset = 0,
    this.pending,
    this.receipt,
    this.message,
  });
  final int generation;
  final NutritionAddPhase phase;
  final String query;
  final List<NutritionFood> foods;
  final bool hasMore;
  final int offset;
  final NutritionLogCommand? pending;
  final NutritionLogReceipt? receipt;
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

  void retryQueue() => _restart();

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

  Future<void> save({
    required NutritionFood food,
    required String date,
    required String grams,
    required int? mealNumber,
    bool usePortion = false,
  }) async {
    final owner = _owner;
    if (owner == null ||
        !_editable ||
        !state.foods.any((item) => identical(item, food))) {
      return;
    }
    final generation = _generation;
    final NutritionLogCommand command;
    try {
      validateDiaryDate(date, ref.read(nutritionDiaryClockProvider)());
      command = NutritionLogCommand(
        key: nutritionUuid(),
        foodId: food.id,
        kind: food.kind,
        date: date,
        grams: FoodAmount.grams(grams),
        mealNumber: mealNumber,
        foodName: food.name,
        portionId: usePortion ? food.portionId : null,
      );
      if (usePortion && food.portionId == null) throw const FormatException();
    } catch (_) {
      state = NutritionAddState(
        generation: generation,
        phase: NutritionAddPhase.results,
        query: state.query,
        foods: state.foods,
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
      await ref.read(nutritionPendingStoreProvider).save(owner, command);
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

  Future<void> retryPending() async {
    final owner = _owner;
    final command = state.pending;
    if (owner == null ||
        command == null ||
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
      await store.remove(owner, command.key);
      if (!_current(generation, owner)) return;
      state = NutritionAddState(
        generation: generation,
        phase: NutritionAddPhase.saved,
        receipt: receipt,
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
