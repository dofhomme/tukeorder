import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import '../models/product.dart';
import 'auth_service.dart';
import 'client_id_service.dart';
import 'platform_api.dart';
import 'stall_apply_service.dart';

/// 管理员：待审核列表、上传商品、驳回（须管理员手机号登录）
class AdminService {
  AdminService._();
  static final AdminService instance = AdminService._();

  static const _kWsyCookie = 'admin.wsy_cookie';

  final Dio _dio = PlatformApi.dio();

  Future<bool> get isAdmin async {
    if (!await AuthService.instance.isLoggedIn) return false;
    final phone = await AuthService.instance.loggedInPhone;
    return phone == AppConfig.adminPhone || await AuthService.instance.isAdminFlag;
  }

  Future<String?> getWsyCookie() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_kWsyCookie);
  }

  Future<void> setWsyCookie(String cookie) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kWsyCookie, cookie.trim());
  }

  Future<Map<String, String>> _adminHeaders() async {
    final phone = await AuthService.instance.loggedInPhone;
    final clientId = await ClientIdService.instance.getOrCreate();
    return {
      'X-Admin-Phone': phone ?? '',
      'X-Client-Id': clientId,
    };
  }

  Future<String> _base() => StallApplyService.instance.ensurePlatformBaseUrl();

  /// 待审核 / 全部申请列表
  Future<({bool ok, String? error, List<AdminStallRow> rows})> listStalls({
    String? status,
  }) async {
    if (!await isAdmin) {
      return (ok: false, error: '请使用管理员账号登录', rows: <AdminStallRow>[]);
    }
    try {
      final base = await _base();
      final resp = await _dio.get<Map<String, dynamic>>(
        '$base/api/v1/app/admin/stalls',
        queryParameters: (status != null && status.isNotEmpty)
            ? {'status': status}
            : null,
        options: Options(headers: await _adminHeaders()),
      );
      final parsed = PlatformApi.parse(resp.data);
      if (!parsed.ok) {
        return (ok: false, error: parsed.message, rows: <AdminStallRow>[]);
      }
      final raw = parsed.data ?? resp.data?['data'];
      if (raw is! List) {
        return (ok: false, error: '列表格式错误', rows: <AdminStallRow>[]);
      }
      final rows = raw
          .whereType<Map>()
          .map((e) => AdminStallRow.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      return (ok: true, error: null, rows: rows);
    } catch (e) {
      return (ok: false, error: PlatformApi.errorMessage(e), rows: <AdminStallRow>[]);
    }
  }

  /// 上传商品并自动审核通过（目标用户的 clientId）
  Future<({bool ok, String? error, int? count})> uploadProducts({
    required String targetClientId,
    required List<Product> products,
  }) async {
    if (!await isAdmin) {
      return (ok: false, error: '非管理员', count: null);
    }
    if (products.isEmpty) {
      return (ok: false, error: '没有商品可上传', count: null);
    }
    try {
      final base = await _base();
      final items = products
          .map((p) => {
                'code': p.code,
                'name': p.name,
                'spec': p.spec,
                'unit': p.unit,
                'price': p.price,
                'cost': p.cost,
                'category': p.category,
                'stock': p.stock,
                'barcode': p.barcode,
                'remark': p.remark,
              })
          .toList();
      final resp = await _dio.post<Map<String, dynamic>>(
        '$base/api/v1/app/admin/products/upload',
        data: {'clientId': targetClientId, 'products': items},
        options: Options(headers: await _adminHeaders()),
      );
      final parsed = PlatformApi.parse(resp.data);
      if (!parsed.ok) {
        return (ok: false, error: parsed.message, count: null);
      }
      final body = PlatformApi.asMap(parsed.data);
      final count = body?['count'] as int? ??
          int.tryParse('${body?['count']}');
      return (ok: true, error: parsed.message, count: count);
    } catch (e) {
      return (ok: false, error: PlatformApi.errorMessage(e), count: null);
    }
  }

  Future<({bool ok, String? error, List<AdminUserRow> users})> listUsers() async {
    if (!await isAdmin) {
      return (ok: false, error: '请使用管理员账号登录', users: <AdminUserRow>[]);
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
      return (ok: false, error: PlatformApi.errorMessage(e), users: <AdminUserRow>[]);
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

  Future<({bool ok, String? error})> rejectStall({
    required String targetClientId,
    String message = '审核未通过',
  }) async {
    if (!await isAdmin) {
      return (ok: false, error: '非管理员');
    }
    try {
      final base = await _base();
      final resp = await _dio.post<Map<String, dynamic>>(
        '$base/api/v1/app/admin/stall/status',
        data: {
          'clientId': targetClientId,
          'status': 'rejected',
          'message': message,
        },
        options: Options(headers: await _adminHeaders()),
      );
      final parsed = PlatformApi.parse(resp.data);
      return (ok: parsed.ok, error: parsed.message);
    } catch (e) {
      return (ok: false, error: PlatformApi.errorMessage(e));
    }
  }
}

class AdminStallRow {
  AdminStallRow({
    required this.id,
    required this.phone,
    required this.clientId,
    required this.stallUrl,
    this.stallId,
    required this.status,
    this.remark,
    this.adminMessage,
    this.submittedAt,
  });

  final int id;
  final String phone;
  final String clientId;
  final String stallUrl;
  final String? stallId;
  final String status;
  final String? remark;
  final String? adminMessage;
  final String? submittedAt;

  factory AdminStallRow.fromJson(Map<String, dynamic> json) {
    return AdminStallRow(
      id: json['id'] as int? ?? 0,
      phone: json['phone'] as String? ?? '',
      clientId: json['client_id'] as String? ?? json['clientId'] as String? ?? '',
      stallUrl: json['stall_url'] as String? ?? json['stallUrl'] as String? ?? '',
      stallId: json['stall_id'] as String? ?? json['stallId'] as String?,
      status: json['status'] as String? ?? 'pending',
      remark: json['remark'] as String?,
      adminMessage: json['admin_message'] as String? ?? json['adminMessage'] as String?,
      submittedAt: json['submitted_at']?.toString() ?? json['submittedAt']?.toString(),
    );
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
      clientId: json['clientId'] as String? ?? json['client_id'] as String? ?? '',
      nickname: json['nickname'] as String?,
      createdAt: json['createdAt']?.toString() ?? json['created_at']?.toString(),
      isAdmin: json['isAdmin'] == true,
    );
  }
}
