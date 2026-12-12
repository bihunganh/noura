import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as paths;
import 'package:sqflite/sqflite.dart';

import '../application/progress_photo_deletion.dart';

/// Separate app-private file; no migration of existing metrics/M1/M2 databases.
/// Metadata is not encrypted by this journal. Never stores image bytes or tokens.
final class SqliteProgressPhotoDeleteJournal
    implements ProgressPhotoDeleteJournal {
  SqliteProgressPhotoDeleteJournal({Future<Database> Function()? open})
    : _open = open ?? _openAndroid,
      _injected = open != null;
  final Future<Database> Function() _open;
  final bool _injected;
  Future<Database>? _opening;
  static const _table = 'pending_progress_photo_deletions';
  static const _names = [
    'backend',
    'owner_id',
    'photo_id',
    'expected_version',
    'command_id',
  ];
  @override
  bool get isDurable =>
      _injected || (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  Future<Database> _openChecked() async {
    final db = await _open();
    try {
      if (db.path.isEmpty ||
          db.path == inMemoryDatabasePath ||
          db.path.startsWith('file:') ||
          !paths.isAbsolute(db.path) ||
          await db.getVersion() != 1) {
        throw const ProgressPhotoDeleteFailure();
      }
      await configure(db);
      return db;
    } catch (_) {
      await db.close();
      rethrow;
    }
  }

  Future<Database> get _db async {
    if (!isDurable) throw const ProgressPhotoDeleteFailure();
    final opening = _opening ??= _openChecked();
    try {
      return await opening;
    } catch (_) {
      if (identical(opening, _opening)) _opening = null;
      throw const ProgressPhotoDeleteFailure();
    }
  }

  static Future<void> configure(Database db) async {
    final version = await db.getVersion();
    final tables = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' AND name!='android_metadata'",
    );
    if (version == 0) {
      if (tables.isNotEmpty) throw const ProgressPhotoDeleteFailure();
    } else if (version == 1) {
      if (tables.length != 1 || tables.single['name'] != _table) {
        throw const ProgressPhotoDeleteFailure();
      }
      final columns = await db.rawQuery('PRAGMA table_info($_table)');
      if (columns.length != _names.length) {
        throw const ProgressPhotoDeleteFailure();
      }
      for (var i = 0; i < _names.length; i++) {
        if (columns[i]['name'] != _names[i] ||
            columns[i]['type'] != (i == 3 ? 'INTEGER' : 'TEXT') ||
            columns[i]['notnull'] != 1 ||
            columns[i]['pk'] != (i < 2 ? i + 1 : 0)) {
          throw const ProgressPhotoDeleteFailure();
        }
      }
      final triggers = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='trigger'",
      );
      if (triggers.isNotEmpty) throw const ProgressPhotoDeleteFailure();
    } else {
      throw const ProgressPhotoDeleteFailure();
    }
    await db.execute('PRAGMA synchronous = FULL');
  }

  static Future<void> createSchema(Database db) => db.execute(
    'CREATE TABLE $_table (backend TEXT NOT NULL,owner_id TEXT NOT NULL,'
    'photo_id TEXT NOT NULL,expected_version INTEGER NOT NULL,'
    'command_id TEXT NOT NULL,PRIMARY KEY(backend,owner_id))',
  );
  static Future<Database> _openAndroid() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      throw const ProgressPhotoDeleteFailure();
    }
    return openDatabase(
      paths.join(
        await getDatabasesPath(),
        'noura_pending_progress_photo_deletions_v1.db',
      ),
      version: 1,
      singleInstance: false,
      onConfigure: configure,
      onCreate: (db, _) => createSchema(db),
    );
  }

  ProgressPhotoDeleteIntent _decode(Map<String, Object?> row) =>
      ProgressPhotoDeleteIntent(
        backend: row['backend'] as String,
        ownerId: row['owner_id'] as String,
        photoId: row['photo_id'] as String,
        expectedVersion: row['expected_version'] as int,
        commandId: row['command_id'] as String,
      );
  Future<List<Map<String, Object?>>> _rows(
    DatabaseExecutor db,
    String backend,
    String ownerId,
  ) => db.query(
    _table,
    where: 'backend = ? AND owner_id = ?',
    whereArgs: [backend, ownerId],
  );
  @override
  Future<ProgressPhotoDeleteIntent?> load(
    String backend,
    String ownerId,
  ) async {
    try {
      final rows = await _rows(await _db, backend, ownerId);
      return rows.isEmpty ? null : _decode(rows.single);
    } catch (_) {
      throw const ProgressPhotoDeleteFailure();
    }
  }

  @override
  Future<void> stageOnce(
    ProgressPhotoDeleteIntent intent, {
    required bool Function() isCurrent,
  }) async {
    try {
      await (await _db).transaction((txn) async {
        if (!isCurrent()) {
          throw const ProgressPhotoDeleteFailure();
        }
        // The PRIMARY KEY is the cross-connection admission lock. Insert first
        // avoids a read->write lock upgrade race; any existing row denies.
        await txn.insert(_table, {
          'backend': intent.backend,
          'owner_id': intent.ownerId,
          'photo_id': intent.photoId,
          'expected_version': intent.expectedVersion,
          'command_id': intent.commandId,
        });
        if (!isCurrent()) {
          throw const ProgressPhotoDeleteFailure();
        }
      });
    } catch (_) {
      throw const ProgressPhotoDeleteFailure();
    }
  }

  @override
  Future<void> retireVerified(
    ProgressPhotoDeleteIntent intent,
    ProgressPhotoDeleteResult result, {
    required bool Function() isCurrent,
  }) async {
    try {
      if (!result.completes(intent)) {
        throw const ProgressPhotoDeleteFailure();
      }
      await (await _db).transaction((txn) async {
        if (!isCurrent()) {
          throw const ProgressPhotoDeleteFailure();
        }
        final count = await txn.delete(
          _table,
          where:
              'backend = ? AND owner_id = ? AND photo_id = ? AND expected_version = ? AND command_id = ?',
          whereArgs: [
            intent.backend,
            intent.ownerId,
            intent.photoId,
            intent.expectedVersion,
            intent.commandId,
          ],
        );
        if (!isCurrent() || count > 1) {
          throw const ProgressPhotoDeleteFailure();
        }
        if (count == 0 &&
            (await _rows(txn, intent.backend, intent.ownerId)).isNotEmpty) {
          throw const ProgressPhotoDeleteFailure();
        }
        if (!isCurrent()) {
          throw const ProgressPhotoDeleteFailure();
        }
      });
    } catch (_) {
      throw const ProgressPhotoDeleteFailure();
    }
  }

  /// Caller closes only when idle; unresolved rows remain on disk.
  Future<void> close() async {
    final opening = _opening;
    _opening = null;
    if (opening != null) await (await opening).close();
  }
}
