import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/progress_review/presentation/review_records.dart';
import 'package:noura/features/nutrition_diary/domain/nutrition_food.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  for (final active in [true, false]) {
    for (final queued in [true, false]) {
      test('7016 Review vs editor active=$active queued=$queued', () {
        expect(
          workoutRemovalReady(
            queued: queued,
            active: active,
            canNavigate: false,
            dirty: false,
          ),
          !active && !queued,
        );
        expect(
          workoutRemovalReady(
            queued: queued,
            active: active,
            canNavigate: true,
            dirty: false,
          ),
          !queued,
        );
        expect(
          workoutRemovalReady(
            queued: queued,
            active: active,
            canNavigate: true,
            dirty: true,
          ),
          false,
        );
      });
    }
  }
  final key = nutritionUuid(), id = nutritionUuid(), proof = nutritionUuid();
  final req = RemovalRef('food', id, key, 2);
  final item = RemovalItem(
    'food',
    id,
    '2026-12-13',
    'Chuối',
    grams: 80,
    meal: 4,
  );
  final receipt = <String, dynamic>{
    'status': 'removed',
    'key': key,
    'session': id,
    'kind': 'food',
    'version': 2,
    'replayed': true,
    'at': '2026-12-14T09:00:00Z',
  };
  final preview = <String, dynamic>{
    'status': 'preview',
    'key': key,
    'session': id,
    'kind': 'food',
    'date': item.date,
    'title': item.title,
    'version': 2,
    'grams': 80,
    'meal': 4,
    'proof': proof,
    'expires': DateTime.now()
        .toUtc()
        .add(const Duration(minutes: 2))
        .toIso8601String(),
  };
  test('7016 exact preview and receipt', () {
    expect(item.accepts(req, preview), isTrue);
    expect(req.terminal(receipt, lookup: true), isTrue);
    expect(
      req.terminal({...receipt, 'replayed': false}, lookup: false),
      isTrue,
    );
  });
  for (final k in [
    'kind',
    'key',
    'session',
    'day',
    'title',
    'grams',
    'meal',
    'expires',
    'proof',
    'version',
  ]) {
    test('7016 mismatched preview $k', () {
      expect(
        item.accepts(req, {...preview, (k == 'day' ? 'date' : k): null}),
        isFalse,
      );
    });
  }
  for (final k in [
    'key',
    'kind',
    'session',
    'version',
    'at',
    'status',
    'replayed',
  ]) {
    test('7016 incomplete receipt $k retains journal', () {
      expect(req.terminal({...receipt, k: null}, lookup: true), isFalse);
    });
  }
  test('7016 changed workout totals and expired previews are refused', () {
    final workout = RemovalItem('workout', id, item.date, 'Đẩy ngực', sets: 3);
    final w = RemovalRef('workout', id, key, 1);
    final row = {...preview, 'kind': 'workout', 'sets': 3};
    expect(workout.accepts(w, row), isTrue);
    expect(workout.accepts(w, {...row, 'sets': 2}), isFalse);
    expect(
      workout.accepts(w, {...row, 'expires': '2000-01-01T00:00:00Z'}),
      isFalse,
    );
  });
  test('7016 exact journal owner + key + version, no overwrite', () async {
    sqfliteFfiInit();
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    addTearDown(db.close);
    await RemovalJournal.schema(db, 1);
    final journal = RemovalJournal(db);
    await journal.keep('A', req);
    expect(await journal.read('B'), isNull);
    expect((await RemovalJournal(db).read('A'))?.key, key);
    await expectLater(
      journal.keep('A', RemovalRef('food', id, nutritionUuid(), 2)),
      throwsA(isA<DatabaseException>()),
    );
    expect(await journal.retire('B', req), isFalse);
    expect(await journal.retire('A', RemovalRef('food', id, key, 1)), isFalse);
    expect(await journal.retire('A', req), isTrue);
    expect(await journal.read('A'), isNull);
  });
}
