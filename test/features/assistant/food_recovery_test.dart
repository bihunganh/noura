import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/assistant/application/food_action.dart';
import 'package:noura/features/assistant/application/action_coordinator.dart';
import 'package:noura/features/assistant/data/food_preview_gateway.dart';
import 'package:noura/features/assistant/domain/assistant_action.dart';
import 'package:noura/features/food_logging/domain/food_diary.dart';
import 'package:noura/features/nutrition_diary/domain/nutrition_food.dart';
import 'food_action_test.dart' show FakeGateway, catalog, clock;

class RecoveryFake extends FakeGateway implements FoodRecoveryGateway {
  int reads = 0, closes = 0;
  FoodRecovery response = const FoodRecovery.unknown();
  Future<void> Function()? beforeReply;
  @override
  Future<FoodRecovery> resolve(
    NutritionLogCommand command, {
    required bool closeExpired,
  }) async {
    reads++;
    if (closeExpired) {
      closes++;
    }
    await beforeReply?.call();
    return response;
  }
}

NutritionLogCommand pending() => NutritionLogCommand(
  key: nutritionUuid(),
  kind: 'catalog',
  foodId: catalog.id,
  foodName: catalog.name,
  assistant: true,
  date: '2026-12-12',
  grams: FoodAmount.grams('150'),
  mealNumber: 2,
);
Map<String, dynamic> payload(NutritionLogCommand c, String status) => {
  'status': status,
  'key': c.key,
  'food': c.foodId,
  'day': c.date,
  'grams': c.grams.decimal,
  'meal': '2',
  if (status == 'applied') ...{
    'result_version': 1,
    'resource_id': nutritionUuid(),
    'replayed': true,
  },
};

void main() {
  for (final field in [
    'key',
    'food',
    'day',
    'grams',
    'meal',
    'status',
    'extra',
    'resource_id',
    'result_version',
    'replayed',
  ]) {
    test('Receipt refuses invalid $field', () {
      final c = pending(), r = payload(c, 'applied');
      r[field] = field == 'replayed' ? false : 'bad';
      expect(() => decodeFoodRecovery(c, r), throwsFormatException);
    });
  }
  test(
    'A confirmation requires a complete receipt, lookup alone can report closure',
    () {
      final c = pending();
      final receipt = payload(c, 'applied')..['replayed'] = false;
      expect(
        decodeFoodRecovery(c, receipt, confirmation: true).stage,
        FoodRecoveryStage.applied,
      );
      for (final state in [
        'unknown',
        'expired_unapplied',
        'closed_unapplied',
      ]) {
        final r = payload(c, state);
        expect(
          () => decodeFoodRecovery(c, r, confirmation: true),
          throwsFormatException,
        );
        expect(decodeFoodRecovery(c, r).receipt, isNull);
        expect(
          () => decodeFoodRecovery(c, r..['resource_id'] = nutritionUuid()),
          throwsFormatException,
        );
      }
    },
  );
  for (final branch in [
    'unknown',
    'expired',
    'close',
    'receipt wins',
    'late owner change',
    'new pending',
    'lookup failed',
    'lost close result',
    'wrong key',
    'no pending',
    'manual journal',
  ]) {
    test('Recovery without replay · $branch', () async {
      final store = MemoryNutritionPendingStore(),
          gateway = RecoveryFake(),
          cmd = pending();
      var live = true;
      final api = FoodActions(
        owner: 'A',
        current: () => live,
        store: store,
        gateway: gateway,
        now: () => clock,
        nextKey: () => throw StateError('No key generation'),
      );
      if (branch != 'no pending') {
        await store.save(
          'A',
          branch == 'manual journal'
              ? NutritionLogCommand.fromJson({
                  ...cmd.toJson(),
                  'assistant': false,
                })
              : cmd,
        );
      }
      final foreign = pending();
      await store.save('B', foreign);
      gateway.response = const FoodRecovery.expired();
      if (branch == 'unknown') {
        gateway.response = const FoodRecovery.unknown();
      }
      if (branch == 'lookup failed') {
        gateway.beforeReply = () async => throw TimeoutException('lost');
      }
      if (branch == 'late owner change') {
        gateway.response = const FoodRecovery.closed();
        gateway.beforeReply = () async {
          live = false;
        };
      }
      if (branch == 'new pending') {
        gateway.response = const FoodRecovery.closed();
        gateway.beforeReply = () async {
          await store.remove('A', cmd.key);
          await store.save('A', pending());
        };
      }
      if (branch == 'lookup failed') {
        await expectLater(api.recover(cmd), throwsA(isA<TimeoutException>()));
      } else {
        final result = await api.recover(
          branch == 'wrong key' ? pending() : cmd,
        );
        if ([
          'close',
          'receipt wins',
          'expired',
          'lost close result',
        ].contains(branch)) {
          expect(result, FoodRecoveryStage.expired);
          expect((await store.load('A'))?.key, cmd.key);
          expect(gateway.closes, 0);
          if (branch != 'expired') {
            gateway.response = branch == 'receipt wins'
                ? FoodRecovery.applied(
                    NutritionLogReceipt(nutritionUuid(), 1, true),
                  )
                : const FoodRecovery.closed();
            if (branch == 'lost close result') {
              gateway.beforeReply = () async =>
                  throw TimeoutException('lost close');
              await expectLater(
                api.recover(cmd, closeExpired: true),
                throwsA(isA<TimeoutException>()),
              );
              expect(await store.load('A'), isNotNull);
              gateway.beforeReply = null;
            }
            expect(
              await api.recover(
                cmd,
                closeExpired: branch != 'lost close result',
              ),
              branch == 'receipt wins'
                  ? FoodRecoveryStage.applied
                  : FoodRecoveryStage.closed,
            );
            expect(gateway.closes, 1);
          }
        } else {
          expect(result, FoodRecoveryStage.unknown);
        }
      }
      expect(gateway.calls, 0);
      expect((await store.load('B'))?.key, foreign.key);
      if (['wrong key', 'no pending', 'manual journal'].contains(branch)) {
        expect(gateway.reads, 0);
      }
      if ([
        'close',
        'receipt wins',
        'no pending',
        'lost close result',
      ].contains(branch)) {
        expect(await store.load('A'), isNull);
      } else {
        expect(await store.load('A'), isNotNull);
      }
    });
  }
  test('An older action cannot reconcile a newer food command', () async {
    final server = FakeGateway()..lose = true,
        store = MemoryNutritionPendingStore();
    final service = FoodActions(
      owner: 'A',
      current: () => true,
      store: store,
      gateway: server,
      now: () => clock,
      nextKey: nutritionUuid,
    );
    final actor = ActionCoordinator(
      () => true,
      (v) => service.prepare(v as FoodInput, catalog),
    );
    await actor.review(
      FoodInput(
        query: 'cơm',
        quantity: '150',
        day: '2026-12-12',
        meal: 2,
        today: clock,
      ),
    );
    await actor.confirm(actor.preview!, warningsAccepted: true);
    final old = (await store.load('A'))!;
    await store.remove('A', old.key);
    final next = pending();
    await store.save('A', next);
    server.receipts[next.key] = NutritionLogReceipt(nutritionUuid(), 1, true);
    expect(await service.reconcile(), false);
    expect((await store.load('A'))?.key, next.key);
  });
}
