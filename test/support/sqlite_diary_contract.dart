import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/development/food_fixture.dart';
import 'package:noura/features/food_logging/data/sqlite_diary_repository.dart';
import 'package:noura/features/food_logging/domain/diary_storage_failure.dart';
import 'package:noura/features/food_logging/domain/food_diary.dart';
import 'package:sqflite/sqflite.dart';

void sqliteDiaryContract(DatabaseFactory factory) {
  final now = DateTime.utc(2026, 10, 29, 10);
  late Directory directory;
  late String path;
  final opened = <SqliteDiaryRepository>[];
  Future<SqliteDiaryRepository> open([String owner = 'alice']) async {
    final repo = await SqliteDiaryRepository.open(
      factory: factory,
      path: path,
      ownerId: owner,
      clock: () => now,
    );
    opened.add(repo);
    return repo;
  }

  DiaryEntry entry({
    String id = 'TEST_ONLY-entry',
    String owner = 'alice',
    String grams = '100',
  }) => DiaryEntry(
    id: id,
    ownerId: owner,
    food: developmentFoods().first,
    grams: FoodAmount.grams(grams),
    date: '2026-10-29',
    meal: 'Meal 1',
    createdAt: now,
    updatedAt: now,
    version: 1,
  );
  Future<Database> raw() => factory.openDatabase(
    path,
    options: OpenDatabaseOptions(singleInstance: false),
  );
  Matcher problem(DiaryStorageProblem value) => isA<DiaryStorageFailure>()
      .having((failure) => failure.problem, 'problem', value);

  setUp(() async {
    directory = await Directory.systemTemp.createTemp(
      'noura-TEST-ONLY-sqlite-',
    );
    path = '${directory.path}${Platform.pathSeparator}diary.db';
  });
  tearDown(() async {
    for (final repo in opened) {
      await repo.close();
    }
    opened.clear();
    // Only this test's freshly allocated directory, never the real diary path.
    expect(directory.absolute.parent.path, Directory.systemTemp.absolute.path);
    expect(
      directory.uri.pathSegments.where((e) => e.isNotEmpty).last,
      startsWith('noura-TEST-ONLY-sqlite-'),
    );
    await directory.delete(recursive: true);
  });

  test('real SQLite file create/reopen edit/reopen delete/reopen', () async {
    var repo = await open();
    final old = entry();
    await repo.add(old);
    await repo.close();
    expect(await File(path).length(), greaterThan(0));
    repo = await open();
    final restored = (await repo.list(old.date)).single;
    expect(restored.toJson(), old.toJson());
    final edited = restored.edit(
      grams: '150',
      meal: 'Snack',
      date: old.date,
      now: now,
    );
    await repo.update(edited, expectedVersion: 1);
    await repo.close();
    repo = await open();
    final finalEntry = (await repo.list(old.date)).single;
    expect(finalEntry.nutrition.values['kcal']!.decimal, '168.0000');
    expect(finalEntry.nutrition.values['fat']!.decimal, '2.8950');
    expect(finalEntry.meal, 'Snack');
    expect(finalEntry.version, 2);
    await repo.delete(old.id, expectedVersion: 2);
    await repo.close();
    repo = await open();
    expect(await repo.list(old.date), isEmpty);
  });

  test('owner-scoped rows, identical IDs and cross-owner attempts', () async {
    final alice = await open();
    final bob = await open('bob');
    await alice.add(entry());
    await bob.add(entry(owner: 'bob', grams: '150'));
    await bob.add(entry(owner: 'bob', id: 'bob-only'));
    expect((await alice.list('2026-10-29')).single.grams.decimal, '100.0000');
    expect(await bob.list('2026-10-29'), hasLength(2));
    await expectLater(
      alice.add(entry(owner: 'bob')),
      throwsA(problem(DiaryStorageProblem.conflict)),
    );
    await expectLater(
      alice.update(entry(owner: 'bob'), expectedVersion: 1),
      throwsA(problem(DiaryStorageProblem.conflict)),
    );
    await alice.delete('bob-only', expectedVersion: 1);
    expect(await bob.list('2026-10-29'), hasLength(2));
    final injection = await open("alice' OR 1=1 --");
    expect(await injection.list('2026-10-29'), isEmpty);
  });

  test(
    'idempotent retry and stale optimistic versions never overwrite',
    () async {
      final repo = await open();
      final old = entry();
      await repo.add(old);
      await repo.add(old);
      final edited = old.edit(
        grams: '150',
        meal: old.meal,
        date: old.date,
        now: now,
      );
      await repo.update(edited, expectedVersion: 1);
      await repo.update(edited, expectedVersion: 1);
      await expectLater(
        repo.update(
          old.edit(grams: '200', meal: old.meal, date: old.date, now: now),
          expectedVersion: 1,
        ),
        throwsA(problem(DiaryStorageProblem.conflict)),
      );
      await expectLater(
        repo.delete(old.id, expectedVersion: 1),
        throwsA(problem(DiaryStorageProblem.conflict)),
      );
      expect((await repo.list(old.date)).single.grams.decimal, '150.0000');
      await repo.delete(old.id, expectedVersion: 2);
      await repo.delete(old.id, expectedVersion: 2);
    },
  );

  test(
    'catalog replacement cannot refresh old basis or source on gram edit',
    () async {
      var repo = await open();
      final old = entry();
      await repo.add(old);
      await repo.close();
      // TEST ONLY replacement object, never written into any catalog/evidence.
      final replacement = old.food.toJson();
      replacement['name'] = 'TEST ONLY new catalog version';
      replacement['item_version'] = '2';
      replacement['digest'] = 'TEST_ONLY_DIFFERENT_DIGEST';
      replacement['per_100g'] = {
        for (final key in FoodNutrition.keys) key: '99',
      };
      expect(
        FoodBasis.fromJson(replacement).per100g.values['kcal']!.decimal,
        '99.0000',
      );
      repo = await open();
      final loaded = (await repo.list(old.date)).single;
      await repo.update(
        loaded.edit(grams: '150', meal: old.meal, date: old.date, now: now),
        expectedVersion: 1,
      );
      await repo.close();
      repo = await open();
      final result = (await repo.list(old.date)).single;
      expect(result.food.toJson(), old.food.toJson());
      expect(result.nutrition.values['kcal']!.decimal, '168.0000');
    },
  );

  test(
    'unknown schema is inspected read-only and file bytes are preserved',
    () async {
      final repo = await open();
      await repo.add(entry());
      await repo.close();
      final db = await raw();
      await db.setVersion(77);
      await db.close();
      final before = await File(path).readAsBytes();
      await expectLater(
        open(),
        throwsA(problem(DiaryStorageProblem.unsupportedVersion)),
      );
      expect(await File(path).readAsBytes(), before);
    },
  );

  test('unversioned existing tables are not migrated or reset', () async {
    final db = await raw();
    await db.execute('CREATE TABLE old_data (value TEXT)');
    await db.insert('old_data', {'value': 'TEST ONLY preserve me'});
    await db.close();
    final before = await File(path).readAsBytes();
    await expectLater(
      open(),
      throwsA(problem(DiaryStorageProblem.unsupportedVersion)),
    );
    expect(await File(path).readAsBytes(), before);
  });

  test('corrupt file is not deleted, truncated or silently replaced', () async {
    final bytes = utf8.encode('TEST ONLY NOT A SQLITE DATABASE');
    await File(path).writeAsBytes(bytes);
    await expectLater(
      open(),
      throwsA(problem(DiaryStorageProblem.corruptData)),
    );
    expect(await File(path).readAsBytes(), bytes);
  });

  test('corrupt row blocks writes and preserves all old rows', () async {
    final repo = await open();
    await repo.add(entry());
    final db = await raw();
    await db.update('diary_entries', {'total_kcal': '999.0000'});
    final before = await db.query('diary_entries');
    await expectLater(
      repo.list('2026-10-29'),
      throwsA(problem(DiaryStorageProblem.corruptData)),
    );
    await expectLater(
      repo.add(entry(id: 'new-entry')),
      throwsA(problem(DiaryStorageProblem.corruptData)),
    );
    expect(await db.query('diary_entries'), before);
    await db.close();
  });

  test('unknown snapshot version cannot be silently rewritten', () async {
    final repo = await open();
    await repo.add(entry());
    final db = await raw();
    await db.execute('PRAGMA ignore_check_constraints=ON');
    await db.update('diary_entries', {'snapshot_version': 99});
    await expectLater(
      repo.list('2026-10-29'),
      throwsA(problem(DiaryStorageProblem.unsupportedVersion)),
    );
    await expectLater(
      repo.delete(entry().id, expectedVersion: 1),
      throwsA(problem(DiaryStorageProblem.unsupportedVersion)),
    );
    expect((await db.query('diary_entries')).single['snapshot_version'], 99);
    await db.close();
  });

  test(
    'failed SQLite write/transaction never reports success or changes snapshot',
    () async {
      var repo = await open();
      final old = entry();
      await repo.add(old);
      final db = await raw();
      await db.execute(
        "CREATE TRIGGER test_fail BEFORE UPDATE ON diary_entries "
        "BEGIN SELECT RAISE(ABORT, 'TEST ONLY failure'); END",
      );
      await db.close();
      await expectLater(
        repo.update(
          old.edit(grams: '150', meal: old.meal, date: old.date, now: now),
          expectedVersion: 1,
        ),
        throwsA(problem(DiaryStorageProblem.unavailable)),
      );
      await repo.close();
      repo = await open();
      expect((await repo.list(old.date)).single.toJson(), old.toJson());
    },
  );

  test('schema version tampering after open blocks mutations too', () async {
    final repo = await open();
    await repo.add(entry());
    final db = await raw();
    await db.setVersion(88);
    await expectLater(
      repo.add(entry(id: 'new')),
      throwsA(problem(DiaryStorageProblem.unsupportedVersion)),
    );
    expect(await db.query('diary_entries'), hasLength(1));
    await db.close();
  });

  test('closed repository cannot claim a successful write', () async {
    final repo = await open();
    await repo.close();
    await expectLater(
      repo.add(entry()),
      throwsA(problem(DiaryStorageProblem.unavailable)),
    );
  });
}
