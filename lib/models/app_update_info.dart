import '../config/app_config.dart';

/// 云端返回的应用版本信息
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

  factory AppUpdateInfo.fromJson(Map<String, dynamic> json) {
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
