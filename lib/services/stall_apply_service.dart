import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import '../models/stall_application.dart';
import 'auth_service.dart';
import 'client_id_service.dart';
import 'platform_api.dart';

bool _isWsyStallUrl(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || !uri.hasScheme) return false;
  return uri.host.toLowerCase().contains('wsy.com');
}

String? _stallIdFromUrl(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null) return null;
  for (final seg in uri.pathSegments.reversed) {
    final id = seg.replaceAll(RegExp(r'\.htm$'), '');
    if (RegExp(r'^\d+$').hasMatch(id)) return id;
  }
  return null;
}

/// 档口申请与审核状态（对接自有平台 API，App 不直连网商园）
class StallApplyService {
  StallApplyService._();
  static final StallApplyService instance = StallApplyService._();

  static const _kPlatformBase = 'platform.base_url';
  static const _kStallCache = 'platform.stall_application';

  final Dio _dio = PlatformApi.dio();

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

  /// 首次无配置时使用生产 API 地址；非法地址回退默认域名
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

  Future<void> _saveLocal(StallApplication app) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kStallCache, jsonEncode(app.toJson()));
  }

  Future<StallApplication?> loadLocal() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kStallCache);
    if (raw == null || raw.isEmpty) return null;
    try {
      return StallApplication.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } catch (_) {
      return null;
    }
  }

  String? extractStallId(String stallUrl) => _stallIdFromUrl(stallUrl);

  /// 用户提交档口（须已登录平台账号）
  Future<({bool ok, String? error, StallApplication? app})> submitStall({
    required String stallUrl,
    String? remark,
  }) async {
    final url = stallUrl.trim();
    if (url.isEmpty) {
      return (ok: false, error: '请填写网商园档口链接', app: null);
    }
    if (!_isWsyStallUrl(url)) {
      return (
        ok: false,
        error: '请填写网商园档口链接（如 https://www.wsy.com/113154）',
        app: null,
      );
    }

    if (!await AuthService.instance.isLoggedIn) {
      return (ok: false, error: '请先注册或登录平台账号', app: null);
    }

    final clientId = await ClientIdService.instance.getOrCreate();
    final stallId = extractStallId(url);
    final base = await ensurePlatformBaseUrl();

    try {
      final resp = await _dio.post<Map<String, dynamic>>(
        '$base/api/v1/stall/apply',
        data: {
          'clientId': clientId,
          'stallUrl': url,
          if (stallId != null) 'stallId': stallId,
          if (remark != null && remark.isNotEmpty) 'remark': remark,
        },
      );
      final parsed = PlatformApi.parse(resp.data);
      if (!parsed.ok) {
        return (ok: false, error: parsed.message, app: null);
      }
      final app = _parseApplicationResponse(
        resp.data,
        clientId,
        url,
        stallId,
      );
      await _saveLocal(app);
      return (ok: true, error: null, app: app);
    } on DioException catch (e) {
      return (
        ok: false,
        error: PlatformApi.errorMessage(e),
        app: null,
      );
    } catch (e) {
      return (ok: false, error: '$e', app: null);
    }
  }

  /// 查询审核状态
  Future<({bool ok, String? error, StallApplication? app})> refreshStatus() async {
    final local = await loadLocal();
    final clientId = await ClientIdService.instance.getOrCreate();
    final base = await getPlatformBaseUrl();

    if (base == null || base.isEmpty) {
      return (ok: true, error: null, app: local);
    }

    try {
      final resp = await _dio.get<Map<String, dynamic>>(
        '$base/api/v1/stall/status',
        queryParameters: {'clientId': clientId},
      );
      final parsed = PlatformApi.parse(resp.data);
      if (!parsed.ok) {
        return (ok: false, error: parsed.message, app: local);
      }
      final url = local?.stallUrl ?? '';
      final stallId = local?.stallId ?? extractStallId(url);
      final app = _parseApplicationResponse(resp.data, clientId, url, stallId);
      await _saveLocal(app);
      return (ok: true, error: null, app: app);
    } on DioException catch (e) {
      return (
        ok: false,
        error: PlatformApi.errorMessage(e),
        app: local,
      );
    }
  }

  /// 审核通过后的商品下载地址
  Future<String?> productsDownloadUrl() async {
    final base = await getPlatformBaseUrl();
    if (base == null || base.isEmpty) return null;
    final clientId = await ClientIdService.instance.getOrCreate();
    return '$base/api/v1/products?clientId=$clientId';
  }

  StallApplication _parseApplicationResponse(
    Map<String, dynamic>? raw,
    String clientId,
    String stallUrl,
    String? stallId,
  ) {
    final parsed = PlatformApi.parse(raw);
    final data = parsed.data ?? <String, dynamic>{};

    return StallApplication(
      clientId: data['clientId'] as String? ?? clientId,
      stallUrl: data['stallUrl'] as String? ?? stallUrl,
      stallId: data['stallId'] as String? ?? stallId,
      status: StallApplyStatusX.fromString(data['status'] as String?),
      adminMessage: data['message'] as String? ?? data['adminMessage'] as String?,
      submittedAt: data['submittedAt'] != null
          ? DateTime.tryParse(data['submittedAt'] as String)
          : null,
      updatedAt: data['updatedAt'] != null
          ? DateTime.tryParse(data['updatedAt'] as String)
          : DateTime.now(),
    );
  }
}
