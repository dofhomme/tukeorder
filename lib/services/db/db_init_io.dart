import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;

import 'db_init_stub.dart';
import 'db_init_desktop.dart' deferred as desktop_db;

bool _desktopInited = false;

/// 桌面端延迟加载 FFI，避免打进 Android APK。
Future<void> ensureDatabaseFactory() async {
  if (kIsWeb) return;
  if (Platform.isAndroid || Platform.isIOS) return;
  if (_desktopInited) return;
  await desktop_db.loadLibrary();
  desktop_db.initDesktopSqflite();
  _desktopInited = true;
}
