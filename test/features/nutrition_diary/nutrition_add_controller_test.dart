import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/food_logging/domain/food_diary.dart';
import 'package:noura/features/nutrition_diary/application/nutrition_add_controller.dart';
import 'package:noura/features/nutrition_diary/application/nutrition_diary_controller.dart';
import 'package:noura/features/nutrition_diary/domain/nutrition_food.dart';

import '../../helpers/auth_fakes.dart';

const foodId = '10000000-0000-4000-8000-000000000001';
const receiptId = '20000000-0000-4000-8000-000000000001';
NutritionFood testFood([String id = foodId]) => NutritionFood(
  id: id,
  kind: 'user',
  name: 'Món kiểm thử',
  estimated: false,
  per100g: FoodNutrition({
    'kcal': '100.1',
    'protein': '10',
    'carb': '20',
    'fat': '1',
  }),
);

class AddGateway implements NutritionFoodGateway {
  FutureOr<List<NutritionFood>> Function(String query, int offset) respond =
      (_, offset) => [testFood()];
  FutureOr<NutritionLogReceipt> Function(NutritionLogCommand) write = (_) =>
      const NutritionLogReceipt(receiptId, 1, false);
  final searches = <({String owner, String query, int offset})>[];
  final writes = <({String owner, NutritionLogCommand command})>[];
  @override
  Future<List<NutritionFood>> search({
    required String ownerId,
    required String query,
    required int offset,
  }) async {
    searches.add((owner: ownerId, query: query, offset: offset));
    return respond(query, offset);
  }

  @override
  Future<NutritionLogReceipt> log({
    required String ownerId,
    required NutritionLogCommand command,
  }) async {
    writes.add((owner: ownerId, command: command));
    return write(command);
  }
}

class BrokenStore implements NutritionPendingStore {
  bool failLoad = false;
  bool failSave = false;
  bool failRemove = false;
  bool removeThenFail = false;
  final memory = MemoryNutritionPendingStore();
  @override
  Future<NutritionLogCommand?> load(String owner) async {
    if (failLoad) throw StateError('Synthetic store failure');
    return memory.load(owner);
  }

  @override
  Future<void> save(String owner, NutritionLogCommand command) async {
    if (failSave) throw StateError('Synthetic store failure');
    await memory.save(owner, command);
  }

  @override
  Future<void> remove(String owner, String key) async {
    if (removeThenFail) {
      await memory.remove(owner, key);
      throw StateError('Synthetic ambiguous cleanup');
    }
    if (failRemove) throw StateError('Synthetic store failure');
    await memory.remove(owner, key);
  }
}

