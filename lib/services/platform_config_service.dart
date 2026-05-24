import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';

/// 平台 API 配置：
/// - 持久化 `platform.base_url`（用户可在「同步设置」中覆盖默认值，
///   用于自建/调试服务器）；
/// - 提供合法性校验，避免半成品 URL 流入后续 HTTP 请求；
/// - 与「商铺/团队/同步/APK 更新」等业务解耦，方便单独维护。
class PlatformConfigService {
  PlatformConfigService._();
  static final PlatformConfigService instance = PlatformConfigService._();

  static const _kPlatformBase = 'platform.base_url';

  Future<String?> getPlatformBaseUrl() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_kPlatformBase);
  }

  Future<void> setPlatformBaseUrl(String url) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kPlatformBase,
      url.trim().replaceAll(RegExp(r'/+$'), ''),
    );
  }

  /// 首次无配置时使用生产 API 地址；非法地址回退默认域名。
  Future<String> ensurePlatformBaseUrl() async {
    var base = await getPlatformBaseUrl();
    if (base == null || base.isEmpty) {
      base = AppConfig.defaultPlatformApiUrl;
    } else {
      base = base.trim().replaceAll(RegExp(r'/+$'), '');
      final uri = Uri.tryParse(base);
      if (uri == null ||
          !uri.hasScheme ||
          (uri.scheme != 'http' && uri.scheme != 'https') ||
          uri.host.isEmpty) {
        base = AppConfig.defaultPlatformApiUrl;
      }
    }
    await setPlatformBaseUrl(base);
    return base;
  }
}
