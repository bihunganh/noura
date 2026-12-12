import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as paths;
import 'package:sqflite/sqflite.dart';

import '../application/progress_photo_submission.dart';
import '../domain/progress.dart';

/// Separate app-private file; no migration of existing metrics/M1/M2 databases.
/// Metadata is not encrypted by this journal. Never stores image bytes or tokens.
final class SqliteProgressPhotoJournal implements ProgressPhotoJournal {
  SqliteProgressPhotoJournal({Future<Database> Function()? open})
    : _open = open ?? _openAndroid,
      _injected = open != null;
  final Future<Database> Function() _open;
  final bool _injected;
  Future<Database>? _opening;
  static const _table = 'pending_progress_photos';
  static const _names = [
    'backend',
    'owner_id',
    'photo_id',
    'logical_date',
    'timezone',
    'preference_version',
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
        throw const ProgressPhotoSubmissionFailure();
      }
      await configure(db);
      return db;
    } catch (_) {
      await db.close();
      rethrow;
    }
  }

  Future<Database> get _db async {
    if (!isDurable) throw const ProgressPhotoSubmissionFailure();
    final opening = _opening ??= _openChecked();
    try {
      return await opening;
    } catch (_) {
      if (identical(opening, _opening)) _opening = null;
      throw const ProgressPhotoSubmissionFailure();
    }
  }

  static Future<void> configure(Database db) async {
    final version = await db.getVersion();
    final tables = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' AND name!='android_metadata'",
    );
    if (version == 0) {
      if (tables.isNotEmpty) throw const ProgressPhotoSubmissionFailure();
    } else if (version == 1) {
      if (tables.length != 1 || tables.single['name'] != _table) {
        throw const ProgressPhotoSubmissionFailure();
      }
      final columns = await db.rawQuery('PRAGMA table_info($_table)');
      if (columns.length != _names.length) {
        throw const ProgressPhotoSubmissionFailure();
      }
      for (var i = 0; i < _names.length; i++) {
        if (columns[i]['name'] != _names[i] ||
            columns[i]['type'] != (i == 5 ? 'INTEGER' : 'TEXT') ||
            columns[i]['notnull'] != 1 ||
            columns[i]['pk'] != (i < 2 ? i + 1 : 0)) {
          throw const ProgressPhotoSubmissionFailure();
        }
      }
      final triggers = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='trigger'",
      );
      if (triggers.isNotEmpty) throw const ProgressPhotoSubmissionFailure();
    } else {
      throw const ProgressPhotoSubmissionFailure();
    }
    await db.execute('PRAGMA synchronous = FULL');
  }

  static Future<void> createSchema(Database db) => db.execute(
    'CREATE TABLE $_table (backend TEXT NOT NULL,owner_id TEXT NOT NULL,'
    'photo_id TEXT NOT NULL,logical_date TEXT NOT NULL,timezone TEXT NOT NULL,'
    'preference_version INTEGER NOT NULL,PRIMARY KEY(backend,owner_id))',
  );
  static Future<Database> _openAndroid() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      throw const ProgressPhotoSubmissionFailure();
    }
    return openDatabase(
      paths.join(
        await getDatabasesPath(),
        'noura_pending_progress_photos_v1.db',
      ),
      version: 1,
      singleInstance: false,
      onConfigure: configure,
      onCreate: (db, _) => createSchema(db),
    );
  }

  ProgressPhotoIntent _decode(Map<String, Object?> row) => ProgressPhotoIntent(
    backend: row['backend'] as String,
    ownerId: row['owner_id'] as String,
    photoId: row['photo_id'] as String,
    date: ProgressDate.parse(row['logical_date'] as String),
    timezone: row['timezone'] as String,
    preferenceVersion: row['preference_version'] as int,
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
  Future<ProgressPhotoIntent?> load(String backend, String ownerId) async {
    try {
      final rows = await _rows(await _db, backend, ownerId);
      return rows.isEmpty ? null : _decode(rows.single);
    } catch (_) {
      throw const ProgressPhotoSubmissionFailure();
    }
  }

  @override
  Future<void> stageOnce(
    ProgressPhotoIntent intent, {
    required bool Function() isCurrent,
  }) async {
    try {
      await (await _db).transaction((txn) async {
        if (!isCurrent()) {
          throw const ProgressPhotoSubmissionFailure();
        }
        // The PRIMARY KEY is the cross-connection admission lock. Insert first
        // avoids a read->write lock upgrade race; any existing row denies.
        await txn.insert(_table, {
          'backend': intent.backend,
          'owner_id': intent.ownerId,
          'photo_id': intent.photoId,
          'logical_date': intent.date.value,
          'timezone': intent.timezone,
          'preference_version': intent.preferenceVersion,
        });
        if (!isCurrent()) {
          throw const ProgressPhotoSubmissionFailure();
        }
      });
    } catch (_) {
      throw const ProgressPhotoSubmissionFailure();
    }
  }

  @override
  Future<void> retireApplied(
    ProgressPhotoIntent intent,
    ProgressPhotoUploadResult result, {
    required bool Function() isCurrent,
  }) async {
    try {
      // Legacy method name; terminal verified deletion retires an old upload
      // intent too, without pretending it ever became an APPLIED save.
      if (!result.retires(intent)) {
        throw const ProgressPhotoSubmissionFailure();
      }
      await (await _db).transaction((txn) async {
        if (!isCurrent()) {
          throw const ProgressPhotoSubmissionFailure();
        }
        final count = await txn.delete(
          _table,
          where:
              'backend = ? AND owner_id = ? AND photo_id = ? AND logical_date = ? AND timezone = ? AND preference_version = ?',
          whereArgs: [
            intent.backend,
            intent.ownerId,
            intent.photoId,
            intent.date.value,
            intent.timezone,
            intent.preferenceVersion,
          ],
        );
        if (!isCurrent() || count > 1) {
          throw const ProgressPhotoSubmissionFailure();
        }
        if (count == 0 &&
            (await _rows(txn, intent.backend, intent.ownerId)).isNotEmpty) {
          throw const ProgressPhotoSubmissionFailure();
        }
        if (!isCurrent()) {
          throw const ProgressPhotoSubmissionFailure();
        }
      });
    } catch (_) {
      throw const ProgressPhotoSubmissionFailure();
    }
  }

  /// Caller closes only when idle; unresolved rows remain on disk.
  Future<void> close() async {
    final opening = _opening;
    _opening = null;
    if (opening != null) await (await opening).close();
  }
}
