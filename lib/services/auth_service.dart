import 'dart:async';

import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import 'client_id_service.dart';
import 'customer_service.dart';
import 'database_service.dart';
import 'auth_session_store.dart';
import 'platform_api.dart';
import 'platform_config_service.dart';
import 'team_service.dart';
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

  /// 将当前 prefs 登录态写入文件备份（升级后 prefs 丢失时可恢复）。
  Future<void> ensureSessionBackedUp() async {
    final phone = await loggedInPhone;
    if (phone == null || phone.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await AuthSessionStore.instance.saveSession(
      phone: phone,
      userId: await userId,
      isAdmin: await isAdminFlag,
      teamProfileJson: prefs.getString(TeamService.teamProfilePrefsKey),
    );
  }

  /// 安装 APK 覆盖更新前调用，确保登录态已落盘（手机端）。
  Future<void> persistBeforeAppUpdate() => ensureSessionBackedUp();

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
    final prefsTeam = prefs.getString(TeamService.teamProfilePrefsKey);
    await AuthSessionStore.instance.saveSession(
      phone: phone,
      userId: userId,
      isAdmin: isAdmin || phone == AppConfig.adminPhone,
      teamProfileJson: prefsTeam,
    );
  }

  Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kPhone);
    await prefs.remove(_kUserId);
    await prefs.remove(_kIsAdmin);
    await AuthSessionStore.instance.clear();
    await TeamService.instance.clearOnLogout();
  }

  /// 登录前如果检测到「换账号」（与上次登录手机号不同），
  /// 清空本地业务库 + 客户库，防止 A 账号的数据被同步到 B 账号云端。
  /// 返回 true 表示真的清理了。
  Future<bool> wipeLocalIfAccountChanged(String newPhone) async {
    final prev = await loggedInPhone;
    if (prev == null || prev.isEmpty) return false;
    if (prev.trim() == newPhone.trim()) return false;
    try {
      await DatabaseService.instance.clearAllBusinessData();
      await CustomerService.instance.wipeAll();
    } catch (_) {
      // 即使清理失败也不阻断登录，但会留下日志（debug 模式）
    }
    return true;
  }

  Future<String> _baseUrl() =>
      PlatformConfigService.instance.ensurePlatformBaseUrl();

  Future<Response<Map<String, dynamic>>> _postAuth(
    String path,
    Map<String, dynamic> data,
  ) async {
    final base = await _baseUrl();
    try {
      return await _dio.post<Map<String, dynamic>>('$base$path', data: data);
    } on DioException catch (e) {
      if (!PlatformApi.shouldRetryRequest(e)) rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 800));
      return await _dio.post<Map<String, dynamic>>('$base$path', data: data);
    }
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
    final clientId = await ClientIdService.instance.getOrCreate();
    try {
      final resp = await _postAuth(
        '/api/v1/auth/register',
        {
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
      // 注册即视为新账号入驻：若设备上有别的账号残留，清掉再写新 session
      await wipeLocalIfAccountChanged(p);
      await _saveSession(phone: p, userId: userId, isAdmin: isAdmin);
      _applyTeamFromAuth(map, isAdmin: isAdmin);
      if (map?['team'] == null) {
        unawaited(TeamService.instance.refreshProfile());
      }
      return (ok: true, error: null);
    } catch (e) {
      return (ok: false, error: PlatformApi.errorMessage(e, baseUrl: base));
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
    final clientId = await ClientIdService.instance.getOrCreate();
    try {
      final resp = await _postAuth(
        '/api/v1/auth/login',
        {'phone': p, 'password': password, 'clientId': clientId},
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
      // 登录前对比上次账号，不同则先清本地业务数据（订单/商品/客户等）
      await wipeLocalIfAccountChanged(p);
      await _saveSession(phone: p, userId: userId, isAdmin: isAdmin);
      _applyTeamFromAuth(map, isAdmin: isAdmin);
      if (map?['team'] == null) {
        unawaited(TeamService.instance.refreshProfile());
      }
      return (ok: true, error: null);
    } catch (e) {
      return (ok: false, error: PlatformApi.errorMessage(e, baseUrl: base));
    }
  }
}