Future<void> flushAdd() async {
  for (var i = 0; i < 6; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late FakeAuthenticationGateway auth;
  late AddGateway gateway;
  late ProviderContainer container;
  late BrokenStore store;
  ProviderContainer create({Duration timeout = const Duration(seconds: 15)}) {
    container = ProviderContainer(
      overrides: [
        authenticationGatewayProvider.overrideWithValue(auth),
        nutritionFoodGatewayProvider.overrideWithValue(gateway),
        nutritionPendingStoreProvider.overrideWithValue(store),
        nutritionDiaryClockProvider.overrideWithValue(
          () => DateTime(2026, 11, 29),
        ),
        nutritionDiaryTimeoutProvider.overrideWithValue(timeout),
      ],
    );
    container.listen(nutritionAddControllerProvider, (_, next) {});
    return container;
  }

  NutritionAddController ctrl() =>
      container.read(nutritionAddControllerProvider.notifier);
  NutritionAddState view() => container.read(nutritionAddControllerProvider);
  Future<void> find() async {
    await flushAdd();
    ctrl().changeQuery('com');
    await ctrl().search();
  }

  Future<void> save({String grams = '100', String date = '2026-11-29'}) =>
      ctrl().save(
        food: view().foods.first,
        date: date,
        grams: grams,
        mealNumber: 1,
      );

  setUp(() {
    auth = FakeAuthenticationGateway(
      session: const AuthUserSession(userId: 'owner-a'),
      onboardingComplete: true,
    );
    gateway = AddGateway();
    store = BrokenStore();
  });
  tearDown(() async {
    container.dispose();
    await auth.dispose();
  });

  test(
    'only confirms a selected result and refreshes diary context after receipt',
    () async {
      create();
      await find();
      await save();
      expect(gateway.writes, hasLength(1));
      expect(gateway.writes.single.owner, 'owner-a');
      expect(gateway.writes.single.command.grams.decimal, '100.0000');
      expect(view().phase, NutritionAddPhase.saved);
      expect(await store.load('owner-a'), isNull);
      expect(
        container.read(nutritionDiaryControllerProvider).date,
        '2026-11-29',
      );
    },
  );
  test(
    'old snack selections create snack logs, pending replays retain the original payload',
    () async {
      create();
      await find();
      await ctrl().save(
        food: view().foods.first,
        date: '2026-11-29',
        grams: '75',
        mealNumber: 8,
      );
      expect(gateway.writes.single.command.mealNumber, isNull);
      container.dispose();
      final old = NutritionLogCommand.fromJson({
        ...gateway.writes.single.command.toJson(),
        'key': nutritionUuid(),
        'meal_number': 8,
      });
      await store.save('owner-a', old);
      create();
      await flushAdd();
      expect(view().pending!.mealNumber, 8);
      await ctrl().retryPending();
      expect(gateway.writes, hasLength(2));
      expect(gateway.writes.last.command.toJson(), old.toJson());
    },
  );
  test('no write before confirm and validates amount/date/meal', () async {
    create();
    await find();
    expect(gateway.writes, isEmpty);
    for (final grams in ['0', '-1', '5000.0001', '1e2', '1.00001', '1,5']) {
      await save(grams: grams);
      expect(view().message, isNotNull);
    }
    await save(date: '2026-11-30');
    await save(date: '2025-11-28');
    await ctrl().save(
      food: testFood(),
      date: '2026-11-29',
      grams: '100',
      mealNumber: 1,
    );
    expect(gateway.writes, isEmpty);
  });
  test('accepts 365th local date and exact gram boundary', () async {
    create();
    await find();
    await save(date: '2025-11-29', grams: '5000');
    expect(view().phase, NutritionAddPhase.saved);
  });
  test('pending request is durable before gateway gets it', () async {
    create();
    await find();
    gateway.write = (command) async {
      expect((await store.load('owner-a'))!.toJson(), command.toJson());
      return const NutritionLogReceipt(receiptId, 1, false);
    };
    await save();
    expect(view().phase, NutritionAddPhase.saved);
  });
  test(
    'unknown result locks editing; explicit retry retains exact key/payload',
    () async {
      create();
      await find();
      gateway.write = (_) => throw TimeoutException('Synthetic');
      await save();
      final command = view().pending!;
      expect(view().phase, NutritionAddPhase.unknown);
      ctrl().changeQuery('other');
      await ctrl().search();
      expect(view().pending, same(command));
      gateway.write = (_) => const NutritionLogReceipt(receiptId, 1, true);
      await ctrl().retryPending();
      expect(gateway.writes, hasLength(2));
      expect(
        gateway.writes[1].command.toJson(),
        gateway.writes[0].command.toJson(),
      );
      expect(view().receipt!.replayed, isTrue);
    },
  );
  test('restart restores pending without automatically resubmitting', () async {
    create();
    await find();
    gateway.write = (_) => throw StateError('Unknown transport');
    await save();
    final key = view().pending!.key;
    container.dispose();
    create();
    await flushAdd();
    expect(view().phase, NutritionAddPhase.unknown);
    expect(view().pending!.key, key);
    expect(gateway.writes, hasLength(1));
  });
  test(
    'known rejection clears pending and requires fresh food selection',
    () async {
      create();
      await find();
      gateway.write = (_) => throw const NutritionLogRejected();
      await save();
      expect(view().phase, NutritionAddPhase.results);
      expect(view().foods, isEmpty);
      expect(await store.load('owner-a'), isNull);
    },
  );
  test(
    'queue failures block untracked writes and recover by checking queue',
    () async {
      store.failLoad = true;
      create();
      await flushAdd();
      expect(view().phase, NutritionAddPhase.queueFailed);
      expect(gateway.writes, isEmpty);
      store.failLoad = false;
      ctrl().retryQueue();
      await find();
      store.failSave = true;
      await save();
      expect(view().phase, NutritionAddPhase.queueFailed);
      expect(gateway.writes, isEmpty);
    },
  );
  test('receipt cleanup failure preserves same request for replay', () async {
    create();
    await find();
    store.failRemove = true;
    await save();
    expect(view().phase, NutritionAddPhase.unknown);
    expect(await store.load('owner-a'), isNotNull);
  });
  test('8026 ignores a late shelf response after account switch', () async {
    create();
    await find();
    final delayed = Completer<List<NutritionFood>>();
    gateway.respond = (_, _) => delayed.future;
    final original = testFood();
    final lookup = ctrl().resolveShelfFood(view().generation, (
      identity: original.identity,
      name: original.name,
      favorite: true,
      recent: 0,
    ), stillSelected: () => true);
    auth.emit(const AuthUserSession(userId: 'owner-b'));
    await flushAdd();
    delayed.complete([original]);
    expect(await lookup, isNull);
    expect(view().shelfFood, isNull);
    await ctrl().save(
      food: original,
      date: '2026-11-29',
      grams: '80',
      mealNumber: 1,
    );
    expect(gateway.writes, isEmpty);
  });

  test(
    '8026 only the fresh selected identity can be logged, even on a later page',
    () async {
      create();
      await find();
      final prior = view().foods;
      final target = testFood('30000000-0000-4000-8000-000000000005');
      gateway.respond = (_, offset) => offset == 0
          ? [for (var i = 0; i < 21; i++) testFood(nutritionUuid())]
          : [target];
      final selection = await ctrl().resolveShelfFood(view().generation, (
        identity: target.identity,
        name: target.name,
        favorite: false,
        recent: 1,
      ), stillSelected: () => true);
      expect(selection, same(target));
      expect(gateway.searches.last.offset, 20);
      expect(view().foods, same(prior));
      expect(view().query, 'com');
      ctrl().closeShelfFood(view().generation);
      expect(view().shelfFood, isNull);
      await ctrl().save(
        food: target,
        date: '2026-11-29',
        grams: '80',
        mealNumber: 1,
      );
      expect(gateway.writes, isEmpty);
    },
  );

  test('late old search and late page cannot replace a new query', () async {
    create();
    await flushAdd();
    final lateResult = Completer<List<NutritionFood>>();
    gateway.respond = (query, offset) =>
        query == 'old' ? lateResult.future : [testFood()];
    ctrl().changeQuery('old');
    final old = ctrl().search();
    ctrl().changeQuery('new');
    await ctrl().search();
    lateResult.complete([testFood('10000000-0000-4000-8000-000000000002')]);
    await old;
    expect(view().query, 'new');
    expect(view().foods.single.id, foodId);
  });
  test('pagination advances 20 and rejects overlapping pages', () async {
    create();
    await flushAdd();
    gateway.respond = (q, offset) => [
      for (var i = 0; i < 21; i++)
        testFood('10000000-0000-4000-8000-${i.toString().padLeft(12, '0')}'),
    ];
    await ctrl().search();
    expect(view().foods, hasLength(20));
    expect(view().hasMore, isTrue);
    await ctrl().search(more: true);
    expect(gateway.searches.last.offset, 20);
    expect(view().phase, NutritionAddPhase.searchFailed);
    expect(view().foods, isEmpty);
  });
  test(
    'raw auth clears search and pending immediately; no cross-owner retry',
    () async {
      create();
      await find();
      gateway.write = (_) => throw StateError('Unknown');
      await save();
      final generation = view().generation;
      auth.emit(const AuthUserSession(userId: 'owner-b'));
      await flushAdd();
      expect(view().generation, greaterThan(generation));
      expect(view().foods, isEmpty);
      expect(view().pending, isNull);
      await ctrl().retryPending();
      expect(gateway.writes, hasLength(1));
      auth.emit(const AuthUserSession(userId: 'owner-a'));
      await flushAdd();
      expect(view().phase, NutritionAddPhase.unknown);
    },
  );
  test(
    'timeout keeps one pending request and ignores late successful response',
    () async {
      create(timeout: const Duration(milliseconds: 10));
      await find();
      final lateReceipt = Completer<NutritionLogReceipt>();
      gateway.write = (_) => lateReceipt.future;
      await save();
      expect(view().phase, NutritionAddPhase.unknown);
      lateReceipt.complete(const NutritionLogReceipt(receiptId, 1, false));
      await flushAdd();
      expect(view().phase, NutritionAddPhase.unknown);
      expect(await store.load('owner-a'), isNotNull);
    },
  );
  test('rejected retry cannot clear original ambiguous operation', () async {
    create();
    await find();
    gateway.write = (_) => throw TimeoutException('Synthetic');
    await save();
    final key = view().pending!.key;
    gateway.write = (_) => throw const NutritionLogRejected();
    await ctrl().retryPending();
    expect(view().phase, NutritionAddPhase.unknown);
    expect(view().pending!.key, key);
    expect((await store.load('owner-a'))!.key, key);
  });

  test(
    'retry re-persists after ambiguous cleanup removed durable row',
    () async {
      create();
      await find();
      store.removeThenFail = true;
      await save();
      expect(view().phase, NutritionAddPhase.unknown);
      expect(await store.load('owner-a'), isNull);
      store.removeThenFail = false;
      gateway.write = (command) async {
        expect((await store.load('owner-a'))!.toJson(), command.toJson());
        return const NutritionLogReceipt(receiptId, 1, true);
      };
      await ctrl().retryPending();
      expect(view().phase, NutritionAddPhase.saved);
    },
  );

  test('parallel confirm calls dispatch once', () async {
    create();
    await find();
    final food = view().foods.first;
    await Future.wait([
      for (var i = 0; i < 3; i++)
        ctrl().save(
          food: food,
          date: '2026-11-29',
          grams: '100',
          mealNumber: 1,
        ),
    ]);
    expect(gateway.writes, hasLength(1));
  });
}
