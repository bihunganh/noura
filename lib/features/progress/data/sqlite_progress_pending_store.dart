import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as paths;
import 'package:sqflite/sqflite.dart';

import '../application/progress_pending.dart';
import '../application/progress_protocol.dart';

/// Separate Android app-private file. No Nutrition/Workout DB migration or
/// fallback to memory/Web. Host tests inject a real file-backed SQLite open.
final class SqliteProgressPendingStore implements ProgressPendingStore {
  SqliteProgressPendingStore({Future<Database> Function()? open})
    : _open = open ?? _openAndroid,
      _injected = open != null;
  final Future<Database> Function() _open;
  final bool _injected;
  Future<Database>? _opening;
  @override
  bool get isDurable =>
      _injected || (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);
  Future<Database> get _db async {
    if (!isDurable) throw const ProgressPendingFailure();
    final opening = _opening ??= _open();
    try {
      final db = await opening;
      if (db.path == inMemoryDatabasePath || db.path.isEmpty) {
        throw const ProgressPendingFailure();
      }
      return db;
    } catch (_) {
      if (identical(opening, _opening)) _opening = null;
      rethrow;
    }
  }

  static Future<void> configure(Database db) async {
    final v = await db.getVersion();
    if (v != 0 && v != 1) {
      throw UnsupportedError('Unsupported Progress pending schema.');
    }
    final tables = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' AND name!='android_metadata'",
    );
    if (v == 0 && tables.isNotEmpty) progressWireInvalid();
    if (v == 1) {
      if (tables.length != 1 ||
          tables.single['name'] != 'pending_progress_commands') {
        progressWireInvalid();
      }
      final columns = await db.rawQuery(
        'PRAGMA table_info(pending_progress_commands)',
      );
      const names = [
        'backend',
        'owner_id',
        'command_key',
        'envelope',
        'target',
      ];
      if (columns.length != names.length) progressWireInvalid();
      for (var i = 0; i < names.length; i++) {
        if (columns[i]['name'] != names[i] ||
            columns[i]['type'] != 'TEXT' ||
            columns[i]['notnull'] != 1 ||
            columns[i]['pk'] != (i < 2 ? i + 1 : 0)) {
          progressWireInvalid();
        }
      }
      final triggers = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='trigger'",
      );
      if (triggers.isNotEmpty) progressWireInvalid();
    }
    await db.execute('PRAGMA synchronous = FULL');
  }

  static Future<void> createSchema(Database db) => db.execute(
    'CREATE TABLE pending_progress_commands (backend TEXT NOT NULL, owner_id TEXT NOT NULL, '
    'command_key TEXT NOT NULL,envelope TEXT NOT NULL,target TEXT NOT NULL,PRIMARY KEY(backend,owner_id))',
  );
  static Future<Database> _openAndroid() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      throw const ProgressPendingFailure();
    }
    return openDatabase(
      paths.join(await getDatabasesPath(), 'noura_pending_progress_v1.db'),
      version: 1,
      onConfigure: configure,
      onCreate: (db, _) => createSchema(db),
    );
  }

  ProgressPendingCommand _decode(
    Map<String, Object?> row,
    String backend,
    String owner,
  ) {
    if (row['backend'] != backend ||
        row['owner_id'] != owner ||
        row['command_key'] is! String ||
        row['envelope'] is! String ||
        row['target'] is! String) {
      progressWireInvalid();
    }
    final target = row['target'] as String;
    if (utf8.encode(target).length > 32768) progressWireInvalid();
    final decoded = progressWireMap(progressDecodeJson(target));
    if (progressCanonicalJson(decoded) != target) progressWireInvalid();
    return ProgressPendingCommand(
      backend: backend,
      ownerId: owner,
      command: ProgressCommand.restore(
        row['command_key'] as String,
        row['envelope'] as String,
      ),
      expectedTarget: decoded,
    );
  }

  Future<List<Map<String, Object?>>> _rows(
    DatabaseExecutor db,
    String backend,
    String owner,
  ) => db.query(
    'pending_progress_commands',
    where: 'backend = ? AND owner_id = ?',
    whereArgs: [backend, owner],
  );
  @override
  Future<ProgressPendingCommand?> load(String backend, String ownerId) async {
    progressWireUuid(ownerId);
    final rows = await _rows(await _db, backend, ownerId);
    return rows.isEmpty ? null : _decode(rows.single, backend, ownerId);
  }

  bool _same(ProgressPendingCommand a, ProgressPendingCommand b) =>
      a.backend == b.backend &&
      a.ownerId == b.ownerId &&
      a.command.key == b.command.key &&
      a.command.canonicalEnvelope == b.command.canonicalEnvelope &&
      progressCanonicalJson(a.expectedTarget) ==
          progressCanonicalJson(b.expectedTarget);
  @override
  Future<void> stage(
    ProgressPendingCommand pending, {
    required bool Function() isCurrent,
  }) async {
    final target = progressCanonicalJson(pending.expectedTarget);
    if (utf8.encode(target).length > 32768) progressWireInvalid();
    await (await _db).transaction((txn) async {
      if (!isCurrent()) throw const ProgressPendingFailure();
      final rows = await _rows(txn, pending.backend, pending.ownerId);
      if (!isCurrent()) throw const ProgressPendingFailure();
      if (rows.isNotEmpty) {
        if (!_same(
          _decode(rows.single, pending.backend, pending.ownerId),
          pending,
        )) {
          throw const ProgressPendingFailure();
        }
        return;
      }
      await txn.insert('pending_progress_commands', {
        'backend': pending.backend,
        'owner_id': pending.ownerId,
        'command_key': pending.command.key,
        'envelope': pending.command.canonicalEnvelope,
        'target': target,
      });
      if (!isCurrent()) throw const ProgressPendingFailure();
    });
  }

  @override
  Future<void> retireApplied(
    ProgressPendingCommand pending,
    Map<String, dynamic> saved, {
    required bool Function() isCurrent,
  }) async {
    final target = progressCanonicalJson(
      decodeProgressTarget(saved, pending.ownerId, pending.command),
    );
    if (target != progressCanonicalJson(pending.expectedTarget)) {
      throw const ProgressPendingFailure();
    }
    await (await _db).transaction((txn) async {
      if (!isCurrent()) throw const ProgressPendingFailure();
      final rows = await _rows(txn, pending.backend, pending.ownerId);
      if (!isCurrent()) throw const ProgressPendingFailure();
      if (rows.isEmpty) return;
      if (!_same(
        _decode(rows.single, pending.backend, pending.ownerId),
        pending,
      )) {
        throw const ProgressPendingFailure();
      }
      final deleted = await txn.delete(
        'pending_progress_commands',
        where:
            'backend = ? AND owner_id = ? AND command_key = ? AND envelope = ? AND target = ?',
        whereArgs: [
          pending.backend,
          pending.ownerId,
          pending.command.key,
          pending.command.canonicalEnvelope,
          target,
        ],
      );
      if (deleted != 1 || !isCurrent()) throw const ProgressPendingFailure();
    });
  }

  /// Caller closes only when idle; disposal never drops unresolved commands.
  Future<void> close() async {
    final p = _opening;
    _opening = null;
    if (p != null) await (await p).close();
  }
}
