import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as paths;
import 'package:sqflite/sqflite.dart';

import '../application/workout_session_controller.dart';
import 'workout_pending_codec.dart';

/// Separate app-private SQLite queue, never opens Nutrition/pilot databases.
/// File-backed host tests use injected opens; default runtime supports Android.
final class SqliteWorkoutCommandStore implements WorkoutCommandStore {
  SqliteWorkoutCommandStore({Future<Database> Function()? open})
    : _open = open ?? _openAndroid,
      _injected = open != null;

  final Future<Database> Function() _open;
  final bool _injected;
  Future<Database>? _database;
  @override
  bool get isDurable =>
      _injected || (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  Future<Database> get _db async {
    final opening = _database ??= _open();
    try {
      return await opening;
    } catch (_) {
      if (identical(opening, _database)) _database = null;
      rethrow;
    }
  }

  static Future<void> configure(Database db) async {
    // Runs before sqflite's version transition. A missing downgrade callback
    // can otherwise change user_version without an explicit migration.
    final version = await db.getVersion();
    if (version != 0 && version != 1) {
      throw UnsupportedError('Unsupported workout queue schema version.');
    }
    final tables = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table' "
      "AND name NOT LIKE 'sqlite_%' AND name != 'android_metadata'",
    );
    if (version == 0 && tables.isNotEmpty) {
      throw const FormatException('Unexpected unversioned workout queue.');
    }
    if (version == 1) {
      if (tables.length != 1 ||
          tables.single['name'] != 'pending_workout_commands') {
        throw const FormatException('Unexpected workout queue schema.');
      }
      final columns = await db.rawQuery(
        'PRAGMA table_info(pending_workout_commands)',
      );
      const names = ['owner_id', 'request_key', 'payload'];
      if (columns.length != names.length) {
        throw const FormatException('Unexpected workout queue columns.');
      }
      for (var i = 0; i < names.length; i++) {
        if (columns[i]['name'] != names[i] ||
            columns[i]['type'] != 'TEXT' ||
            columns[i]['notnull'] != 1 ||
            columns[i]['pk'] != (i == 0 ? 1 : 0)) {
          throw const FormatException('Unexpected workout queue columns.');
        }
      }
    }
    await db.execute('PRAGMA synchronous = FULL');
  }

  static Future<void> createSchema(Database db) => db.execute(
    'CREATE TABLE pending_workout_commands ('
    'owner_id TEXT PRIMARY KEY NOT NULL, request_key TEXT NOT NULL, '
    'payload TEXT NOT NULL)',
  );

  static Future<Database> _openAndroid() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      throw UnsupportedError('Workout pending store requires Android.');
    }
    return openDatabase(
      paths.join(
        await getDatabasesPath(),
        'noura_pending_workout_writes_v1.db',
      ),
      version: 1,
      onConfigure: configure,
      onCreate: (db, _) => createSchema(db),
    );
  }

  static void _identifier(String id) {
    if (id.isEmpty || id != id.trim() || id.length > 160) {
      throw const FormatException('Invalid workout queue identifier.');
    }
  }

  WorkoutPendingCommand _decode(Map<String, Object?> row, String ownerId) {
    final key = row['request_key'];
    final text = row['payload'];
    if (row['owner_id'] != ownerId || key is! String || text is! String) {
      throw const FormatException('Invalid stored workout command.');
    }
    return WorkoutPendingCodec.decode(text, ownerId: ownerId, requestKey: key);
  }

  @override
  Future<WorkoutPendingCommand?> load(String ownerId) async {
    _identifier(ownerId);
    final rows = await (await _db).query(
      'pending_workout_commands',
      where: 'owner_id = ?',
      whereArgs: [ownerId],
    );
    return rows.isEmpty ? null : _decode(rows.single, ownerId);
  }

  @override
  Future<void> save(WorkoutPendingCommand pending) async {
    final payload = WorkoutPendingCodec.encode(pending);
    // Validate before storing, including restored metadata and field bounds.
    WorkoutPendingCodec.decode(
      payload,
      ownerId: pending.ownerId,
      requestKey: pending.command.key,
    );
    await (await _db).transaction((txn) async {
      final rows = await txn.query(
        'pending_workout_commands',
        where: 'owner_id = ?',
        whereArgs: [pending.ownerId],
      );
      if (rows.isNotEmpty) {
        final existing = _decode(rows.single, pending.ownerId);
        if (existing.command.key == pending.command.key &&
            existing.command.canonicalJson == pending.command.canonicalJson &&
            jsonEncode(existing.confirmation?.toJson()) ==
                jsonEncode(pending.confirmation?.toJson())) {
          return;
        }
        throw StateError('An unresolved workout command already exists.');
      }
      await txn.insert('pending_workout_commands', {
        'owner_id': pending.ownerId,
        'request_key': pending.command.key,
        'payload': payload,
      });
    });
  }

  @override
  Future<void> clear(String ownerId, String commandKey) async {
    _identifier(ownerId);
    _identifier(commandKey);
    await (await _db).transaction((txn) async {
      final rows = await txn.query(
        'pending_workout_commands',
        where: 'owner_id = ?',
        whereArgs: [ownerId],
      );
      if (rows.isEmpty) return;
      final existing = _decode(rows.single, ownerId);
      if (existing.command.key != commandKey) {
        throw StateError('Workout pending key does not match.');
      }
      final count = await txn.delete(
        'pending_workout_commands',
        where: 'owner_id = ? AND request_key = ?',
        whereArgs: [ownerId, commandKey],
      );
      if (count != 1) throw StateError('Workout pending command changed.');
    });
  }

  /// Call only when idle; connection ownership belongs to the app composition.
  Future<void> close() async {
    final opening = _database;
    _database = null;
    if (opening != null) await (await opening).close();
  }
}
