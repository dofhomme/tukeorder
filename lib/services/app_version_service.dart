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
  ///
  /// 极少数 Android 机型 / Web 平台可能抛 PlatformException，此处吞掉以保证
  /// 「检查更新」流程不会被打断；后续 getter 会回退到 [AppConfig]。
  static Future<void> refresh() async {
    try {
      _pkg = await PackageInfo.fromPlatform();
    } catch (_) {
      _pkg = null;
    }
  }

  static String get versionName => _pkg?.version ?? AppConfig.appVersion;

  /// 本机安装包 build（versionCode / CFBundleVersion）。
  ///
  /// 读不到时返回 0（更新检查会视为可升级）。
  static int get installedBuildNumber {
    final fromBuild = _parseBuildToken(_pkg?.buildNumber);
    if (fromBuild > 0) return fromBuild;
    // 部分渠道把完整 version 写在 versionName，如 1.0.33+41
    final fromVersion = _parseBuildToken(_pkg?.version);
    if (fromVersion > 0) return fromVersion;
    return 0;
  }

  static int _parseBuildToken(String? raw) {
    final text = (raw ?? '').trim();
    if (text.isEmpty) return 0;
    final direct = int.tryParse(text);
    if (direct != null && direct > 0) return direct;
    final plus = RegExp(r'\+(\d+)\s*$').firstMatch(text);
    if (plus != null) {
      final n = int.tryParse(plus.group(1)!);
      if (n != null && n > 0) return n;
    }
    if (RegExp(r'^\d+$').hasMatch(text)) return int.parse(text);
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
