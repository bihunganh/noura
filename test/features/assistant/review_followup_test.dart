import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/assistant/application/action_coordinator.dart';
import 'package:noura/features/assistant/application/food_action.dart';
import 'package:noura/features/assistant/application/food_refresh.dart';
import 'package:noura/features/assistant/application/food_search.dart';
import 'package:noura/features/assistant/data/diary_recovery.dart';
import 'package:noura/features/assistant/domain/assistant_action.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/nutrition_diary/application/nutrition_add_controller.dart';
import 'package:noura/features/nutrition_diary/application/nutrition_diary_controller.dart';
import 'package:noura/features/nutrition_diary/domain/nutrition_food.dart';

import '../../helpers/auth_fakes.dart';
import '../nutrition_diary/nutrition_add_controller_test.dart'
    show AddGateway, BrokenStore, flushAdd, testFood;
import 'food_action_test.dart' show clock, catalog, FakeGateway;
import 'food_recovery_test.dart' show pending, RecoveryFake;

class DiskFailure extends BrokenStore {
  DiskFailure(this.commit);
  final bool commit;
  @override
  Future<void> save(String owner, NutritionLogCommand c) async {
    if (commit) {
      await super.save(owner, c);
    }
    throw StateError('disk');
  }
}

FoodInput food() => FoodInput(
  query: 'com trang',
  quantity: '150',
  day: '2026-12-12',
  meal: 2,
  today: clock,
);

