import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void initDesktopSqflite() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
}
