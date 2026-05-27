import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;

import 'db_init_desktop.dart' as desktop_db;

bool _desktopInited = false;

/// 桌面端初始化 sqflite FFI（Android/iOS 不执行）。
Future<void> ensureDatabaseFactory() async {
  if (kIsWeb) return;
  if (Platform.isAndroid || Platform.isIOS) return;
  if (_desktopInited) return;
  desktop_db.initDesktopSqflite();
  _desktopInited = true;
}
