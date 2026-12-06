import 'dart:convert';

import 'package:path/path.dart' as paths;
import 'package:sqflite/sqflite.dart';

import '../domain/nutrition_food.dart';

/// Separate app-private queue database. Never opens or migrates pilot data.
final class SqliteNutritionPendingStore implements NutritionPendingStore {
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
    await (await _db).delete(
      'pending_food_logs',
      where: 'owner_id = ? AND request_key = ?',
      whereArgs: [ownerId, key],
    );
  }
}
