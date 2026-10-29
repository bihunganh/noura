import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../support/sqlite_diary_contract.dart';

void main() {
  sqfliteFfiInit();
  sqliteDiaryContract(databaseFactoryFfi);
}
