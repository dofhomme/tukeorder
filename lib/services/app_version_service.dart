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

  /// 本机安装包 build（仅读系统包信息，不用 [AppConfig] 兜底，避免误判「已是最新」）。
  static int get installedBuildNumber {
    final n = int.tryParse(_pkg?.buildNumber ?? '');
    if (n != null && n > 0) return n;
    return 0;
  }

  /// 展示用 build；读不到安装包时再回退编译期常量。
  static int get buildNumber {
    final installed = installedBuildNumber;
    if (installed > 0) return installed;
    return AppConfig.buildNumber;
  }

  static String get versionDisplay => 'V$versionName';

  static String get versionFullDisplay =>
      'V$versionName (build $buildNumber)';
}
