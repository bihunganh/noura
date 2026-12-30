import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress_review/data/mock_review_source.dart';
import 'package:noura/features/progress_review/domain/nutrition_adherence.dart';
import 'package:noura/features/progress_review/domain/progress_review.dart';
import 'review_test_support.dart';

void main() {
  final day = ProgressDate.parse('2026-12-01');
  final request = ReviewRequest(
    ReviewSelection(owner: 'A', range: ProgressRange(day, day)),
  );
  final clock = DateTime.utc(2026, 12, 4);
  final goal = GoalHistory('A', clock, [
    {
      'user_id': 'A',
      'daily_calories': 2000,
      'protein_grams': 100,
      'effective_on': '2026-12-01',
      'recorded_at': '2026-11-30T16:59:00Z',
    },
  ]);

  Future<ReviewNutrition> read({String? extra, GoalHistory? history}) async {
    final data = input(0);
    final logs = data['nutrition'] as List;
    if (extra != null) {
      logs.add({
        ...logs.first as Map<String, dynamic>,
        'id': 'n4',
        'date': extra,
      });
    }
    final result = await MockReviewSource(data).nutrition(request);
    return ReviewNutrition.calculate(
      request,
      ReviewRead(
        request: request,
        value: result.value,
        revision: result.revision,
        loadedAt: result.loadedAt,
        complete: result.complete,
        rowCount: result.rowCount,
        goals: history ?? goal,
      ),
    );
  }

  test(
    'REG-07 a new log outside the range changes neither totals nor D3',
    () async {
      final before = await read();
      final after = await read(extra: '2026-12-02');
      expect(before.totals.toJson()['kcal'], '1000.0000');
      expect(before.adherence!.energy.days, 1);
      expect(before.adherence!.energy.hits, 0);
      expect(after.totals.toJson(), before.totals.toJson());
      expect(after.averageDisplay, before.averageDisplay);
      expect(after.adherence!.summary, before.adherence!.summary);
      expect(after.adherence!.details, before.adherence!.details);
    },
  );

  test(
    'REG-07 a second meal inside the range changes D3 once for that day',
    () async {
      final after = await read(extra: day.value);
      expect(after.totals.toJson()['kcal'], '2000.0000');
      expect(after.loggedDays, 1);
      for (final rate in [after.adherence!.energy, after.adherence!.protein]) {
        expect(rate.days, 1);
        expect(rate.hits, 1);
      }
    },
  );

  test('No target history can be substituted from another owner', () async {
    await expectLater(
      read(history: GoalHistory('B', clock, [])),
      throwsFormatException,
    );
  });

  test(
    'History accepts one carry-in version and 31 unique local dates only',
    () {
      final rows = List.generate(33, (i) {
        final stamp = DateTime.utc(2026, 11, i + 1);
        return {
          'user_id': 'A',
          'daily_calories': 1800 + i,
          'protein_grams': 90,
          'recorded_at': stamp.toIso8601String(),
          'effective_on': goalDay(stamp, 1),
        };
      });
      final valid = GoalHistory(
        'A',
        clock,
        rows.take(32).toList().reversed.toList(),
      );
      expect(valid.on('2026-12-01')!.calories, 1829);
      expect(() => GoalHistory('A', clock, rows), throwsFormatException);
    },
  );
}
