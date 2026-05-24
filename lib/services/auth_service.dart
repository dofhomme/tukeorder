import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import 'client_id_service.dart';
import 'platform_api.dart';
import 'stall_apply_service.dart';
import 'team_service.dart';

/// 平台账号：注册 / 登录（绑定本机 clientId）
class AuthService {
  AuthService._();
  static final AuthService instance = AuthService._();

  static const _kPhone = 'platform.auth.phone';
  static const _kUserId = 'platform.auth.user_id';
  static const _kIsAdmin = 'platform.auth.is_admin';

  final Dio _dio = PlatformApi.dio();

  Future<String?> get loggedInPhone async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_kPhone);
  }

  Future<bool> get isLoggedIn async {
    final phone = await loggedInPhone;
    return phone != null && phone.isNotEmpty;
  }

  Future<bool> get isAdminFlag async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_kIsAdmin) ?? false;
  }

  Future<int?> get userId async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_kUserId);
  }

  Future<bool> get isAdmin async {
    if (!await isLoggedIn) return false;
    final phone = await loggedInPhone;
    return phone == AppConfig.adminPhone || await isAdminFlag;
  }

  Future<void> _saveSession({
    required String phone,
    int? userId,
    bool isAdmin = false,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kPhone, phone);
    await prefs.setBool(
      _kIsAdmin,
      isAdmin || phone == AppConfig.adminPhone,
    );
    if (userId != null) {
      await prefs.setInt(_kUserId, userId);
    }
  }

  Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kPhone);
    await prefs.remove(_kUserId);
    await prefs.remove(_kIsAdmin);
    await TeamService.instance.clearOnLogout();
  }

  Future<String?> _baseUrl() async {
    var base = await StallApplyService.instance.getPlatformBaseUrl();
    if (base == null || base.isEmpty) {
      base = PlatformApi.defaultBaseUrl;
      await StallApplyService.instance.setPlatformBaseUrl(base);
    }
    return base;
  }

  /// 商铺注册并自动视为已登录（成员账号只能由老板在团队页创建）
  Future<({bool ok, String? error})> register({
    required String phone,
    required String password,
  }) async {
    final p = phone.trim();
    if (p.length < 11) {
      return (ok: false, error: '请输入有效手机号');
    }
    if (password.length < 6) {
      return (ok: false, error: '密码至少 6 位');
    }

    final base = await _baseUrl();
    if (base == null) {
      return (ok: false, error: '请先配置平台服务地址');
    }

    final clientId = await ClientIdService.instance.getOrCreate();
    try {
      final resp = await _dio.post<Map<String, dynamic>>(
        '$base/api/v1/auth/register',
        data: {
          'phone': p,
          'password': password,
          'clientId': clientId,
          'role': 'owner',
        },
      );
      final parsed = PlatformApi.parse(resp.data);
      if (!parsed.ok) {
        return (ok: false, error: parsed.message);
      }
      final map = PlatformApi.asMap(parsed.data);
      final isAdmin = map?['isAdmin'] == true || p == AppConfig.adminPhone;
      final userId = map?['userId'] is int
          ? map!['userId'] as int
          : int.tryParse('${map?['userId']}');
      await _saveSession(phone: p, userId: userId, isAdmin: isAdmin);
      _applyTeamFromAuth(map, isAdmin: isAdmin);
      if (map?['team'] == null) {
        await TeamService.instance.refreshProfile();
      }
      final sync = await TeamService.instance.syncAfterLogin();
      if (!sync.ok) {
        return (
          ok: true,
          error: '已注册，但云端同步失败：${sync.error ?? "未知错误"}',
        );
      }
      return (ok: true, error: null);
    } catch (e) {
      return (ok: false, error: PlatformApi.errorMessage(e));
    }
  }

  void _applyTeamFromAuth(Map<String, dynamic>? data, {required bool isAdmin}) {
    final raw = data?['team'];
    if (raw is! Map<String, dynamic>) return;
    final teamJson = Map<String, dynamic>.from(raw);
    if (isAdmin) teamJson['isAdmin'] = true;
    TeamService.instance.applyProfileFromLogin(teamJson);
  }

  /// 登录
  Future<({bool ok, String? error})> login({
    required String phone,
    required String password,
  }) async {
    final p = phone.trim();
    if (p.isEmpty || password.isEmpty) {
      return (ok: false, error: '请输入手机号和密码');
    }
    if (password.length < 6) {
      return (ok: false, error: '密码至少 6 位');
    }

    final base = await _baseUrl();
    if (base == null) {
      return (ok: false, error: '请先配置平台服务地址');
    }

    final clientId = await ClientIdService.instance.getOrCreate();
    try {
      final resp = await _dio.post<Map<String, dynamic>>(
        '$base/api/v1/auth/login',
        data: {'phone': p, 'password': password, 'clientId': clientId},
      );
      final parsed = PlatformApi.parse(resp.data);
      if (!parsed.ok) {
        return (ok: false, error: parsed.message);
      }
      final map = PlatformApi.asMap(parsed.data);
      final userId = map?['userId'] is int
          ? map!['userId'] as int
          : int.tryParse('${map?['userId']}');
      final isAdmin = map?['isAdmin'] == true || p == AppConfig.adminPhone;
      await _saveSession(phone: p, userId: userId, isAdmin: isAdmin);
      _applyTeamFromAuth(map, isAdmin: isAdmin);
      if (map?['team'] == null) {
        await TeamService.instance.refreshProfile();
      }
      final sync = await TeamService.instance.syncAfterLogin();
      if (!sync.ok) {
        return (
          ok: true,
          error: '已登录，但云端同步失败：${sync.error ?? "未知错误"}',
        );
      }
      return (ok: true, error: null);
    } catch (e) {
      return (ok: false, error: PlatformApi.errorMessage(e));
    }
  }
}
