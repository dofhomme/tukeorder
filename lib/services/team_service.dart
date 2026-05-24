import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/order.dart';
import '../models/order_item.dart';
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
    await prefs.setString(_kTeamJson, jsonEncode(profile.toJson()));
  }

  /// 离线或网络失败时恢复上次缓存的团队角色
  Future<bool> restoreCachedProfile() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kTeamJson);
    if (raw == null || raw.isEmpty) return false;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return false;
      PermissionService.setProfile(
        TeamProfile.fromJson(Map<String, dynamic>.from(decoded)),
      );
      return PermissionService.profile.role != TeamRole.none;
    } catch (_) {
      return false;
    }
  }

  Future<void> loadCachedProfile() async {
    await restoreCachedProfile();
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
        await restoreCachedProfile();
        return (ok: false, error: parsed.message);
      }
      final profile = TeamProfile.fromJson(PlatformApi.asMap(parsed.data));
      await _saveProfile(profile);
      return (ok: true, error: null);
    } catch (e) {
      await restoreCachedProfile();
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
      final list = PlatformApi.asList(parsed.data)
          .whereType<Map>()
          .map((e) => TeamMemberInfo.fromJson(Map<String, dynamic>.from(e)))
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
      final body = PlatformApi.asMap(parsed.data);
      final count = body?['count'] is int
          ? body!['count'] as int
          : int.tryParse('${body?['count']}') ?? 0;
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
      final list = <Product>[];
      for (final item in PlatformApi.asList(parsed.data)) {
        if (item is! Map) continue;
        try {
          list.add(Product.fromJson(Map<String, dynamic>.from(item)));
        } catch (_) {}
      }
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
      final d = PlatformApi.asMap(parsed.data) ?? {};
      final cur = await ShopSettingsService.instance.load();
      await ShopSettingsService.instance.save(cur.copyWith(
        name: d['shopName'] as String? ?? cur.name,
        address: d['address'] as String?,
        phone: d['phone'] as String?,
        footer: d['footer'] as String? ?? cur.footer,
        logoPath: cur.logoPath,
      ));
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

  DateTime _parseCloudDateTime(dynamic raw) {
    if (raw == null) return DateTime.now();
    if (raw is int) return DateTime.fromMillisecondsSinceEpoch(raw);
    final s = raw.toString().trim();
    if (s.isEmpty) return DateTime.now();
    final dt = DateTime.tryParse(s);
    if (dt != null) return dt;
    return DateTime.tryParse('${s}Z') ?? DateTime.now();
  }

  Order? _orderFromCloudJson(Map<String, dynamic> m) {
    final orderNo = (m['orderNo'] ?? m['order_no'] ?? '').toString().trim();
    if (orderNo.isEmpty) return null;
    final itemsRaw = m['items'];
    final items = <OrderItem>[];
    if (itemsRaw is List) {
      for (final it in itemsRaw) {
        if (it is! Map) continue;
        final map = Map<String, dynamic>.from(it);
        final code = (map['productCode'] ?? map['product_code'] ?? '').toString();
        final name = (map['productName'] ?? map['product_name'] ?? '').toString();
        if (code.isEmpty && name.isEmpty) continue;
        items.add(OrderItem(
          productCode: code.isEmpty ? name : code,
          productName: name.isEmpty ? code : name,
          spec: map['spec'] as String?,
          unit: map['unit'] as String?,
          price: (map['price'] as num?)?.toDouble() ?? 0,
          quantity: (map['quantity'] as num?)?.toDouble() ?? 0,
          subtotal: (map['subtotal'] as num?)?.toDouble(),
        ));
      }
    }
    return Order(
      orderNo: orderNo,
      customerName: m['customerName'] as String? ?? m['customer_name'] as String?,
      customerPhone:
          m['customerPhone'] as String? ?? m['customer_phone'] as String?,
      remark: m['remark'] as String?,
      totalAmount: (m['totalAmount'] as num?)?.toDouble() ??
          (m['total_amount'] as num?)?.toDouble() ??
          0,
      totalQuantity: (m['totalQuantity'] as num?)?.toInt() ??
          (m['total_quantity'] as num?)?.toInt() ??
          0,
      createdAt: _parseCloudDateTime(m['createdAt'] ?? m['created_at']),
      createdByUserId: m['creatorUserId'] as int? ?? m['creator_user_id'] as int?,
      createdByPhone:
          m['creatorPhone'] as String? ?? m['creator_phone'] as String?,
      createdByName: m['creatorName'] as String? ?? m['creator_name'] as String?,
      items: items,
    );
  }

  Future<({bool ok, String? error, int count})> pullOrdersToLocal() async {
    final base = await _baseUrl();
    final clientId = await ClientIdService.instance.getOrCreate();
    try {
      final resp = await _dio.get<Map<String, dynamic>>(
        '$base/api/v1/team/orders',
        queryParameters: {'clientId': clientId, 'full': '1'},
      );
      final parsed = PlatformApi.parse(resp.data);
      if (!parsed.ok) {
        return (ok: false, error: parsed.message, count: 0);
      }
      var count = 0;
      for (final item in PlatformApi.asList(parsed.data)) {
        if (item is! Map) continue;
        final order = _orderFromCloudJson(Map<String, dynamic>.from(item));
        if (order == null) continue;
        await DatabaseService.instance.upsertOrderFromCloud(order);
        count++;
      }
      return (ok: true, error: null, count: count);
    } catch (e) {
      return (ok: false, error: PlatformApi.errorMessage(e), count: 0);
    }
  }

  Future<({bool ok, String? error, int count})> uploadAllLocalOrders() async {
    if (!await AuthService.instance.isLoggedIn) {
      return (ok: false, error: '请先登录', count: 0);
    }
    final orders = await DatabaseService.instance.recentOrders(limit: 10000);
    var count = 0;
    String? lastError;
    for (final brief in orders) {
      if (brief.id == null) continue;
      final order = await DatabaseService.instance.getOrderWithItems(brief.id!);
      if (order == null) continue;
      final r = await uploadOrder(order);
      if (r.ok) {
        count++;
      } else {
        lastError = r.error;
      }
    }
    if (count == 0 && lastError != null) {
      return (ok: false, error: lastError, count: 0);
    }
    return (ok: true, error: lastError, count: count);
  }

  /// 云端 → 本地：商品、分类、店铺、订单
  Future<({bool ok, String? error, String summary})> pullAllFromCloud() async {
    if (!await AuthService.instance.isLoggedIn) {
      return (ok: false, error: '请先登录', summary: '');
    }
    final cat = await pullCatalogToLocal();
    if (!cat.ok) {
      return (ok: false, error: cat.error ?? '商品同步失败', summary: '');
    }
    await CategoryService.instance.pullFromCloud();
    final shop = await pullShopToLocal();
    if (!shop.ok) {
      return (ok: false, error: shop.error ?? '店铺同步失败', summary: '');
    }
    final orders = await pullOrdersToLocal();
    if (!orders.ok) {
      return (ok: false, error: orders.error ?? '订单同步失败', summary: '');
    }
    return (
      ok: true,
      error: null,
      summary: '已同步 ${cat.count} 个商品、${orders.count} 笔订单及店铺信息',
    );
  }

  /// 本地 → 云端（老板）：商品、分类、店铺、订单
  Future<({bool ok, String? error, String summary})> pushAllToCloud() async {
    if (!await AuthService.instance.isLoggedIn) {
      return (ok: false, error: '请先登录', summary: '');
    }
    if (!PermissionService.profile.isOwner) {
      return (ok: false, error: '仅老板可上传全部数据', summary: '');
    }
    final parts = <String>[];
    final products = await DatabaseService.instance.searchProducts('', limit: 10000);
    if (products.isNotEmpty) {
      final cat = await uploadCatalogFromLocal();
      if (!cat.ok) {
        return (ok: false, error: cat.error ?? '商品上传失败', summary: '');
      }
      parts.add('${cat.count} 个商品');
    }
    final categories = await CategoryService.instance.listLocal();
    if (categories.isNotEmpty) {
      final uploaded =
          await CategoryService.instance.uploadToCloud(pullAfterUpload: false);
      if (!uploaded.ok) {
        return (ok: false, error: uploaded.error ?? '分类上传失败', summary: '');
      }
      parts.add('${uploaded.count} 个分类');
    }
    final shop = await ShopSettingsService.instance.load();
    if (shop.name.trim().isNotEmpty) {
      final shopUp = await uploadShopFromLocal();
      if (!shopUp.ok) {
        return (ok: false, error: shopUp.error ?? '店铺上传失败', summary: '');
      }
      parts.add('店铺信息');
    }
    final orders = await uploadAllLocalOrders();
    if (!orders.ok) {
      return (ok: false, error: orders.error ?? '订单上传失败', summary: '');
    }
    if (orders.count > 0) {
      parts.add('${orders.count} 笔订单');
    }
    return (
      ok: true,
      error: null,
      summary: parts.isEmpty ? '本地暂无新数据需上传' : '已上传 ${parts.join('、')}',
    );
  }

  /// 双向同步云端数据：老板上传本地后拉取；成员上传订单后拉取
  Future<({bool ok, String? error, String? message})> syncCloudData() async {
    if (!await AuthService.instance.isLoggedIn) {
      return (ok: false, error: '未登录', message: null);
    }
    await refreshProfile();
    final profile = PermissionService.profile;
    final parts = <String>[];

    if (profile.isOwner) {
      final push = await pushAllToCloud();
      if (push.ok) {
        if (push.summary.isNotEmpty) parts.add(push.summary);
      } else {
        parts.add('上传失败：${push.error ?? "未知错误"}');
      }
    } else if (profile.isMember) {
      final orders = await uploadAllLocalOrders();
      if (!orders.ok && orders.error != null) {
        return (ok: false, error: orders.error, message: null);
      }
      if (orders.count > 0) {
        parts.add('已上传 ${orders.count} 笔订单');
      }
    }

    final pull = await pullAllFromCloud();
    if (!pull.ok) {
      return (ok: false, error: pull.error, message: null);
    }
    parts.add(pull.summary);

    return (
      ok: true,
      error: null,
      message: parts.isEmpty ? '云端数据已同步' : parts.join('；'),
    );
  }

  /// 登录后自动同步（同 [syncCloudData]）
  Future<({bool ok, String? error, String? message})> syncAfterLogin() =>
      syncCloudData();

  /// 成员登录后：拉取老板商品 + 分类 + 店铺设置 + 订单
  Future<({bool ok, String? error})> syncFromBoss() async {
    final r = await pullAllFromCloud();
    return (ok: r.ok, error: r.error);
  }
}
