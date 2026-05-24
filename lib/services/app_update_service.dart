import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/app_config.dart';
import '../models/app_update_info.dart';
import '../utils/platform_detect_stub.dart'
    if (dart.library.io) '../utils/platform_detect_io.dart' as detect;
import 'platform_api.dart';
import 'stall_apply_service.dart';

/// 检查云端 APK 版本并在有新版本时提示更新
class AppUpdateService {
  AppUpdateService._();
  static final AppUpdateService instance = AppUpdateService._();

  static const _kSkippedBuild = 'app_update.skipped_build';
  static const _kLastCheckMs = 'app_update.last_check_ms';
  /// 非启动场景的自动检查间隔（「我的」手动检查不受限）
  static const _autoCheckInterval = Duration(hours: 6);

  final Dio _dio = PlatformApi.dio();

  bool get isSupported => !kIsWeb && detect.isAndroid;

  /// [manual] 手动检查；[onStartup] 每次冷启动检查（不受 6 小时节流）
  Future<AppUpdateInfo?> checkForUpdate({
    bool manual = false,
    bool onStartup = false,
  }) async {
    if (!isSupported) return null;

    if (!manual && !onStartup) {
      final prefs = await SharedPreferences.getInstance();
      final last = prefs.getInt(_kLastCheckMs);
      if (last != null) {
        final elapsed = DateTime.now().millisecondsSinceEpoch - last;
        if (elapsed < _autoCheckInterval.inMilliseconds) {
          return null;
        }
      }
    }

    final base = await StallApplyService.instance.ensurePlatformBaseUrl();
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        '$base/api/v1/app/version',
        options: Options(responseType: ResponseType.json),
      );
      final parsed = PlatformApi.parse(res.data);
      if (!parsed.ok) return null;

      final map = PlatformApi.asMap(parsed.data);
      if (map == null) return null;

      final info = AppUpdateInfo.fromJson(map);
      if (info.build <= 0 || info.version.isEmpty) return null;

      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_kLastCheckMs, DateTime.now().millisecondsSinceEpoch);

      return info;
    } catch (_) {
      return null;
    }
  }

  Future<bool> shouldShowPrompt(AppUpdateInfo info) async {
    if (!info.hasUpdate) return false;
    if (info.forceUpdate) return true;

    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_kSkippedBuild) != info.build;
  }

  Future<void> skipVersion(int build) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_kSkippedBuild, build);
  }

  Future<String?> openDownload(String url) async {
    final trimmed = url.trim();
    final target = trimmed.isNotEmpty
        ? trimmed
        : AppConfig.defaultApkDownloadUrl;
    final uri = Uri.tryParse(target);
    if (uri == null) {
      return '下载链接无效';
    }
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok) {
        return '无法打开浏览器，请手动访问：$target';
      }
      return null;
    } catch (e) {
      return PlatformApi.errorMessage(e);
    }
  }
}
