import 'dart:async';

import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import '../utils/platform_helper.dart';
import 'client_id_service.dart';
import 'customer_service.dart';
import 'database_service.dart';
import 'auth_session_store.dart';
import 'platform_api.dart';
import 'platform_config_service.dart';
import 'permission_service.dart';
import 'team_service.dart';
import '../models/team_profile.dart';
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
    await AuthSessionStore.instance.restoreToPreferencesIfNeeded();
    final phone = await loggedInPhone;
    return phone != null && phone.isNotEmpty;
  }

  /// 将当前 prefs 登录态写入文件备份（升级后 prefs 丢失时可恢复）。
  Future<void> ensureSessionBackedUp() async {
    final phone = await loggedInPhone;
    if (phone == null || phone.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final clientId = await ClientIdService.instance.getOrCreate();
    await AuthSessionStore.instance.saveSession(
      phone: phone,
      userId: await userId,
      isAdmin: await isAdminFlag,
      teamProfileJson: prefs.getString(TeamService.teamProfilePrefsKey),
      clientId: clientId,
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
    final clientId = await ClientIdService.instance.getOrCreate();
    await AuthSessionStore.instance.saveSession(
      phone: phone,
      userId: userId,
      isAdmin: isAdmin || phone == AppConfig.adminPhone,
      teamProfileJson: prefsTeam,
      clientId: clientId,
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

  /// 校验本机是否仍为账号的活跃会话（单设备登录）。
  Future<({bool valid, bool kicked, String? message})> checkSessionStatus() async {
    if (!await isLoggedIn) {
      return (valid: true, kicked: false, message: null);
    }
    final phone = (await loggedInPhone)?.trim();
    if (phone == null || phone.isEmpty) {
      return (valid: true, kicked: false, message: null);
    }
    final clientId = await ClientIdService.instance.getOrCreate();
    final base = await _baseUrl();
    try {
      final resp = await _dio.get<Map<String, dynamic>>(
        '$base/api/v1/auth/session-status',
        queryParameters: {'phone': phone, 'clientId': clientId},
        options: Options(
          receiveTimeout: const Duration(seconds: 12),
        ),
      );
      final parsed = PlatformApi.parse(resp.data);
      if (!parsed.ok) {
        return (valid: true, kicked: false, message: null);
      }
      final map = PlatformApi.asMap(parsed.data);
      if (map == null) {
        return (valid: true, kicked: false, message: null);
      }
      if (map['valid'] == true) {
        return (valid: true, kicked: false, message: null);
      }
      if (map['reason'] == 'kicked') {
        final msg = map['message']?.toString().trim();
        return (
          valid: false,
          kicked: true,
          message: msg != null && msg.isNotEmpty
              ? msg
              : _kickedMessageForDevice(map['activeDevice']?.toString()),
        );
      }
      if (map['reason'] == 'not_found') {
        return (
          valid: false,
          kicked: false,
          message: '账号会话已失效，请重新登录',
        );
      }
      return (valid: false, kicked: false, message: null);
    } catch (_) {
      return (valid: true, kicked: false, message: null);
    }
  }

  static String _kickedMessageForDevice(String? activeDevice) {
    if (activeDevice == 'mobile') {
      return '您的账号已在手机端登录，本设备已自动退出';
    }
    if (activeDevice == 'desktop') {
      return '您的账号已在电脑端登录，本设备已自动退出';
    }
    return '您的账号已在其它设备登录，本设备已自动退出';
  }

  static Map<String, dynamic> _authBody(Map<String, dynamic> base) => {
        ...base,
        'deviceType': PlatformHelper.loginDeviceType,
      };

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
    final options = Options(
      validateStatus: (status) => status != null && status < 600,
    );
    try {
      return await _dio.post<Map<String, dynamic>>(
        '$base$path',
        data: data,
        options: options,
      );
    } on DioException catch (e) {
      if (!PlatformApi.shouldRetryRequest(e)) rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 800));
      return await _dio.post<Map<String, dynamic>>(
        '$base$path',
        data: data,
        options: options,
      );
    }
  }

  ({bool ok, String? error}) _parseAuthResponse(
    Response<Map<String, dynamic>> resp, {
    String? baseUrl,
  }) {
    final status = resp.statusCode ?? 0;
    if (status >= 500) {
      final msg = PlatformApi.asMap(resp.data)?['message']?.toString().trim();
      return (
        ok: false,
        error: (msg != null && msg.isNotEmpty)
            ? msg
            : '服务器繁忙（$status），请稍后重试',
      );
    }
    final parsed = PlatformApi.parse(resp.data);
    if (!parsed.ok) {
      return (ok: false, error: parsed.message ?? '请求失败');
    }
    return (ok: true, error: null);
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
        _authBody({
          'phone': p,
          'password': password,
          'clientId': clientId,
          'role': 'owner',
        }),
      );
      final gate = _parseAuthResponse(resp, baseUrl: base);
      if (!gate.ok) {
        return (ok: false, error: gate.error);
      }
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

  /// 修改密码（需已登录）。校验旧密码后写入新密码。
  ///
  /// 服务端约定：`POST /api/v1/auth/change-password`，body:
  /// `{ clientId, oldPassword, newPassword }`。
  /// 服务端通过 clientId 反查当前用户，无需传 phone。
  Future<({bool ok, String? error})> changePassword({
    required String oldPassword,
    required String newPassword,
  }) async {
    final oldPwd = oldPassword.trim();
    final newPwd = newPassword.trim();
    if (oldPwd.isEmpty || newPwd.isEmpty) {
      return (ok: false, error: '请输入原密码和新密码');
    }
    if (newPwd.length < 6) {
      return (ok: false, error: '新密码至少 6 位');
    }
    if (newPwd == oldPwd) {
      return (ok: false, error: '新密码不能与原密码相同');
    }
    if (!await isLoggedIn) {
      return (ok: false, error: '请先登录');
    }
    final base = await _baseUrl();
    final clientId = await ClientIdService.instance.getOrCreate();
    try {
      final resp = await _postAuth(
        '/api/v1/auth/change-password',
        _authBody({
          'clientId': clientId,
          'oldPassword': oldPwd,
          'newPassword': newPwd,
        }),
      );
      final gate = _parseAuthResponse(resp, baseUrl: base);
      if (!gate.ok) {
        return (ok: false, error: gate.error);
      }
      final parsed = PlatformApi.parse(resp.data);
      if (!parsed.ok) {
        return (ok: false, error: parsed.message);
      }
      return (ok: true, error: null);
    } catch (e) {
      return (ok: false, error: PlatformApi.errorMessage(e, baseUrl: base));
    }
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
        _authBody({
          'phone': p,
          'password': password,
          'clientId': clientId,
        }),
      );
      final gate = _parseAuthResponse(resp, baseUrl: base);
      if (!gate.ok) {
        return (ok: false, error: gate.error);
      }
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
      await TeamService.instance.ensureProfileForSync();
      if (map?['team'] == null &&
          PermissionService.profile.role == TeamRole.none) {
        await logout();
        return (
          ok: false,
          error: '无法识别账号身份，请检查网络后重试（员工请确认使用老板分配的密码登录）',
        );
      }
      return (ok: true, error: null);
    } catch (e) {
      return (ok: false, error: PlatformApi.errorMessage(e, baseUrl: base));
    }
  }
}
