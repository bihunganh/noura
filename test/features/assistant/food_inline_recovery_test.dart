import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/assistant/application/action_coordinator.dart';
import 'package:noura/features/assistant/application/food_action.dart';
import 'package:noura/features/assistant/data/food_preview_gateway.dart';
import 'package:noura/features/assistant/domain/assistant_action.dart';
import 'package:noura/features/nutrition_diary/domain/nutrition_food.dart';
import 'food_action_test.dart' show catalog, clock;
import 'food_recovery_test.dart' show RecoveryFake, pending;

class _FailedConfirm extends RecoveryFake {
  @override
  Future<NutritionLogReceipt> execute(FoodProof ticket) async {
    calls++;
    throw const FoodSubmitFailure(FoodSubmitIssue.access);
  }
}

void main() {
  for (final branch in [
    'expired',
    'unknown',
    'closed',
    'applied',
    'switched',
    'replaced',
    'rejected',
  ]) {
    test(
      'Same preview lookup preserves $branch without a second confirm',
      () async {
        final store = MemoryNutritionPendingStore();
        final gateway = branch == 'rejected'
            ? _FailedConfirm()
            : RecoveryFake();
        gateway.lose = true;
        var live = true;
        final api = FoodActions(
          owner: 'A',
          current: () => live,
          store: store,
          gateway: gateway,
          now: () => clock,
          nextKey: nutritionUuid,
        );
        final actor = ActionCoordinator(
          () => live,
          (input) => api.prepare(input as FoodInput, catalog),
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
        expect(await api.checkSubmitted(), FoodRecoveryStage.unknown);
        expect(gateway.reads, 0);
        final ticket = actor.preview!;
        await actor.confirm(ticket, warningsAccepted: true);
        expect(actor.stage, ActionStage.unknown);
        expect(
          api.issue,
          branch == 'rejected'
              ? FoodSubmitIssue.access
              : FoodSubmitIssue.timeout,
        );
        final old = (await store.load('A'))!;
        var keptKey = old.key;
        if (branch == 'replaced') {
          await store.remove('A', old.key);
          final replacement = pending();
          await store.save('A', replacement);
          keptKey = replacement.key;
        }
        if (branch == 'switched') live = false;
        gateway.response = switch (branch) {
          'expired' || 'rejected' => const FoodRecovery.expired(),
          'applied' => FoodRecovery.applied(
            NutritionLogReceipt(nutritionUuid(), 1, true),
          ),
          'closed' => const FoodRecovery.closed(),
          _ => const FoodRecovery.unknown(),
        };
        expect(await api.checkSubmitted(), gateway.response.stage);
        expect(gateway.calls, 1);
        expect(
          gateway.reads,
          ['replaced', 'switched'].contains(branch) ? 0 : 1,
        );
        expect(gateway.closes, 0);
        expect(
          (await store.load('A'))?.key,
          ['applied', 'closed'].contains(branch) ? null : keptKey,
        );
        expect(await store.load('B'), isNull);
      },
    );
  }
  test('Only safe categories escape the transport', () {
    expect(foodSubmitIssueForCode('42501'), FoodSubmitIssue.access);
    expect(foodSubmitIssueForCode('PT409'), FoodSubmitIssue.conflict);
    expect(foodSubmitIssueForCode('23514'), FoodSubmitIssue.rejectedInput);
    expect(foodSubmitIssueForCode('55000'), FoodSubmitIssue.receipt);
    expect(foodSubmitIssueForCode('57014'), FoodSubmitIssue.timeout);
    expect(foodSubmitIssueForCode('untrusted body'), FoodSubmitIssue.transport);
    expect(foodSubmitIssueForCode(null), FoodSubmitIssue.transport);
  });
}
