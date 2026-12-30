import 'dart:convert';

import 'package:path/path.dart' as paths;
import 'package:sqflite/sqflite.dart';

import '../domain/nutrition_food.dart';

/// Separate app-private queue database. Never opens or migrates pilot data.
final class SqliteNutritionPendingStore
    implements
        NutritionPendingStore,
        MealLabelIndex,
        RecipeStorage,
        FoodLibrary {
  Future<Database> get _library async {
    final db = await _db;
    await db.execute(
      'CREATE TABLE IF NOT EXISTS food_shelf_v1 (owner TEXT NOT NULL, identity TEXT NOT NULL, name TEXT NOT NULL, favorite INTEGER NOT NULL DEFAULT 0, recent INTEGER NOT NULL DEFAULT 0, PRIMARY KEY(owner,identity))',
    );
    await db.execute(
      'CREATE TABLE IF NOT EXISTS recipe_steps_v1 (owner TEXT PRIMARY KEY, id TEXT NOT NULL, payload TEXT NOT NULL, day TEXT NOT NULL, meal INTEGER NOT NULL, idx INTEGER NOT NULL, flight TEXT)',
    );
    return db;
  }

  @override
  Future<List<ShelfItem>> shelf(String owner) async {
    final rows = await (await _library).query(
      'food_shelf_v1',
      where: 'owner=? AND (favorite=1 OR recent>0)',
      whereArgs: [owner],
      orderBy: 'recent DESC, name',
    );
    return [
      for (final r in rows)
        (
          identity: r['identity'] as String,
          name: r['name'] as String,
          favorite: r['favorite'] == 1,
          recent: r['recent'] as int,
        ),
    ];
  }

  @override
  Future<void> favorite(String owner, NutritionFood food, bool enabled) async {
    await (await _library).transaction((txn) async {
      await txn.insert('food_shelf_v1', {
        'owner': owner,
        'identity': food.identity,
        'name': food.name,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
      await txn.update(
        'food_shelf_v1',
        {'name': food.name, 'favorite': enabled ? 1 : 0},
        where: 'owner=? AND identity=?',
        whereArgs: [owner, food.identity],
      );
    });
  }

  Future<RecipeCursor?> _readStep(DatabaseExecutor db, String owner) async {
    final rows = await db.query(
      'recipe_steps_v1',
      where: 'owner=?',
      whereArgs: [owner],
    );
    if (rows.isEmpty) return null;
    final r = rows.single;
    if (r['flight'] != null) throw StateError('Unresolved ingredient');
    return (
      id: r['id'] as String,
      payload: r['payload'] as String,
      day: r['day'] as String,
      meal: r['meal'] as int,
      index: r['idx'] as int,
    );
  }

  @override
  Future<RecipeCursor?> cursor(String owner) async =>
      _readStep(await _library, owner);

  @override
  Future<void> discard(String owner, RecipeCursor expected) async {
    await (await _library).transaction((txn) async {
      if (await _readStep(txn, owner) != expected) throw StateError('Changed');
      await txn.delete('recipe_steps_v1', where: 'owner=?', whereArgs: [owner]);
    });
  }

  // Commit the cursor and immutable pending request together before sending.
  @override
  Future<void> stage(
    String owner,
    NutritionLogCommand command,
    RecipeCursor step,
  ) async {
    await (await _library).transaction((txn) async {
      if (await _readStep(txn, owner) != (step.index == 0 ? null : step)) {
        throw StateError('Changed');
      }
      await txn.insert('pending_food_logs', {
        'owner_id': owner,
        'request_key': command.key,
        'payload': jsonEncode(command.toJson()),
      });
      await txn.insert('recipe_steps_v1', {
        'owner': owner,
        'id': step.id,
        'payload': step.payload,
        'day': step.day,
        'meal': step.meal,
        'idx': step.index,
        'flight': command.key,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }

  // Only after a verified receipt. If interrupted, the same key remains pending.
  @override
  Future<void> finish(String owner, NutritionLogCommand command) async {
    await (await _library).transaction((txn) async {
      if (await txn.delete(
            'pending_food_logs',
            where: 'owner_id=? AND request_key=?',
            whereArgs: [owner, command.key],
          ) !=
          1) {
        throw StateError('Changed');
      }
      await txn.rawUpdate(
        'UPDATE recipe_steps_v1 SET idx=idx+1,flight=NULL WHERE owner=? AND flight=?',
        [owner, command.key],
      );
      if (command.foodName case final name?) {
        final key = '${command.kind}:${command.foodId}';
        await txn.insert('food_shelf_v1', {
          'owner': owner,
          'identity': key,
          'name': name,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
        await txn.rawUpdate(
          'UPDATE food_shelf_v1 SET name=?,recent=(SELECT COALESCE(MAX(recent),0)+1 FROM food_shelf_v1 WHERE owner=?) WHERE owner=? AND identity=?',
          [name, owner, owner, key],
        );
        await txn.rawDelete(
          'DELETE FROM food_shelf_v1 WHERE owner=? AND favorite=0 AND identity NOT IN (SELECT identity FROM food_shelf_v1 WHERE owner=? ORDER BY recent DESC LIMIT 12)',
          [owner, owner],
        );
      }
    });
  }

  Future<Database> get _recipes async {
    final db = await _db;
    await db.execute(
      'CREATE TABLE IF NOT EXISTS recipes_v1 (owner_id TEXT NOT NULL, '
      'recipe_id TEXT NOT NULL, payload TEXT NOT NULL, PRIMARY KEY(owner_id,recipe_id))',
    );
    return db;
  }

  @override
  Future<Map<String, String>> readRecipes(String owner) async {
    final rows = await (await _recipes).query(
      'recipes_v1',
      where: 'owner_id = ?',
      whereArgs: [owner],
      orderBy: 'rowid DESC',
    );
    return {
      for (final row in rows)
        row['recipe_id'] as String: row['payload'] as String,
    };
  }

  @override
  Future<void> writeRecipe(String owner, String id, String payload) async {
    await (await _recipes).insert('recipes_v1', {
      'owner_id': owner,
      'recipe_id': id,
      'payload': payload,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<void> markNamed(String hash) async {
    final db = await _db;
    await db.execute(
      'CREATE TABLE IF NOT EXISTS meal_labels_v1 (digest TEXT PRIMARY KEY)',
    );
    await db.insert('meal_labels_v1', {
      'digest': hash,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  @override
  Future<Set<String>> matches(Set<String> hashes) async {
    if (hashes.isEmpty) return {};
    final db = await _db;
    if ((await db.rawQuery(
      "SELECT 1 FROM sqlite_master WHERE type='table' AND name='meal_labels_v1'",
    )).isEmpty) {
      return {};
    }
    final found = <String>{};
    final items = hashes.toList();
    for (var i = 0; i < items.length; i += 400) {
      final batch = items.skip(i).take(400).toList();
      final rows = await db.query(
        'meal_labels_v1',
        where: "digest IN (${List.filled(batch.length, '?').join(',')})",
        whereArgs: batch,
      );
      found.addAll(rows.map((r) => r['digest'] as String));
    }
    return found;
  }

  SqliteNutritionPendingStore({Future<Database> Function()? open})
    : _open = open ?? _openAndroid;

  final Future<Database> Function() _open;
  Future<Database>? _database;
  Future<Database> get _db async {
    final opening = _database ??= _open();
    try {
      return await opening;
    } catch (_) {
      if (identical(_database, opening)) _database = null;
      rethrow;
    }
  }

  static Future<Database> _openAndroid() async => openDatabase(
    paths.join(await getDatabasesPath(), 'noura_pending_food_writes_v1.db'),
    version: 1,
    onCreate: (db, version) => createSchema(db),
  );

  static Future<void> createSchema(Database db) => db.execute(
    'CREATE TABLE pending_food_logs ('
    'owner_id TEXT PRIMARY KEY, request_key TEXT NOT NULL, payload TEXT NOT NULL)',
  );

  @override
  Future<NutritionLogCommand?> load(String ownerId) async {
    final rows = await (await _db).query(
      'pending_food_logs',
      where: 'owner_id = ?',
      whereArgs: [ownerId],
    );
    if (rows.isEmpty) return null;
    final payload = rows.single['payload'] as String;
    if (payload.length > 16384) {
      throw const FormatException('Invalid queue record.');
    }
    final command = NutritionLogCommand.fromJson(
      jsonDecode(payload) as Map<String, dynamic>,
    );
    if (command.key != rows.single['request_key']) {
      throw const FormatException('Queue key mismatch.');
    }
    return command;
  }

  @override
  Future<void> save(String ownerId, NutritionLogCommand command) async {
    final payload = jsonEncode(command.toJson());
    await (await _db).transaction((txn) async {
      final rows = await txn.query(
        'pending_food_logs',
        where: 'owner_id = ?',
        whereArgs: [ownerId],
      );
      if (rows.isNotEmpty) {
        if (rows.single['request_key'] == command.key &&
            rows.single['payload'] == payload) {
          return;
        }
        throw StateError('An unresolved food log already exists.');
      }
      await txn.insert('pending_food_logs', {
        'owner_id': ownerId,
        'request_key': command.key,
        'payload': payload,
      });
    });
  }

  @override
  Future<void> remove(String ownerId, String key) async {
    await (await _library).transaction((txn) async {
      await txn.delete(
        'pending_food_logs',
        where: 'owner_id=? AND request_key=?',
        whereArgs: [ownerId, key],
      );
      await txn.delete(
        'recipe_steps_v1',
        where: 'owner=? AND flight=? AND idx=0',
        whereArgs: [ownerId, key],
      );
      await txn.update(
        'recipe_steps_v1',
        {'flight': null},
        where: 'owner=? AND flight=?',
        whereArgs: [ownerId, key],
      );
    });
  }
}
