import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/progress_review/presentation/review_export.dart';
import 'package:noura/features/food_logging/domain/food_diary.dart';
import 'package:noura/features/progress_review/domain/nutrition_adherence.dart';
import 'package:noura/features/progress_review/domain/progress_review.dart';
import 'package:noura/features/assistant/application/intent_router.dart';
import '../assistant/review_assistant_test.dart' show setupCase;
import 'review_test_support.dart';

Map<String, dynamic> row({
  String owner = 'A',
  int energy = 2000,
  int protein = 100,
  String at = '2026-11-30T16:59:59Z',
}) => {
  'user_id': owner,
  'daily_calories': energy,
  'protein_grams': protein,
  'effective_on': goalDay(DateTime.parse(at), 1),
  'recorded_at': at,
};
FoodNutrition food(String kcal, [String p = '100']) =>
    FoodNutrition({'kcal': kcal, 'protein': p, 'carb': '0', 'fat': '0'});
final clock = DateTime.utc(2026, 12, 4);
void main() {
  test(
    'JSON exports scoped facts, no identifiers, and stops on invalidation',
    () async {
      final a = await setupCase(0);
      final value = reviewJson(a.scope);
      final document = jsonDecode(value);
      expect(
        document['nutrition']['totals_kcal_and_grams']['kcal'],
        '3000.0000',
      );
      expect(document['workout']['volume_kg_reps'], '100.00');
      expect(document['progress']['metrics'], isNotEmpty);
      for (final secret in [
        'ownerId',
        'user_id',
        'object_path',
        'access_token',
        'phase-A',
        'photo_id',
      ]) {
        expect(value, isNot(contains(secret)));
      }
      a.scope.controller.clear();
      expect(() => reviewJson(a.scope), throwsStateError);
    },
  );
  test('No data is preserved as empty in the JSON summary', () async {
    final a = await setupCase(5);
    final result = jsonDecode(reviewJson(a.scope));
    expect(result['nutrition']['logged_days'], 0);
    expect(result['nutrition']['days_in_band'], isNull);
    expect(result['progress']['photo_dates_only'], isEmpty);
  });
  test('D3 clock uses full Vietnam civil days', () {
    expect(row()['effective_on'], '2026-12-01');
    expect(row(at: '2026-11-30T17:00:00Z')['effective_on'], '2026-12-02');
  });
  for (final e in {
    '1799.9999': 0,
    '1800': 1,
    '2000': 1,
    '2200': 1,
    '2200.0001': 0,
  }.entries) {
    test('D3 kcal exact boundary ${e.key}', () {
      final r = NutritionAdherence.calculate({
        '2026-12-01': food(e.key),
      }, GoalHistory('A', clock, [row()]));
      expect(r.energy.hits, e.value);
    });
  }
  test(
    'D3 version changes, no retroactive comparison, per-nutrient denominators and incomplete days',
    () {
      final r = NutritionAdherence.calculate(
        {
          '2026-11-29': food('2000'),
          '2026-12-01': food('1999', '110.0001'),
          '2026-12-02': food('2000', '90'),
          '2026-12-03': food('3000', '100'),
          '2026-12-04': food('3000'),
        },
        GoalHistory('A', clock, [
          row(at: '2026-12-02T13:00:00Z', energy: 3000, protein: 0),
          row(),
        ]),
      );
      expect(r.energy.label, '3/3 ngày (100,0%)');
      expect(r.protein.label, '1/2 ngày (50,0%)');
      expect(r.openDays, 1);
      expect(r.details.first, contains('Chưa có mục tiêu'));
      expect(r.details.last, contains('chưa kết thúc'));
      expect(const GoalRate(2, 3).label, '2/3 ngày (66,7%)');
    },
  );
  test('D3 no version and no completed day never become 0 percent', () {
    for (final goals in [
      <Map<String, dynamic>>[],
      [row()],
    ]) {
      final r = NutritionAdherence.calculate({
        '2026-12-04': food('2000'),
      }, GoalHistory('A', clock, goals));
      expect(r.summary, isNot(contains('0,0%')));
    }
  });
  test('D3 rejects mismatched, duplicated, future and invalid evidence', () {
    for (final rows in [
      [row(owner: 'B')],
      [row(), row()],
      [row(at: '2026-12-06T12:00:00Z')],
      [row(energy: 0)],
      [row(protein: -1)],
      [row()..['effective_on'] = '2026-11-01'],
    ]) {
      expect(() => GoalHistory('A', clock, rows), throwsFormatException);
    }
  });
  test('D3 uses the same M1 rows and scope as M4', () async {
    final s = mock(0), req = ReviewRequest(s.selection);
    final read = await s.nutrition(req);
    ReviewNutrition calculate(String owner) => ReviewNutrition.calculate(
      req,
      ReviewRead(
        request: req,
        value: read.value,
        revision: read.revision,
        loadedAt: read.loadedAt,
        complete: true,
        rowCount: read.rowCount,
        goals: GoalHistory(owner, clock, [row(owner: owner)]),
      ),
    );
    expect(calculate(s.selection.owner).adherence!.energy.days, 2);
    expect(() => calculate('foreign'), throwsFormatException);
  });
  test(
    'D3 local assistant handles unavailable source, scope and refusal without cloud calls',
    () async {
      final a = await setupCase(0);
      int calls = 0;
      final r = IntentRouter(a.scope, (_) async {
        calls++;
        return null;
      });
      for (final q in [
        'Adherence',
        'Mức tuân thủ dinh dưỡng',
        'Bám mục tiêu của tôi',
      ]) {
        expect(await r.answer(q), contains('chưa đọc được lịch sử mục tiêu'));
      }
      expect(
        await r.answer('Tuân thủ của người khác'),
        contains('chỉ đọc dữ liệu của bạn'),
      );
      expect(await r.answer('Adherence 32 ngày'), contains('khoảng ngày'));
      expect(calls, 0);
    },
  );
}
