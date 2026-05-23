import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/order.dart';
import '../models/product.dart';
import '../models/team_profile.dart';
import 'auth_service.dart';
import 'client_id_service.dart';
import 'category_service.dart';
import 'database_service.dart';
import 'permission_service.dart';
import 'platform_api.dart';
import 'shop_settings_service.dart';
import 'stall_apply_service.dart';

/// 团队：成员管理、云端同步商品/店铺/订单。
class TeamService {
  TeamService._();
  static final TeamService instance = TeamService._();

  static const _kTeamJson = 'team.profile.json';

  final Dio _dio = PlatformApi.dio();

  Future<String?> _baseUrl() async {
    var base = await StallApplyService.instance.getPlatformBaseUrl();
    if (base == null || base.isEmpty) {
      base = PlatformApi.defaultBaseUrl;
    }
    return base;
  }

  Future<void> _saveProfile(TeamProfile profile) async {
    PermissionService.setProfile(profile);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kTeamJson, profile.toJson().toString());
  }

  Future<void> loadCachedProfile() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kTeamJson);
    if (raw == null || raw.isEmpty) {
      PermissionService.clear();
      return;
    }
    try {
      // 简易缓存：从 login 刷新更可靠
      await refreshProfile();
    } catch (_) {
      PermissionService.clear();
    }
  }

  Future<({bool ok, String? error})> refreshProfile() async {
    if (!await AuthService.instance.isLoggedIn) {
      PermissionService.clear();
      return (ok: true, error: null);
    }
    final base = await _baseUrl();
    final clientId = await ClientIdService.instance.getOrCreate();
    try {
      final resp = await _dio.get<Map<String, dynamic>>(
        '$base/api/v1/team/me',
        queryParameters: {'clientId': clientId},
      );
      final parsed = PlatformApi.parse(resp.data);
      if (!parsed.ok) {
        return (ok: false, error: parsed.message);
      }
      final profile = TeamProfile.fromJson(parsed.data);
      await _saveProfile(profile);
      return (ok: true, error: null);
    } catch (e) {
      return (ok: false, error: PlatformApi.errorMessage(e));
    }
  }

  void applyProfileFromLogin(Map<String, dynamic>? teamJson) {
    if (teamJson == null) return;
    _saveProfile(TeamProfile.fromJson(teamJson));
  }

  Future<void> clearOnLogout() async {
    PermissionService.clear();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kTeamJson);
  }

  Future<({bool ok, String? error})> registerMember({
    required String phone,
    required String password,
    required String displayName,
  }) async {
    final base = await _baseUrl();
    final clientId = await ClientIdService.instance.getOrCreate();
    try {
      final resp = await _dio.post<Map<String, dynamic>>(
        '$base/api/v1/team/member/register',
        data: {
          'clientId': clientId,
          'phone': phone,
          'password': password,
          'displayName': displayName,
        },
      );
      final parsed = PlatformApi.parse(resp.data);
      return (ok: parsed.ok, error: parsed.ok ? null : parsed.message);
    } catch (e) {
      return (ok: false, error: PlatformApi.errorMessage(e));
    }
  }

  Future<({bool ok, List<TeamMemberInfo> list, String? error})> listMembers() async {
    final base = await _baseUrl();
    final clientId = await ClientIdService.instance.getOrCreate();
    try {
      final resp = await _dio.get<Map<String, dynamic>>(
        '$base/api/v1/team/members',
        queryParameters: {'clientId': clientId},
      );
      final parsed = PlatformApi.parse(resp.data);
      if (!parsed.ok) {
        return (ok: false, list: <TeamMemberInfo>[], error: parsed.message);
      }
      final list = (parsed.data as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(TeamMemberInfo.fromJson)
          .toList();
      return (ok: true, list: list, error: null);
    } catch (e) {
      return (ok: false, list: <TeamMemberInfo>[], error: PlatformApi.errorMessage(e));
    }
  }

  Future<({bool ok, String? error})> removeMember(int memberRowId) async {
    final base = await _baseUrl();
    final clientId = await ClientIdService.instance.getOrCreate();
    try {
      final resp = await _dio.delete<Map<String, dynamic>>(
        '$base/api/v1/team/members/$memberRowId',
        queryParameters: {'clientId': clientId},
      );
      final parsed = PlatformApi.parse(resp.data);
      return (ok: parsed.ok, error: parsed.ok ? null : parsed.message);
    } catch (e) {
      return (ok: false, error: PlatformApi.errorMessage(e));
    }
  }

  Future<({bool ok, String? error})> updateMemberDisplayName(String name) async {
    final base = await _baseUrl();
    final clientId = await ClientIdService.instance.getOrCreate();
    try {
      final resp = await _dio.put<Map<String, dynamic>>(
        '$base/api/v1/team/member/name',
        data: {'clientId': clientId, 'displayName': name},
      );
      final parsed = PlatformApi.parse(resp.data);
      if (parsed.ok) await refreshProfile();
      return (ok: parsed.ok, error: parsed.ok ? null : parsed.message);
    } catch (e) {
      return (ok: false, error: PlatformApi.errorMessage(e));
    }
  }

  Future<({bool ok, String? error, int count})> uploadCatalogFromLocal() async {
    final products = await DatabaseService.instance.searchProducts('', limit: 10000);
    final base = await _baseUrl();
    final clientId = await ClientIdService.instance.getOrCreate();
    try {
      final resp = await _dio.post<Map<String, dynamic>>(
        '$base/api/v1/team/catalog/upload',
        data: {
          'clientId': clientId,
          'products': products.map((p) => p.toMap()..remove('id')).toList(),
        },
      );
      final parsed = PlatformApi.parse(resp.data);
      final count = parsed.data?['count'] is int
          ? parsed.data!['count'] as int
          : int.tryParse('${parsed.data?['count']}') ?? 0;
      return (ok: parsed.ok, error: parsed.ok ? null : parsed.message, count: count);
    } catch (e) {
      return (ok: false, error: PlatformApi.errorMessage(e), count: 0);
    }
  }

  Future<({bool ok, String? error, int count})> pullCatalogToLocal() async {
    final base = await _baseUrl();
    final clientId = await ClientIdService.instance.getOrCreate();
    try {
      final resp = await _dio.get<Map<String, dynamic>>(
        '$base/api/v1/team/catalog',
        queryParameters: {'clientId': clientId},
      );
      final parsed = PlatformApi.parse(resp.data);
      if (!parsed.ok) {
        return (ok: false, error: parsed.message, count: 0);
      }
      final list = (parsed.data as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map((m) => Product.fromMap({
                'code': m['code'],
                'name': m['name'] ?? m['code'],
                'spec': m['spec'],
                'unit': m['unit'],
                'price': m['price'] ?? 0,
                'cost': m['cost'],
                'category': m['category'],
                'stock': m['stock'],
                'barcode': m['barcode'],
                'remark': m['remark'],
                'updated_at': DateTime.now().millisecondsSinceEpoch,
              }))
          .toList();
      await DatabaseService.instance.upsertProducts(list);
      return (ok: true, error: null, count: list.length);
    } catch (e) {
      return (ok: false, error: PlatformApi.errorMessage(e), count: 0);
    }
  }

  Future<({bool ok, String? error})> uploadShopFromLocal() async {
    final shop = await ShopSettingsService.instance.load();
    final base = await _baseUrl();
    final clientId = await ClientIdService.instance.getOrCreate();
    try {
      final resp = await _dio.post<Map<String, dynamic>>(
        '$base/api/v1/team/shop/upload',
        data: {
          'clientId': clientId,
          'shopName': shop.name,
          'address': shop.address,
          'phone': shop.phone,
          'footer': shop.footer,
        },
      );
      final parsed = PlatformApi.parse(resp.data);
      return (ok: parsed.ok, error: parsed.ok ? null : parsed.message);
    } catch (e) {
      return (ok: false, error: PlatformApi.errorMessage(e));
    }
  }

  Future<({bool ok, String? error})> pullShopToLocal() async {
    final base = await _baseUrl();
    final clientId = await ClientIdService.instance.getOrCreate();
    try {
      final resp = await _dio.get<Map<String, dynamic>>(
        '$base/api/v1/team/shop',
        queryParameters: {'clientId': clientId},
      );
      final parsed = PlatformApi.parse(resp.data);
      if (!parsed.ok) return (ok: false, error: parsed.message);
      final d = parsed.data ?? {};
      if (PermissionService.isTeamMember) {
        final cur = await ShopSettingsService.instance.load();
        await ShopSettingsService.instance.save(cur.copyWith(
          name: d['shopName'] as String? ?? cur.name,
          address: d['address'] as String?,
          phone: d['phone'] as String?,
          footer: d['footer'] as String? ?? cur.footer,
        ));
      }
      return (ok: true, error: null);
    } catch (e) {
      return (ok: false, error: PlatformApi.errorMessage(e));
    }
  }

  Future<({bool ok, String? error})> uploadOrder(Order order) async {
    if (!await AuthService.instance.isLoggedIn) return (ok: true, error: null);
    final base = await _baseUrl();
    final clientId = await ClientIdService.instance.getOrCreate();
    try {
      final resp = await _dio.post<Map<String, dynamic>>(
        '$base/api/v1/team/orders',
        data: {
          'clientId': clientId,
          'orderNo': order.orderNo,
          'customerName': order.customerName,
          'customerPhone': order.customerPhone,
          'remark': order.remark,
          'totalAmount': order.totalAmount,
          'totalQuantity': order.totalQuantity,
          'createdAt': order.createdAt.toIso8601String(),
          'items': order.items
              .map((it) => {
                    'productCode': it.productCode,
                    'productName': it.productName,
                    'spec': it.spec,
                    'unit': it.unit,
                    'price': it.price,
                    'quantity': it.quantity,
                    'subtotal': it.subtotal,
                  })
              .toList(),
        },
      );
      final parsed = PlatformApi.parse(resp.data);
      return (ok: parsed.ok, error: parsed.ok ? null : parsed.message);
    } catch (e) {
      return (ok: false, error: PlatformApi.errorMessage(e));
    }
  }

  /// 成员登录后：拉取老板商品 + 分类 + 店铺设置
  Future<({bool ok, String? error})> syncFromBoss() async {
    final cat = await pullCatalogToLocal();
    if (!cat.ok) return (ok: false, error: cat.error);
    // 分类同步失败不阻断商品同步（兼容未迁移 team_product_categories 的服务器）
    await CategoryService.instance.pullFromCloud();
    final shop = await pullShopToLocal();
    if (!shop.ok) return (ok: false, error: shop.error);
    return (ok: true, error: null);
  }
}
