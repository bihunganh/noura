import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../domain/diary_storage_failure.dart';
import '../domain/food_diary.dart';

/// App-private development diary. Identity is supplied by the approved host,
/// not selected by a database row or a widget. This is not authentication.
final class SqliteDiaryRepository implements DiaryRepository {
  SqliteDiaryRepository._(this._db, this.ownerId, this._clock);

  static const schemaVersion = 1;
  static const snapshotVersion = 1;
  final Database _db;
  final DateTime Function() _clock;
  bool _closed = false;
  @override
  final String ownerId;

  static Future<SqliteDiaryRepository> open({
    required DatabaseFactory factory,
    required String path,
    required String ownerId,
    DateTime Function()? clock,
  }) async {
    if (ownerId.isEmpty || ownerId.length > 128) {
      throw const DiaryStorageFailure(DiaryStorageProblem.conflict);
    }
    Database? database;
    try {
      // Inspect existing files read-only BEFORE any version callback or write.
      if (await factory.databaseExists(path)) {
        final probe = await factory.openDatabase(
          path,
          options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
        );
        try {
          await _validateSchema(probe);
        } finally {
          await probe.close();
        }
      }
      database = await factory.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: schemaVersion,
          singleInstance: false,
          onCreate: (db, version) async {
            // Never reinterpret an existing unversioned database as an empty one.
            final tables = await db.rawQuery(
              "SELECT name FROM sqlite_master WHERE type='table' "
              "AND name NOT LIKE 'sqlite_%' AND name <> 'android_metadata'",
            );
            if (tables.isNotEmpty) {
              throw const DiaryStorageFailure(
                DiaryStorageProblem.unsupportedVersion,
              );
            }
            await db.execute(_createTable);
            await db.execute(
              'CREATE INDEX diary_owner_date ON diary_entries '
              '(owner_id, diary_date, created_at, entry_id)',
            );
          },
          onUpgrade: (db, oldVersion, newVersion) async =>
              throw const DiaryStorageFailure(
                DiaryStorageProblem.unsupportedVersion,
              ),
          onDowngrade: (db, oldVersion, newVersion) async =>
              throw const DiaryStorageFailure(
                DiaryStorageProblem.unsupportedVersion,
              ),
        ),
      );
      await _validateSchema(database);
      return SqliteDiaryRepository._(database, ownerId, clock ?? DateTime.now);
    } catch (error) {
      await database?.close();
      throw _failure(error);
    }
  }

  static Future<void> _validateSchema(Database db) async {
    final version = await db.getVersion();
    if (version != schemaVersion) {
      throw const DiaryStorageFailure(DiaryStorageProblem.unsupportedVersion);
    }
    final check = await db.rawQuery('PRAGMA quick_check(1)');
    if (check.length != 1 || check.single.values.single != 'ok') {
      throw const DiaryStorageFailure(DiaryStorageProblem.corruptData);
    }
    final info = await db.rawQuery('PRAGMA table_info(diary_entries)');
    final actual = info.map((column) => column['name']).toSet();
    if (actual.length != _columns.length || !actual.containsAll(_columns)) {
      throw const DiaryStorageFailure(DiaryStorageProblem.corruptData);
    }
  }

  Future<T> _guard<T>(Future<T> Function() action) async {
    if (_closed) {
      throw const DiaryStorageFailure(DiaryStorageProblem.unavailable);
    }
    try {
      // Recheck the version before every operation, including already-open DBs.
      if (await _db.getVersion() != schemaVersion) {
        throw const DiaryStorageFailure(DiaryStorageProblem.unsupportedVersion);
      }
      return await action();
    } catch (error) {
      throw _failure(error);
    }
  }

  @override
  Future<List<DiaryEntry>> list(String date) => _guard(() async {
    final rows = await _db.query(
      'diary_entries',
      where: 'owner_id = ? AND diary_date = ?',
      whereArgs: [ownerId, date],
      orderBy: 'created_at, entry_id',
    );
    return List.unmodifiable(rows.map(_decodeOwned));
  });

  DiaryEntry _decodeOwned(Map<String, Object?> row) {
    if (row['snapshot_version'] != snapshotVersion) {
      throw const DiaryStorageFailure(DiaryStorageProblem.unsupportedVersion);
    }
    try {
      if (row['owner_id'] != ownerId) {
        throw const FormatException('Owner mismatch');
      }
      return DiaryEntry.fromJson({
        'id': row['entry_id'],
        'owner_id': row['owner_id'],
        'date': row['diary_date'],
        'meal': row['meal'],
        'grams': row['grams'],
        'created_at': row['created_at'],
        'updated_at': row['updated_at'],
        'version': row['entry_version'],
        'food': {
          'key': row['food_key'],
          'name': row['food_name'],
          'preparation': row['preparation'],
          'item_version': row['item_version'],
          'catalog_version': row['catalog_version'],
          'digest': row['nutrition_digest'],
          'provenance_json': row['source_json'],
          'per_100g': {
            for (final key in FoodNutrition.keys) key: row['basis_$key'],
          },
        },
        'nutrition': {
          for (final key in FoodNutrition.keys) key: row['total_$key'],
        },
      });
    } catch (_) {
      throw const DiaryStorageFailure(DiaryStorageProblem.corruptData);
    }
  }

  Map<String, Object?> _encode(DiaryEntry entry) => {
    'snapshot_version': snapshotVersion,
    'owner_id': ownerId,
    'entry_id': entry.id,
    'diary_date': entry.date,
    'meal': entry.meal,
    'grams': entry.grams.decimal,
    'entry_version': entry.version,
    'food_key': entry.food.key,
    'food_name': entry.food.name,
    'preparation': entry.food.preparation,
    'item_version': entry.food.itemVersion,
    'catalog_version': entry.food.catalogVersion,
    'nutrition_digest': entry.food.digest,
    'source_json': entry.food.provenanceJson,
    for (final key in FoodNutrition.keys)
      'basis_$key': entry.food.per100g.values[key]!.decimal,
    for (final key in FoodNutrition.keys)
      'total_$key': entry.nutrition.values[key]!.decimal,
    'created_at': entry.createdAt.toUtc().toIso8601String(),
    'updated_at': entry.updatedAt.toUtc().toIso8601String(),
  };

  Future<void> _checkOwnerData(Transaction txn) async {
    final rows = await txn.query(
      'diary_entries',
      where: 'owner_id = ?',
      whereArgs: [ownerId],
    );
    for (final row in rows) {
      _decodeOwned(row);
    }
  }

  void _requireOwner(DiaryEntry entry) {
    if (entry.ownerId != ownerId) {
      throw const DiaryStorageFailure(DiaryStorageProblem.conflict);
    }
  }

  @override
  Future<void> add(DiaryEntry entry) => _guard(() async {
    _requireOwner(entry);
    if (entry.version != 1) {
      throw const DiaryStorageFailure(DiaryStorageProblem.conflict);
    }
    await _db.transaction((txn) async {
      await _checkOwnerData(txn);
      final old = await txn.query(
        'diary_entries',
        where: 'owner_id = ? AND entry_id = ?',
        whereArgs: [ownerId, entry.id],
      );
      if (old.isNotEmpty) {
        if (_sameEntry(_decodeOwned(old.single), entry)) return;
        throw const DiaryStorageFailure(DiaryStorageProblem.conflict);
      }
      validateDiaryDate(entry.date, _clock());
      await txn.insert('diary_entries', _encode(entry));
    });
  });

  @override
  Future<void> update(DiaryEntry entry, {required int expectedVersion}) =>
      _guard(() async {
        _requireOwner(entry);
        await _db.transaction((txn) async {
          await _checkOwnerData(txn);
          final rows = await txn.query(
            'diary_entries',
            where: 'owner_id = ? AND entry_id = ?',
            whereArgs: [ownerId, entry.id],
          );
          if (rows.isEmpty) {
            throw const DiaryStorageFailure(DiaryStorageProblem.conflict);
          }
          final old = _decodeOwned(rows.single);
          if (_sameEntry(old, entry) && entry.version == expectedVersion + 1) {
            return;
          }
          if (old.version != expectedVersion ||
              entry.version != expectedVersion + 1 ||
              jsonEncode(old.food.toJson()) !=
                  jsonEncode(entry.food.toJson()) ||
              old.createdAt != entry.createdAt) {
            throw const DiaryStorageFailure(DiaryStorageProblem.conflict);
          }
          validateDiaryDate(entry.date, _clock(), existingDate: old.date);
          final count = await txn.update(
            'diary_entries',
            _encode(entry),
            where: 'owner_id = ? AND entry_id = ? AND entry_version = ?',
            whereArgs: [ownerId, entry.id, expectedVersion],
          );
          if (count != 1) {
            throw const DiaryStorageFailure(DiaryStorageProblem.conflict);
          }
        });
      });

  @override
  Future<void> delete(String id, {required int expectedVersion}) =>
      _guard(() async {
        await _db.transaction((txn) async {
          await _checkOwnerData(txn);
          final rows = await txn.query(
            'diary_entries',
            where: 'owner_id = ? AND entry_id = ?',
            whereArgs: [ownerId, id],
          );
          if (rows.isEmpty) return;
          if (_decodeOwned(rows.single).version != expectedVersion) {
            throw const DiaryStorageFailure(DiaryStorageProblem.conflict);
          }
          await txn.delete(
            'diary_entries',
            where: 'owner_id = ? AND entry_id = ? AND entry_version = ?',
            whereArgs: [ownerId, id, expectedVersion],
          );
        });
      });

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _db.close();
  }
}

