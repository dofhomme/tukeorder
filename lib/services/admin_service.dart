import 'package:dio/dio.dart';

import '../config/app_config.dart';
import 'auth_service.dart';
import 'client_id_service.dart';
import 'platform_api.dart';
import 'platform_config_service.dart';

/// 平台管理员能力：当前仅保留用户管理（注册账号查询/修改/删除）。
///
/// 历史的网商园档口审核与商品上传功能已移除，相关路由
/// `/api/v1/app/admin/stalls` 等也已从服务端下线。
class AdminService {
  AdminService._();
  static final AdminService instance = AdminService._();

  final Dio _dio = PlatformApi.dio();

  Future<bool> get isAdmin async {
    if (!await AuthService.instance.isLoggedIn) return false;
    final phone = await AuthService.instance.loggedInPhone;
    return phone == AppConfig.adminPhone ||
        await AuthService.instance.isAdminFlag;
  }

  Future<Map<String, String>> _adminHeaders() async {
    final phone = await AuthService.instance.loggedInPhone;
    final clientId = await ClientIdService.instance.getOrCreate();
    return {
      'X-Admin-Phone': phone ?? '',
      'X-Client-Id': clientId,
    };
  }

  Future<String> _base() =>
      PlatformConfigService.instance.ensurePlatformBaseUrl();

  Future<({bool ok, String? error, List<AdminUserRow> users})>
      listUsers() async {
    if (!await isAdmin) {
      return (
        ok: false,
        error: '请使用管理员账号登录',
        users: <AdminUserRow>[],
      );
    }
    try {
      final base = await _base();
      final resp = await _dio.get<Map<String, dynamic>>(
        '$base/api/v1/app/admin/users',
        options: Options(headers: await _adminHeaders()),
      );
      final parsed = PlatformApi.parse(resp.data);
      if (!parsed.ok) {
        return (ok: false, error: parsed.message, users: <AdminUserRow>[]);
      }
      final raw = resp.data?['data'];
      if (raw is! List) {
        return (ok: false, error: '列表格式错误', users: <AdminUserRow>[]);
      }
      final users = raw
          .whereType<Map>()
          .map((e) => AdminUserRow.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      return (ok: true, error: null, users: users);
    } catch (e) {
      return (
        ok: false,
        error: PlatformApi.errorMessage(e),
        users: <AdminUserRow>[],
      );
    }
  }

  Future<({bool ok, String? error})> updateUser({
    required int userId,
    String? phone,
    String? password,
    String? nickname,
    String? clientId,
  }) async {
    if (!await isAdmin) return (ok: false, error: '非管理员');
    try {
      final base = await _base();
      final data = <String, dynamic>{};
      if (phone != null && phone.isNotEmpty) data['phone'] = phone;
      if (password != null && password.isNotEmpty) data['password'] = password;
      if (nickname != null) data['nickname'] = nickname;
      if (clientId != null && clientId.isNotEmpty) data['clientId'] = clientId;
      final resp = await _dio.put<Map<String, dynamic>>(
        '$base/api/v1/app/admin/users/$userId',
        data: data,
        options: Options(headers: await _adminHeaders()),
      );
      final parsed = PlatformApi.parse(resp.data);
      return (ok: parsed.ok, error: parsed.message);
    } catch (e) {
      return (ok: false, error: PlatformApi.errorMessage(e));
    }
  }

  Future<({bool ok, String? error})> deleteUser(int userId) async {
    if (!await isAdmin) return (ok: false, error: '非管理员');
    try {
      final base = await _base();
      final resp = await _dio.delete<Map<String, dynamic>>(
        '$base/api/v1/app/admin/users/$userId',
        options: Options(headers: await _adminHeaders()),
      );
      final parsed = PlatformApi.parse(resp.data);
      return (ok: parsed.ok, error: parsed.message);
    } catch (e) {
      return (ok: false, error: PlatformApi.errorMessage(e));
    }
  }
}

class AdminUserRow {
  AdminUserRow({
    required this.id,
    required this.phone,
    required this.clientId,
    this.nickname,
    this.createdAt,
    this.isAdmin = false,
  });

  final int id;
  final String phone;
  final String clientId;
  final String? nickname;
  final String? createdAt;
  final bool isAdmin;

  factory AdminUserRow.fromJson(Map<String, dynamic> json) {
    return AdminUserRow(
      id: json['id'] as int? ?? int.tryParse('${json['id']}') ?? 0,
      phone: json['phone'] as String? ?? '',
      clientId: json['clientId'] as String? ??
          json['client_id'] as String? ??
          '',
      nickname: json['nickname'] as String?,
      createdAt: json['createdAt']?.toString() ??
          json['created_at']?.toString(),
      isAdmin: json['isAdmin'] == true,
    );
  }
}
