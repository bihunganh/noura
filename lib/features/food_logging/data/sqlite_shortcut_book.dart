import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as paths;
import 'package:sqflite/sqflite.dart';

import '../domain/barcode_shortcut.dart';

final shortcutBookProvider = Provider<ShortcutBook>(
  (ref) => SqliteShortcutBook(databaseFactory),
);

/// Only an owner-scoped digest and a user-chosen search phrase. Never a food
/// record, nutrient value, product code, portion, or automatic diary command.
class SqliteShortcutBook implements ShortcutBook {
  SqliteShortcutBook(this.factory, {this.file});
  final DatabaseFactory factory;
  final String? file;
  Future<Database> _open() async => factory.openDatabase(
    file ??
        paths.join(await factory.getDatabasesPath(), 'noura_shortcuts_v1.db'),
    options: OpenDatabaseOptions(
      version: 1,
      singleInstance: false,
      onCreate: (db, _) => db.execute(
        'CREATE TABLE aliases (digest TEXT PRIMARY KEY, keyword TEXT NOT NULL)',
      ),
    ),
  );
  Future<T> _run<T>(String key, Future<T> Function(Database) work) async {
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(key)) throw const FormatException();
    final db = await _open();
    try {
      return await work(db);
    } finally {
      await db.close();
    }
  }

  @override
  Future<String?> read(String key) => _run(key, (db) async {
    final result = await db.query(
      'aliases',
      columns: ['keyword'],
      where: 'digest = ?',
      whereArgs: [key],
      limit: 1,
    );
    return result.isEmpty
        ? null
        : shortcutKeyword(result.first['keyword'] as String);
  });

  @override
  Future<void> save(String key, String keyword) => _run(key, (db) async {
    final word = shortcutKeyword(keyword);
    if (word == null) throw const FormatException();
    await db.insert('aliases', {
      'digest': key,
      'keyword': word,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  });

  @override
  Future<void> forget(String key) => _run(key, (db) async {
    await db.delete('aliases', where: 'digest = ?', whereArgs: [key]);
  });
}
