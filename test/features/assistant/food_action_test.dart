import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/assistant/application/action_coordinator.dart';
import 'package:noura/features/assistant/application/food_action.dart';
import 'package:noura/features/assistant/domain/assistant_action.dart';
import 'package:noura/features/nutrition_diary/domain/nutrition_food.dart';
import 'package:noura/features/food_logging/domain/food_diary.dart';

final clock = DateTime.utc(2026, 12, 12);
final catalog = NutritionFood(
  id: nutritionUuid(),
  kind: 'catalog',
  name: 'Cơm gạo trắng',
  estimated: false,
  source: NutritionFoodSource(
    type: 'usda_fdc',
    reference: 'fdc:169757',
    version: 'SR Legacy, April 2018',
    preparation: 'cooked, unenriched, without salt',
    attribution: 'USDA',
  ),
  per100g: FoodNutrition({
    'kcal': '130',
    'protein': '2.69',
    'carb': '28.2',
    'fat': '0.28',
  }),
);

class FakeGateway implements FoodProofGateway {
  int calls = 0;
  NutritionLogCommand? executed;
  bool lose = false, changed = false;
  final receipts = <String, NutritionLogReceipt>{};
  @override
  Future<FoodProof> preview(NutritionLogCommand command) async => FoodProof(
    command,
    catalog.per100g.forGrams(changed ? FoodAmount.grams('1') : command.grams),
    clock.add(const Duration(minutes: 1)),
    nutritionUuid(),
    catalog.source!,
  );
  @override
  Future<NutritionLogReceipt> execute(FoodProof ticket) async {
    calls++;
    executed = ticket.command;
    final r = receipts[ticket.command.key] ??= NutritionLogReceipt(
      nutritionUuid(),
      1,
      false,
    );
    if (lose) throw TimeoutException('no response');
    return r;
  }

  @override
  Future<NutritionLogReceipt?> lookup(NutritionLogCommand command) async =>
      receipts[command.key];
}

void main() {
  test(
    'a numbered snack uses the canonical snack in preview and submission',
    () async {
      final server = FakeGateway();
      final food = FoodActions(
        owner: 'A',
        current: () => true,
        store: MemoryNutritionPendingStore(),
        gateway: server,
        now: () => clock,
        nextKey: nutritionUuid,
      );
      final act = ActionCoordinator(
        () => true,
        (input) => food.prepare(input as FoodInput, catalog),
      );
      await act.review(
        FoodInput(
          query: 'cơm',
          quantity: '100',
          day: '2026-12-12',
          today: clock,
          meal: 7,
        ),
      );
      final prepared = act.preview!;
      expect(prepared.summary, contains('· Bữa phụ ·'));
      expect(server.calls, 0);
      await act.confirm(prepared, warningsAccepted: true);
      expect(server.calls, 1);
      expect(server.executed!.mealNumber, isNull);
    },
  );
  for (final branch in [
    'cancel',
    'edit',
    'confirm',
    'loss',
    'expired',
    'source drift',
    'switch',
    'double',
  ]) {
    test('Food offline · $branch', () async {
      final store = MemoryNutritionPendingStore(), server = FakeGateway();
      var now = clock, live = true;
      final food = FoodActions(
        owner: 'A',
        current: () => live,
        store: store,
        gateway: server,
        now: () => now,
        nextKey: nutritionUuid,
      );
      final act = ActionCoordinator(
        () => live,
        (input) => food.prepare(input as FoodInput, catalog),
      );
      FoodInput input(String g) => FoodInput(
        query: 'cơm',
        quantity: g,
        day: '2026-12-12',
        today: now,
        meal: 2,
      );
      server.changed = branch == 'source drift';
      await act.review(input('150'));
      expect(server.calls, 0);
      expect(await store.load('A'), isNull);
      if (server.changed) {
        expect(act.stage, ActionStage.rejected);
        return;
      }
      final first = act.preview!;
      expect(first.summary, contains('195.0000 kcal'));
      expect(first.summary, contains('4.0350 g'));
      if (branch == 'cancel') act.cancel();
      if (branch == 'expired') now = now.add(const Duration(minutes: 2));
      if (branch == 'switch') live = false;
      if (branch == 'edit') {
        await act.review(input('100'));
        expect(act.preview!.summary, contains('130.0000 kcal'));
      }
      server.lose = branch == 'loss';
      await Future.wait([
        act.confirm(first, warningsAccepted: true),
        if (branch == 'double') act.confirm(first, warningsAccepted: true),
      ]);
      if (branch == 'edit') {
        expect(server.calls, 0);
        await act.confirm(act.preview!, warningsAccepted: true);
      }
      if (branch == 'loss') {
        expect(act.stage, ActionStage.unknown);
        final pending = (await store.load('A'))!;
        expect(
          NutritionLogCommand.fromJson(pending.toJson()).assistant,
          isTrue,
        );
        expect(await store.load('B'), isNull);
        final reopened = FoodActions(
          owner: 'A',
          current: () => live,
          store: store,
          gateway: server,
          now: () => now,
          nextKey: () => throw StateError('No new key'),
        );
        expect(await reopened.reconcile(expectedKey: nutritionUuid()), isFalse);
        expect((await store.load('A'))!.key, pending.key);
        expect(await reopened.reconcile(expectedKey: pending.key), isTrue);
        expect(await reopened.reconcile(expectedKey: pending.key), isFalse);
      }
      expect(await store.load('A'), isNull);
      expect(
        server.calls,
        {'confirm', 'double', 'loss', 'edit'}.contains(branch) ? 1 : 0,
      );
    });
  }
}
