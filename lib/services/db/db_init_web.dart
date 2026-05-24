// ignore_for_file: depend_on_referenced_packages

import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

/// Web 预览：wasm 直接放在 web/ 根目录由浏览器加载，
/// 不再通过 Flutter assets，避免增大 Android/iOS APK 体积。
/// 不用 SharedWorker，避免 dev server 找不到 `sqflite_sw.js`。
Future<void> ensureDatabaseFactory() async {
  databaseFactory = createDatabaseFactoryFfiWeb(
    noWebWorker: true,
    options: SqfliteFfiWebOptions(
      sqlite3WasmUri: Uri.base.resolve('sqlite3.wasm'),
    ),
  );
}
