// ignore_for_file: depend_on_referenced_packages

import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

/// Web 预览/部署：需 `web/sqflite_sw.js` + `web/sqlite3.wasm`（见 tool/setup_web_sqlite.ps1）
Future<void> ensureDatabaseFactory() async {
  databaseFactory = databaseFactoryFfiWeb;
}