bool _sameEntry(DiaryEntry a, DiaryEntry b) =>
    jsonEncode(a.toJson()) == jsonEncode(b.toJson());

DiaryStorageFailure _failure(Object error) {
  if (error is DiaryStorageFailure) return error;
  if (error is FormatException || error is TypeError) {
    return const DiaryStorageFailure(DiaryStorageProblem.corruptData);
  }
  if (error is DatabaseException &&
      (error.toString().toLowerCase().contains('malformed') ||
          error.toString().toLowerCase().contains('not a database'))) {
    return const DiaryStorageFailure(DiaryStorageProblem.corruptData);
  }
  return const DiaryStorageFailure(DiaryStorageProblem.unavailable);
}

const _columns = {
  'snapshot_version',
  'owner_id',
  'entry_id',
  'diary_date',
  'meal',
  'grams',
  'entry_version',
  'food_key',
  'food_name',
  'preparation',
  'item_version',
  'catalog_version',
  'nutrition_digest',
  'source_json',
  'created_at',
  'updated_at',
  'basis_kcal',
  'basis_protein',
  'basis_carb',
  'basis_fat',
  'total_kcal',
  'total_protein',
  'total_carb',
  'total_fat',
};

// Local application storage DDL only; never a catalog renderer/import/seed.
const _createTable = '''CREATE TABLE diary_entries (
  snapshot_version INTEGER NOT NULL CHECK(snapshot_version = 1),
  owner_id TEXT NOT NULL CHECK(length(owner_id) > 0),
  entry_id TEXT NOT NULL CHECK(length(entry_id) > 0),
  diary_date TEXT NOT NULL, meal TEXT NOT NULL, grams TEXT NOT NULL,
  entry_version INTEGER NOT NULL CHECK(entry_version > 0),
  food_key TEXT NOT NULL, food_name TEXT NOT NULL, preparation TEXT NOT NULL,
  item_version TEXT NOT NULL, catalog_version TEXT NOT NULL,
  nutrition_digest TEXT NOT NULL, source_json TEXT NOT NULL,
  created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
  basis_kcal TEXT NOT NULL, basis_protein TEXT NOT NULL,
  basis_carb TEXT NOT NULL, basis_fat TEXT NOT NULL,
  total_kcal TEXT NOT NULL, total_protein TEXT NOT NULL,
  total_carb TEXT NOT NULL, total_fat TEXT NOT NULL,
  PRIMARY KEY(owner_id, entry_id)
)''';
