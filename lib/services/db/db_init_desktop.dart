// sqflite_common_ffi 仅在 dev_dependencies，桌面预览延迟加载
// ignore_for_file: depend_on_referenced_packages

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void initDesktopSqflite() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
}
