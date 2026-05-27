import '../config/app_config.dart';
import '../services/app_version_service.dart';

/// 云端返回的应用版本信息（按平台从同一份 JSON 解析）。
class AppUpdateInfo {
  const AppUpdateInfo({
    required this.version,
    required this.build,
    required this.downloadUrl,
    this.forceUpdate = false,
    this.notes,
  });

  final String version;
  /// 云端统一 build（与 Android `build` 字段对齐，避免 windowsBuild 虚高误判）。
  final int build;
  final bool forceUpdate;
  final String downloadUrl;
  final String? notes;

  String get versionDisplay => 'V$version';

  String get versionFullDisplay => 'V$version (build $build)';

  /// 是否必须更新（云端强制 或 本机低于 [AppConfig.mandatoryUpdateBuild]）。
  bool get isMandatoryUpdate {
    if (forceUpdate) return true;
    final installed = AppVersionService.installedBuildNumber;
    if (installed <= 0) return false;
    return installed < AppConfig.mandatoryUpdateBuild && build >= AppConfig.mandatoryUpdateBuild;
  }

  /// 是否比本机新（需先 [AppVersionService.refresh]）。
  ///
  /// 优先比较 build；build 相同时再比较语义化版本号（如 1.0.18 vs 1.0.19）。
  bool isNewerThanInstalled() {
    final installedBuild = AppVersionService.installedBuildNumber;
    if (build > installedBuild) return true;
    if (build < installedBuild) return false;
    return _compareSemver(version, AppVersionService.versionName) > 0;
  }

  /// 供 [AppUpdateService] 比较云端多源版本时复用。
  static int compareSemver(String a, String b) => _compareSemver(a, b);

  static int _compareSemver(String a, String b) {
    List<int> parts(String v) {
      return v
          .split(RegExp(r'[.\-+]'))
          .map((e) => int.tryParse(e.trim()) ?? 0)
          .toList();
    }

    final pa = parts(a);
    final pb = parts(b);
    final len = pa.length > pb.length ? pa.length : pb.length;
    for (var i = 0; i < len; i++) {
      final da = i < pa.length ? pa[i] : 0;
      final db = i < pb.length ? pb[i] : 0;
      if (da != db) return da.compareTo(db);
    }
    return 0;
  }

  static int _parseBuild(dynamic raw) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    final text = '$raw'.trim();
    if (text.isEmpty) return 0;
    return int.tryParse(text) ?? 0;
  }

  /// 从云端 JSON 构造。当 [windows] 为 true，优先读
  /// `windowsVersion / windowsDownloadUrl / windowsReleaseNotes`；
  /// **build 一律用根字段 `build`**，与 Android 同号，防止 windowsBuild 单独偏高导致误报更新。
  factory AppUpdateInfo.fromJson(
    Map<String, dynamic> json, {
    bool windows = false,
  }) {
    final canonicalBuild = _parseBuild(json['build'] ?? json['buildNumber']);

    if (windows) {
      return AppUpdateInfo(
        version: (json['windowsVersion'] ??
                json['version'] ??
                json['versionName'] ??
                '')
            .toString(),
        build: canonicalBuild,
        forceUpdate: json['windowsForceUpdate'] == true ||
            json['forceUpdate'] == true ||
            json['force'] == true,
        downloadUrl: (json['windowsDownloadUrl'] ??
                json['downloadUrl'] ??
                '')
            .toString(),
        notes: (json['windowsReleaseNotes'] ??
                json['notes'] ??
                json['releaseNotes'])
            ?.toString(),
      );
    }
    return AppUpdateInfo(
      version: (json['version'] ?? json['versionName'] ?? '').toString(),
      build: canonicalBuild,
      forceUpdate: json['forceUpdate'] == true || json['force'] == true,
      downloadUrl: (json['downloadUrl'] ?? json['apkUrl'] ?? '').toString(),
      notes: (json['notes'] ?? json['releaseNotes'])?.toString(),
    );
  }
}
