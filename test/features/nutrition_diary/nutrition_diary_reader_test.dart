import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/nutrition_diary/data/nutrition_diary_reader.dart';
import 'package:noura/features/nutrition_diary/domain/nutrition_diary_read.dart';

const _date = '1904-02-29';
const _owner = 'synthetic-owner';

Map<String, Object?> _row(String id, [Map<String, Object?> fields = const {}]) {
  return {
    'id': id,
    'user_id': _owner,
    'diary_date': _date,
    'meal_kind': 'meal',
    'meal_number': 1,
    'quantity_grams': '0.0001',
    'food_name_snapshot': 'Phở bò',
    'calories_snapshot': '0.1',
    'carbohydrate_snapshot': 0,
    'protein_snapshot': '0.0001',
    'fat_snapshot': 1,
    ...fields,
  };
}

final class _Source implements NutritionDiaryPageSource {
  _Source(this.respond);

  final FutureOr<NutritionDiaryPage> Function(int offset) respond;
  final queries = <(String, String, int, int)>[];

  @override
  Future<NutritionDiaryPage> readPage({
    required String ownerId,
    required String date,
    required int offset,
    required int limit,
  }) async {
    queries.add((ownerId, date, offset, limit));
    return respond(offset);
  }
}

TypeMatcher<NutritionDiaryReadFailure> _failure(
  NutritionDiaryReadFailureReason reason,
) {
  return isA<NutritionDiaryReadFailure>().having(
    (failure) => failure.reason,
    'reason',
    reason,
  );
}

