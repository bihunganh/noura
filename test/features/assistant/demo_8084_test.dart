import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/assistant/application/action_coordinator.dart';
import 'package:noura/features/assistant/application/food_action.dart';
import 'package:noura/features/assistant/application/intent_router.dart';
import 'package:noura/features/assistant/domain/assistant_action.dart';
import 'package:noura/features/assistant/domain/assistant_scope.dart';
import 'package:noura/features/nutrition_diary/application/diary_food_sentence.dart';
import 'package:noura/features/nutrition_diary/domain/nutrition_diary_read.dart';
import 'package:noura/features/nutrition_diary/domain/nutrition_food.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress_review/application/review_controller.dart';
import 'package:noura/features/progress_review/application/review_session_phase_bridge.dart';
import 'package:noura/features/progress_review/domain/progress_review.dart';
import 'package:noura/features/progress_review/presentation/review_export.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'food_action_test.dart' show FakeGateway, catalog, clock;

const _owner = 'demo-A';
const _day = '2026-12-12';

// Local-only bridge from the accepted command to the saved snapshot contract.
// Never consume the proposed preview as evidence of a successful write.
class _Ledger implements ReviewSource {
  final server = FakeGateway();
  ReviewRead<T> _read<T>(ReviewRequest r, T value, int count) => ReviewRead(
    request: r,
    value: value,
    revision: 'local',
    loadedAt: clock.add(const Duration(days: 1)),
    complete: true,
    rowCount: count,
  );
  @override
  Future<ReviewRead<List<NutritionDiarySnapshot>>> nutrition(
    ReviewRequest r,
  ) async {
    final cmd = server.executed;
    final rows = <NutritionDiarySnapshot>[];
    if (cmd != null &&
        server.receipts.containsKey(cmd.key) &&
        r.selection.owner == _owner &&
        r.selection.range.contains(ProgressDate.parse(cmd.date))) {
      expect(cmd.foodId, catalog.id);
      final n = catalog.per100g.forGrams(cmd.grams).toJson();
      rows.add(
        NutritionDiarySnapshot.fromRow({
          'id': 'saved-1',
          'user_id': _owner,
          'diary_date': cmd.date,
          'meal_kind': 'meal',
          'meal_number': cmd.mealNumber,
          'food_name_snapshot': catalog.name,
          'quantity_grams': cmd.grams.decimal,
          'calories_snapshot': n['kcal'],
          'protein_snapshot': n['protein'],
          'carbohydrate_snapshot': n['carb'],
          'fat_snapshot': n['fat'],
        }),
      );
    }
    return _read(r, rows, rows.length);
  }

  @override
  Future<ReviewRead<List<WorkoutSession>>> workout(ReviewRequest r) async =>
      _read(r, <WorkoutSession>[], 0);
  @override
  Future<ReviewRead<ProgressSnapshot>> progress(ReviewRequest r) async => _read(
    r,
    ProgressSnapshot(
      ownerId: r.selection.owner,
      range: r.selection.range,
      revision: 'local',
      phases: const [],
      metrics: const [],
      photos: const [],
    ),
    0,
  );
}

void main() {
  test(
    '8084 local demo · type, choose, cancel, edit, confirm once, READ, export, switch',
    () async {
      final ledger = _Ledger();
      final store = MemoryNutritionPendingStore();
      final food = FoodActions(
        owner: _owner,
        current: () => true,
        store: store,
        gateway: ledger.server,
        now: () => clock,
        nextKey: nutritionUuid,
      );
      final act = ActionCoordinator(
        () => true,
        (input) => food.prepare(input as FoodInput, catalog),
      );
      final c = ReviewController(ledger);
      final b = ReviewSessionPhaseBridge(c);
      addTearDown(() {
        b.dispose();
        c.dispose();
      });
      final day = ProgressDate.parse(_day);
      Future<void> select(String owner) async {
        b.bindSession(ReviewHostSession(ownerId: owner, isCurrent: () => true));
        expect(
          await b.select(
            ReviewSelection(owner: owner, range: ProgressRange(day, day)),
          ),
          isTrue,
        );
      }

      final parsed = DiaryFoodSentence.parse(
        'Trưa nay ăn 100 g cơm gạo trắng',
        today: clock,
        defaultDay: _day,
        defaultMeal: 1,
      );
      expect(parsed.items, hasLength(1));
      expect(parsed.meal, 2);
      await act.review(parsed.resolve(0, today: clock));
      expect(act.preview!.summary, contains('130.0000 kcal'));
      act.cancel();
      expect(ledger.server.calls, 0);
      await select(_owner);
      expect(c.nutrition.value!.loggedDays, 0);
      await act.review(parsed.resolve(0, today: clock, grams: '150'));
      final prepared = act.preview!;
      expect(prepared.summary, contains('195.0000 kcal'));
      expect(ledger.server.receipts, isEmpty);
      await Future.wait([
        for (var i = 0; i < 2; i++)
          act.confirm(prepared, warningsAccepted: true),
      ]);
      expect(ledger.server.calls, 1);
      expect(ledger.server.receipts, hasLength(1));
      expect(ledger.server.executed!.mealNumber, 2);
      expect(await store.load(_owner), isNull);
      await select(_owner);
      expect(c.nutrition.value!.loggedDays, 1);
      final scope = AssistantScope(c, b.capture(c.currentRequest!));
      final answer = await IntentRouter(
        scope,
        null,
        workoutToday: (_) async => WorkoutDate.parse(_day),
      ).answer('Tổng protein giai đoạn này?');
      expect(answer, contains('195.00 kcal'));
      expect(answer, contains('4.04 g'));
      final saved =
          (jsonDecode(reviewJson(scope, details: true))['details']['diary']
                  as List)
              .single;
      expect(saved['day'], _day);
      expect(saved['grams'], '150.0000');
      expect(saved['totals_kcal_and_grams']['kcal'], '195.0000');
      expect(saved['totals_kcal_and_grams']['protein'], '4.0350');
      await select('demo-B');
      expect(c.nutrition.value!.loggedDays, 0);
      expect(
        () => reviewJson(scope, details: true),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'reason',
            'Review module lease revoked or mismatched.',
          ),
        ),
      );
    },
  );
}
