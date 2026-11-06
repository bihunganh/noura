import 'dart:io';

import 'package:integration_test/integration_test.dart';
import 'package:sqflite/sqflite.dart';

import '../test/support/sqlite_diary_contract.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  if (!Platform.isAndroid) {
    throw StateError('Android acceptance tests require Android.');
  }
  // Actual Android SQLite/file tests. Process-restart/UI evidence is separate.
  sqliteDiaryContract(databaseFactory);
}