void main() {
  test(
    'Warm M1 observes M5 timeout before any manual attempt and resolves once',
    () async {
      final auth = FakeAuthenticationGateway(
        session: const AuthUserSession(userId: 'owner-a'),
        onboardingComplete: true,
      );
      final store = MemoryNutritionPendingStore(),
          manual = AddGateway(),
          server = RecoveryFake()..lose = true;
      final app = ProviderContainer(
        overrides: [
          authenticationGatewayProvider.overrideWithValue(auth),
          nutritionFoodGatewayProvider.overrideWithValue(manual),
          nutritionPendingStoreProvider.overrideWithValue(store),
          nutritionDiaryClockProvider.overrideWithValue(() => clock),
          diaryRecoveryProvider.overrideWithValue(
            diaryRecovery((_, _) => server),
          ),
        ],
      );
      addTearDown(() async {
        app.dispose();
        await auth.dispose();
      });
      app.listen(nutritionAddControllerProvider, (_, _) {});
      await flushAdd();
      final ctrl = app.read(nutritionAddControllerProvider.notifier);
      NutritionAddState state() => app.read(nutritionAddControllerProvider);
      expect(state().phase, NutritionAddPhase.results);
      final foodActions = FoodActions(
        owner: 'owner-a',
        current: () => true,
        store: store,
        gateway: server,
        now: () => clock,
        nextKey: nutritionUuid,
        onJournalChanged: () => ctrl.assistantJournalChanged('owner-a'),
      );
      final act = ActionCoordinator(
        () => true,
        (v) => foodActions.prepare(v as FoodInput, catalog),
      );
      await act.review(food());
      await act.confirm(act.preview!, warningsAccepted: true);
      await flushAdd();
      expect(state().phase, NutritionAddPhase.unknown);
      final command = state().pending!;
      expect(command.assistant, true);
      server.response = FoodRecovery.applied(server.receipts[command.key]!);
      await ctrl.checkAssistant(command);
      expect(state().phase, NutritionAddPhase.results);
      expect(manual.writes, isEmpty);
      expect(server.calls, 1);
      expect(await store.load('owner-a'), isNull);
    },
  );
  for (final changed in [true, false]) {
    test(
      'Lookahead mismatch rejects changed or truncated page $changed',
      () async {
        final g = AddGateway();
        final first = [
          for (var i = 0; i < 20; i++) testFood(nutritionUuid()),
          catalog,
        ];
        g.respond = (_, offset) => offset == 0
            ? first
            : changed
            ? [testFood(nutritionUuid())]
            : [];
        await expectLater(
          findCatalogFoods(
            input: food(),
            owner: 'A',
            source: g,
            current: () => true,
          ),
          throwsA(isA<IncompleteFoodSearch>()),
        );
      },
    );
  }

  for (final branch in [
    'applied',
    'unknown',
    'expired',
    'switch',
    'same account',
    'double',
    'closed',
    'timeout',
  ]) {
    test('M1 recovery without Review, mic or writer · $branch', () async {
      final auth = FakeAuthenticationGateway(
        session: const AuthUserSession(userId: 'owner-a'),
        onboardingComplete: true,
      );
      final store = MemoryNutritionPendingStore(),
          cmd = pending(),
          manual = AddGateway(),
          api = RecoveryFake();
      await store.save('owner-a', cmd);
      final app = ProviderContainer(
        overrides: [
          authenticationGatewayProvider.overrideWithValue(auth),
          nutritionFoodGatewayProvider.overrideWithValue(manual),
          nutritionPendingStoreProvider.overrideWithValue(store),
          nutritionDiaryClockProvider.overrideWithValue(() => clock),
          diaryRecoveryProvider.overrideWithValue(
            diaryRecovery((owner, current) {
              expect(owner, 'owner-a');
              return api;
            }),
          ),
        ],
      );
      addTearDown(() async {
        app.dispose();
        await auth.dispose();
      });
      app.listen(nutritionAddControllerProvider, (_, _) {});
      await flushAdd();
      NutritionAddState state() => app.read(nutritionAddControllerProvider);
      final controller = app.read(nutritionAddControllerProvider.notifier);
      expect(state().phase, NutritionAddPhase.unknown);
      await controller.retryPending();
      await controller.checkAssistant(cmd, closeExpired: true);
      expect(api.reads, 0);
      api.response = FoodRecovery.applied(
        NutritionLogReceipt(nutritionUuid(), 1, true),
      );
      if (['expired', 'closed'].contains(branch)) {
        api.response = const FoodRecovery.expired();
      }
      if (branch == 'unknown') {
        api.response = const FoodRecovery.unknown();
      }
      if (branch == 'timeout') {
        api.beforeReply = () async => throw TimeoutException('lost');
      }
      final block = Completer<void>();
      if (['switch', 'same account'].contains(branch)) {
        api.beforeReply = () => block.future;
      }
      final op = controller.checkAssistant(cmd);
      if (branch == 'double') {
        await controller.checkAssistant(cmd);
      }
      if (['switch', 'same account'].contains(branch)) {
        await flushAdd();
        auth.emit(
          AuthUserSession(userId: branch == 'switch' ? 'owner-b' : 'owner-a'),
        );
        await flushAdd();
        block.complete();
      }
      await op;
      await flushAdd();
      expect(api.reads, 1);
      if (branch == 'switch') {
        expect(state().pending, isNull);
      }
      if (['closed', 'expired'].contains(branch)) {
        expect(state().canCloseExpired, true);
        expect(api.closes, 0);
        if (branch == 'closed') {
          api.response = const FoodRecovery.closed();
          await controller.checkAssistant(state().pending!, closeExpired: true);
          expect(api.closes, 1);
        }
      }
      if (['applied', 'double', 'closed'].contains(branch)) {
        expect(await store.load('owner-a'), isNull);
        expect(state().phase, NutritionAddPhase.results);
      } else {
        expect(await store.load('owner-a'), same(cmd));
      }
      expect(manual.writes, isEmpty);
      expect(api.calls, 0);
    });
  }
  for (final commit in [true, false]) {
    test('Store error · did local save commit $commit', () async {
      final server = FakeGateway(), store = DiskFailure(commit);
      final service = FoodActions(
        owner: 'A',
        current: () => true,
        store: store,
        gateway: server,
        now: () => clock,
        nextKey: nutritionUuid,
      );
      final act = ActionCoordinator(
        () => true,
        (v) => service.prepare(v as FoodInput, catalog),
      );
      await act.review(food());
      await act.confirm(act.preview!, warningsAccepted: true);
      expect(server.calls, 0);
      expect(act.stage, commit ? ActionStage.unknown : ActionStage.rejected);
      expect(await store.load('A'), commit ? isNotNull : isNull);
    });
  }
  for (final scenario in ['form disposed', 'diary offline', 'owner switched']) {
    test('Receipt refresh independent of form · $scenario', () async {
      final server = FakeGateway(),
          store = MemoryNutritionPendingStore(),
          diary = Completer<void>();
      var current = true, refreshes = 0, form = true;
      late Future<void> refresh;
      final service = FoodActions(
        owner: 'A',
        current: () => current && form,
        store: store,
        gateway: server,
        now: () => clock,
        nextKey: nutritionUuid,
        onReceipt: (date) {
          expect(date, '2026-12-12');
          refresh = refreshAfterFood(
            current: () => current,
            diary: () => diary.future,
            review: () async {
              refreshes++;
            },
          );
        },
      );
      final act = ActionCoordinator(
        () => form,
        (v) => service.prepare(v as FoodInput, catalog),
      );
      await act.review(food());
      await act.confirm(act.preview!, warningsAccepted: true);
      act.revoke();
      form = false;
      if (scenario == 'owner switched') {
        current = false;
      }
      if (scenario == 'diary offline') {
        diary.completeError(StateError('offline'));
      } else {
        diary.complete();
      }
      await refresh;
      expect(refreshes, current ? 1 : 0);
      expect(server.calls, 1);
      expect(await store.load('A'), isNull);
    });
  }
  test('Lookahead reaches page two after twenty personal results', () async {
    final g = AddGateway();
    final all = [
      for (var i = 0; i < 20; i++) testFood(nutritionUuid()),
      catalog,
    ];
    g.respond = (_, offset) => all.skip(offset).take(21).toList();
    expect(
      await findCatalogFoods(
        input: food(),
        owner: 'A',
        source: g,
        current: () => true,
      ),
      [catalog],
    );
    expect(g.searches.map((e) => e.offset), [0, 20]);
    g.respond = (_, offset) => all;
    await expectLater(
      findCatalogFoods(
        input: food(),
        owner: 'A',
        source: g,
        current: () => true,
      ),
      throwsA(isA<IncompleteFoodSearch>()),
    );
  });
}
