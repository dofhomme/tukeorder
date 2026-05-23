// ignore_for_file: depend_on_referenced_packages

import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

Future<void> ensureDatabaseFactory() async {
  databaseFactory = databaseFactoryFfiWeb;
}