void main() {
  final session = NutritionDiarySession(_owner);

  test('sums saved values and orders Vietnamese meal groups', () async {
    final first = _row('first', {'meal_number': 8});
    final snack = _row('snack', {
      'meal_kind': 'snack',
      'meal_number': null,
      'calories_snapshot': 0.2,
      'fat_snapshot': 99999999.9999,
    });
    final last = _row('last', {
      'quantity_grams': 5000,
      'calories_snapshot': '0',
      'calories_per_100g_snapshot': '2000',
    });
    final page = NutritionDiaryPage(
      rows: [first, snack, last],
      isComplete: true,
    );
    final source = _Source((_) => page);
    final reader = NutritionDiaryReader(
      source: source,
      currentSession: () => session,
    );
    final day = await reader.readDay(session: session, date: _date);

    first['food_name_snapshot'] = 'Changed source row';
    expect(day.date, _date);
    expect(day.totals.toJson(), {
      'kcal': '0.3000',
      'protein': '0.0003',
      'carb': '0.0000',
      'fat': '100000001.9999',
    });
    expect(day.groups.keys.map((meal) => meal.label), [
      for (var i = 1; i <= 8; i++) 'Bữa $i',
      'Ăn phụ',
    ]);
    expect(day.groups[NutritionDiaryMeal.meal1]!.single.id, 'last');
    expect(day.groups[NutritionDiaryMeal.meal2], isEmpty);
    final eighthMeal = day.groups[NutritionDiaryMeal.meal8]!;
    expect(eighthMeal.single.foodName, 'Phở bò');
    expect(day.groups[NutritionDiaryMeal.snack]!.single.id, 'snack');
    expect(() => day.groups.clear(), throwsUnsupportedError);
    expect(() => eighthMeal.clear(), throwsUnsupportedError);
  });

  test('validates historical dates and rejects rollover and other forms', () {
    for (final date in ['0001-01-01', '1900-02-28', '2000-02-29', _date]) {
      final row = _row('entry', {'diary_date': date});
      final snapshot = NutritionDiarySnapshot.fromRow(row);
      expect(snapshot.date, date);
    }
    for (final date in [
      '0000-01-01',
      '1900-02-29',
      '2024-02-30',
      '2024-00-01',
      '2024-01-00',
      '2024-2-01',
      '2024-01-01\n',
      '2024-01-01T00:00Z',
    ]) {
      expect(() => validateNutritionDiaryReadDate(date), throwsFormatException);
    }
  });

  test('rejects missing fields and malformed decimal and meal values', () {
    final row = _row('entry');
    for (final key in row.keys) {
      final incomplete = {...row}..remove(key);
      expect(
        () => NutritionDiarySnapshot.fromRow(incomplete),
        throwsFormatException,
        reason: key,
      );
    }
    for (final value in [
      null,
      true,
      '',
      ' 0.1',
      '0.1\n',
      '01',
      '+1',
      '1e-2',
      '1.00000',
      '100000000',
      '-0',
      -0.0,
      -1,
      0.00001,
      0.30000000000000004,
      double.nan,
      double.infinity,
    ]) {
      final malformed = _row('entry', {'calories_snapshot': value});
      expect(
        () => NutritionDiarySnapshot.fromRow(malformed),
        throwsFormatException,
        reason: '$value',
      );
    }
    for (final fields in <Map<String, Object?>>[
      {'quantity_grams': 0},
      {'quantity_grams': '5000.0001'},
      {'user_id': 7},
      {'id': List.filled(37, 'a').join()},
      {'food_name_snapshot': List.filled(161, 'a').join()},
      {'food_name_snapshot': '  '},
      {'meal_kind': 'breakfast'},
      {'meal_kind': 'snack'},
      {'meal_number': null},
      {'meal_number': '1'},
      {'meal_number': 9},
    ]) {
      final malformed = _row('entry', fields);
      expect(
        () => NutritionDiarySnapshot.fromRow(malformed),
        throwsFormatException,
      );
    }
  });

  test('advances by row count and waits for explicit completion', () async {
    final source = _Source((offset) {
      final rows = [_row('entry-$offset')];
      return NutritionDiaryPage(rows: rows, isComplete: offset == 1);
    });
    final reader = NutritionDiaryReader(
      source: source,
      currentSession: () => session,
    );
    final day = await reader.readDay(session: session, date: _date);
    expect(day.groups[NutritionDiaryMeal.meal1], hasLength(2));
    expect(source.queries, [
      (_owner, _date, 0, NutritionDiaryReader.pageSize),
      (_owner, _date, 1, NutritionDiaryReader.pageSize),
    ]);
  });

  test('distinguishes a failed page from a fresh empty retry', () async {
    var retry = false;
    final source = _Source((offset) {
      if (retry) {
        return const NutritionDiaryPage(rows: [], isComplete: true);
      }
      if (offset != 0) {
        throw StateError('private backend details');
      }
      return NutritionDiaryPage(rows: [_row('entry')], isComplete: false);
    });
    final reader = NutritionDiaryReader(
      source: source,
      currentSession: () => session,
    );
    final sourceFailure = _failure(
      NutritionDiaryReadFailureReason.sourceFailed,
    );
    final safeFailure = sourceFailure.having(
      (failure) => failure.toString(),
      'message',
      'Nutrition diary read failed (sourceFailed).',
    );
    await expectLater(
      reader.readDay(session: session, date: _date),
      throwsA(safeFailure),
    );
    retry = true;
    final day = await reader.readDay(session: session, date: _date);
    expect(day.groups.values.every((entries) => entries.isEmpty), isTrue);
    expect(day.totals.toJson().values, everyElement('0.0000'));
    expect(source.queries.map((query) => query.$3), [0, 1, 0]);
  });

  test('rejects cross-owner, cross-date and malformed rows', () async {
    for (final fields in <Map<String, Object?>>[
      {'user_id': 'other-owner'},
      {'diary_date': '1904-02-28'},
      {'protein_snapshot': null},
    ]) {
      final rows = [_row('entry', fields)];
      final page = NutritionDiaryPage(rows: rows, isComplete: true);
      final reader = NutritionDiaryReader(
        source: _Source((_) => page),
        currentSession: () => session,
      );
      await expectLater(
        reader.readDay(session: session, date: _date),
        throwsA(_failure(NutritionDiaryReadFailureReason.invalidRow)),
      );
    }
  });

  test('rejects duplicates, stalled pages, and oversized pages', () async {
    for (final respond in <NutritionDiaryPage Function(int)>[
      (offset) {
        final rows = [_row('duplicate')];
        return NutritionDiaryPage(rows: rows, isComplete: offset > 0);
      },
      (_) => const NutritionDiaryPage(rows: [], isComplete: false),
      (_) {
        final rows = List.generate(
          NutritionDiaryReader.pageSize + 1,
          (index) => _row('entry-$index'),
        );
        return NutritionDiaryPage(rows: rows, isComplete: true);
      },
    ]) {
      final reader = NutritionDiaryReader(
        source: _Source(respond),
        currentSession: () => session,
      );
      await expectLater(
        reader.readDay(session: session, date: _date),
        throwsA(_failure(NutritionDiaryReadFailureReason.invalidPage)),
      );
    }
  });

  test('bounds requests for an endlessly incomplete result', () async {
    final source = _Source((offset) {
      final rows = [_row('entry-$offset')];
      return NutritionDiaryPage(rows: rows, isComplete: false);
    });
    final reader = NutritionDiaryReader(
      source: source,
      currentSession: () => session,
    );
    await expectLater(
      reader.readDay(session: session, date: _date),
      throwsA(_failure(NutritionDiaryReadFailureReason.pageLimit)),
    );
    expect(source.queries, hasLength(NutritionDiaryReader.maxPages));
  });

  for (final transition in ['sign-out', 'account switch', 'A-B-A']) {
    test('discards a pending page after $transition', () async {
      NutritionDiarySession? current = session;
      final response = Completer<NutritionDiaryPage>();
      final requested = Completer<void>();
      final source = _Source((offset) {
        if (offset == 0) {
          return NutritionDiaryPage(rows: [_row('first')], isComplete: false);
        }
        requested.complete();
        return response.future;
      });
      final reader = NutritionDiaryReader(
        source: source,
        currentSession: () => current,
      );
      final verification = expectLater(
        reader.readDay(session: session, date: _date),
        throwsA(_failure(NutritionDiaryReadFailureReason.sessionChanged)),
      );
      await requested.future;
      if (transition == 'sign-out') {
        current = null;
        response.completeError(StateError('private backend details'));
      } else {
        current = NutritionDiarySession('another-owner');
        if (transition == 'A-B-A') {
          current = NutritionDiarySession(_owner);
        }
        final rows = [_row('last')];
        response.complete(NutritionDiaryPage(rows: rows, isComplete: true));
      }
      await verification;
      expect(source.queries, hasLength(2));
    });
  }

  test('invalid sessions and dates perform no source requests', () async {
    NutritionDiarySession? current;
    final source = _Source((_) => throw StateError('unexpected request'));
    final reader = NutritionDiaryReader(
      source: source,
      currentSession: () => current,
    );
    for (final invalidSession in [null, NutritionDiarySession(_owner)]) {
      current = invalidSession;
      await expectLater(
        reader.readDay(session: session, date: _date),
        throwsA(_failure(NutritionDiaryReadFailureReason.sessionChanged)),
      );
    }
    final blank = NutritionDiarySession(' ');
    current = blank;
    await expectLater(
      reader.readDay(session: blank, date: _date),
      throwsA(_failure(NutritionDiaryReadFailureReason.sessionChanged)),
    );
    current = session;
    await expectLater(
      reader.readDay(session: session, date: '1900-02-29'),
      throwsA(_failure(NutritionDiaryReadFailureReason.invalidDate)),
    );
    expect(source.queries, isEmpty);
  });
}
