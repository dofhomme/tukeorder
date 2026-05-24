import '../config/app_config.dart';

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
  final int build;
  final bool forceUpdate;
  final String downloadUrl;
  final String? notes;

  bool get hasUpdate => build > AppConfig.buildNumber;

  String get versionDisplay => 'V$version';

  /// 从云端 JSON 构造。当 [windows] 为 true，优先读
  /// `windowsVersion / windowsBuild / windowsDownloadUrl / windowsReleaseNotes`
  /// 字段；缺失时回退到 Android 字段，保证旧服务端也能用。
  factory AppUpdateInfo.fromJson(
    Map<String, dynamic> json, {
    bool windows = false,
  }) {
    if (windows) {
      final winBuildRaw =
          json['windowsBuild'] ?? json['build'] ?? json['buildNumber'];
      return AppUpdateInfo(
        version: (json['windowsVersion'] ??
                json['version'] ??
                json['versionName'] ??
                '')
            .toString(),
        build: winBuildRaw is int
            ? winBuildRaw
            : int.tryParse('$winBuildRaw') ?? 0,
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
    final buildRaw = json['build'] ?? json['buildNumber'];
    return AppUpdateInfo(
      version: (json['version'] ?? json['versionName'] ?? '').toString(),
      build: buildRaw is int ? buildRaw : int.tryParse('$buildRaw') ?? 0,
      forceUpdate: json['forceUpdate'] == true || json['force'] == true,
      downloadUrl: (json['downloadUrl'] ?? json['apkUrl'] ?? '').toString(),
      notes: (json['notes'] ?? json['releaseNotes'])?.toString(),
    );
  }
}
