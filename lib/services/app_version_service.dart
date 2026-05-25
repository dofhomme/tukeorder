import 'package:package_info_plus/package_info_plus.dart';

import '../config/app_config.dart';

/// 当前已安装 App 的真实版本（来自系统包信息，非写死的 [AppConfig]）。
class AppVersionService {
  AppVersionService._();

  static PackageInfo? _pkg;

  static Future<void> init() async {
    await refresh();
  }

  /// 每次检查更新前刷新，避免安装新版本后仍读到旧 build。
  static Future<void> refresh() async {
    _pkg = await PackageInfo.fromPlatform();
  }

  static String get versionName => _pkg?.version ?? AppConfig.appVersion;

  static int get buildNumber {
    final raw = _pkg?.buildNumber;
    if (raw != null) {
      final n = int.tryParse(raw);
      if (n != null && n > 0) return n;
    }
    return AppConfig.buildNumber;
  }

  static String get versionDisplay => 'V$versionName';

  static String get versionFullDisplay =>
      'V$versionName (build $buildNumber)';
}
