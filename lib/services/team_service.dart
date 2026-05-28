import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import '../models/order.dart';
import '../models/order_item.dart';
import '../models/product.dart';
import '../models/team_profile.dart';
import 'auth_service.dart';
import 'auth_session_store.dart';
import 'session_guard_service.dart';
import 'client_id_service.dart';
import 'category_service.dart';
import 'customer_service.dart';
import 'database_service.dart';
import 'permission_service.dart';
import 'platform_api.dart';
import 'shop_logo_storage.dart';
import 'shop_settings_service.dart';
import 'platform_config_service.dart';
import 'app_prefs_sync_service.dart';
import '../utils/json_coercion.dart';
import '../utils/tracking_nos_codec.dart';
import 'cloud_sync_queue_service.dart';
import 'data_change_notifier.dart';
import 'delivery_photo_storage.dart';
import 'return_package_sync_service.dart';
import 'stock_movement_sync_service.dart';
import 'user_price_sync_service.dart';

/// 团队：成员管理、云端同步商品/店铺/订单。
class TeamService {
  TeamService._();
  static final TeamService instance = TeamService._();

  static const _kTeamJson = 'team.profile.json';

  /// 供登录态备份读取团队角色缓存。
  static String get teamProfilePrefsKey => _kTeamJson;

  final Dio _dio = PlatformApi.dio();

  Future<String?> _baseUrl() async {
    var base = await PlatformConfigService.instance.getPlatformBaseUrl();
    if (base == null || base.isEmpty) {
      base = PlatformApi.defaultBaseUrl;
    }
    return base;
  }

  Future<void> _saveProfile(TeamProfile profile) async {
    PermissionService.setProfile(profile);
    final prefs = await SharedPreferences.getInstance();
    final json = jsonEncode(profile.toJson());
    await prefs.setString(_kTeamJson, json);
    if (await AuthService.instance.isLoggedIn) {
      final phone = await AuthService.instance.loggedInPhone;
      if (phone != null && phone.isNotEmpty) {
        unawaited(
          AuthSessionStore.instance.saveSession(
            phone: phone,
            userId: await AuthService.instance.userId,
            isAdmin: await AuthService.instance.isAdminFlag,
            teamProfileJson: json,
            clientId: await ClientIdService.instance.getOrCreate(),
          ),
        );
      }
    }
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

  /// 登录后同步前确保团队角色：
  /// - 优先使用云端 `/team/me` 的最新角色；
  /// - 网络失败但本地有缓存角色 → 沿用缓存；
  /// - 缓存也没有 → 保持 `TeamRole.none`（**绝不**再默认成 owner，
  ///   否则成员断网会误获老板权限，泄露老板的商品/订单/店铺数据）。
  Future<void> ensureProfileForSync() async {
    await restoreCachedProfile();
    await refreshProfile();
    // 不再做任何 owner fallback：调用方应通过 PermissionService 判断
    // 当 role == none 时阻断需权限的写操作并提示用户检查网络后重试。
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
        final msg = parsed.message ?? '';
        if (msg.contains('请先登录')) {
          await SessionGuardService.verifyOrKick();
        }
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
        options: Options(
          sendTimeout: const Duration(minutes: 5),
          receiveTimeout: const Duration(minutes: 5),
        ),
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
      await DatabaseService.instance.mergeProductsFromCloud(list);
      final cloudCodes = list.map((p) => p.code.trim()).where((c) => c.isNotEmpty).toSet();
      final pruned = await DatabaseService.instance
          .reconcileProductsMissingFromCloud(cloudCodes);
      if (pruned > 0) {
        DataChangeNotifier.instance.products.bump();
      }
      return (ok: true, error: null, count: list.length + pruned);
    } catch (e) {
      return (ok: false, error: PlatformApi.errorMessage(e), count: 0);
    }
  }

  Future<({bool ok, String? error})> uploadShopFromLocal() async {
    final shop = await ShopSettingsService.instance.load();
    final base = await _baseUrl();
    final clientId = await ClientIdService.instance.getOrCreate();
    final clearLogo = shop.logoPath == null || shop.logoPath!.isEmpty;
    String? logoBase64;
    var skipLogo = clearLogo;
    if (!clearLogo) {
      logoBase64 =
          await ShopLogoStorage.instance.toBase64FromPath(shop.logoPath);
      if (logoBase64 == null) {
        // 电脑端常见：logoPath 指向已删除/旧路径，不应阻断整次同步
        skipLogo = true;
      }
    }
    try {
      final resp = await _dio.post<Map<String, dynamic>>(
        '$base/api/v1/team/shop/upload',
        data: {
          'clientId': clientId,
          'shopName': shop.name,
          'address': shop.address,
          'phone': shop.phone,
          'footer': shop.footer,
          if (skipLogo) 'clearLogo': true,
          if (logoBase64 != null) 'logoBase64': logoBase64,
        },
      );
      final parsed = PlatformApi.parse(resp.data);
      return (ok: parsed.ok, error: parsed.ok ? null : parsed.message);
    } catch (e) {
      return (ok: false, error: PlatformApi.errorMessage(e));
    }
  }

  /// 从云端刷新团队角色与本机展示名（写入 [PermissionService] 与缓存）。
  Future<({bool ok, String? error})> refreshTeamProfileFromServer() async {
    if (!await AuthService.instance.isLoggedIn) {
      return (ok: false, error: '未登录');
    }
    return refreshProfile();
  }

  /// 从云端拉取店铺资料并**覆盖**本地（以服务器为准，避免手机/电脑各存一份不一致）。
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
      if (d['hasShop'] != true) {
        return (ok: true, error: null);
      }
      final shopName = (d['shopName'] as String?)?.trim() ?? '';
      final hasLogo = d['hasLogo'] == true;
      String? logoPath;
      if (hasLogo) {
        final b64 = (d['logoBase64'] as String?)?.trim();
        if (b64 != null && b64.isNotEmpty) {
          logoPath = await ShopLogoStorage.instance.saveFromBase64(b64);
        }
      }
      await ShopSettingsService.instance.save(
        ShopSettings(
          name: shopName.isNotEmpty ? shopName : AppConfig.defaultShopName,
          address: _nullableText(d['address']),
          phone: _nullableText(d['phone']),
          footer: (d['footer'] as String?)?.trim().isNotEmpty == true
              ? (d['footer'] as String).trim()
              : AppConfig.defaultFooter,
          logoPath: logoPath,
        ),
      );
      return (ok: true, error: null);
    } catch (e) {
      return (ok: false, error: PlatformApi.errorMessage(e));
    }
  }

  /// 登录后 / 手动同步后：团队资料 + 店铺均以云端最新为准。
  Future<({bool ok, String? error})> refreshTeamAndShopFromServer() async {
    final profile = await refreshTeamProfileFromServer();
    if (!profile.ok) return profile;
    final shop = await pullShopToLocal();
    if (!shop.ok) return shop;
    return (ok: true, error: null);
  }

  /// 删除云端订单（本地软删/永久删除后调用）。
  Future<({bool ok, String? error})> deleteOrderFromCloud(String orderNo) async {
    if (!await AuthService.instance.isLoggedIn) {
      return (ok: true, error: null);
    }
    final no = orderNo.trim();
    if (no.isEmpty) return (ok: true, error: null);
    final base = await _baseUrl();
    final clientId = await ClientIdService.instance.getOrCreate();
    try {
      final resp = await _dio.post<Map<String, dynamic>>(
        '$base/api/v1/team/orders/delete',
        data: {'clientId': clientId, 'orderNo': no},
      );
      final parsed = PlatformApi.parse(resp.data);
      return (ok: parsed.ok, error: parsed.ok ? null : parsed.message);
    } catch (e) {
      return (ok: false, error: PlatformApi.errorMessage(e));
    }
  }

  String? _nullableText(dynamic raw) {
    if (raw == null) return null;
    final s = raw.toString().trim();
    return s.isEmpty ? null : s;
  }

  Future<({bool ok, String? error})> uploadOrder(Order order) async {
    final r = await uploadOrderDirect(order);
    if (!r.ok) {
      await CloudSyncQueueService.instance.enqueueOrder(order.orderNo);
    } else {
      await CloudSyncQueueService.instance.markSynced(order.orderNo);
    }
    return r;
  }

  Future<({bool ok, String? error})> uploadOrderDirect(Order order) async {
    if (!await AuthService.instance.isLoggedIn) return (ok: true, error: null);
    final base = await _baseUrl();
    final clientId = await ClientIdService.instance.getOrCreate();
    final deliveryB64 = await DeliveryPhotoStorage.instance
        .toBase64FromPath(order.deliveryPhotoPath);
    final clearPhoto =
        order.deliveryPhotoPath == null || order.deliveryPhotoPath!.isEmpty;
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
          'isPaid': order.isPaid,
          'isShipped': order.isShipped,
          'isDelivered': order.isDelivered,
          'trackingNos': TrackingNosCodec.toDb(order.trackingNos),
          if (deliveryB64 != null) 'deliveryPhotoBase64': deliveryB64,
          if (clearPhoto) 'clearDeliveryPhoto': true,
          // 退单语义：本地有列已久（DB v9），现补入云端同步
          'isReturn': order.isReturn,
          if (order.returnForDate != null)
            'returnForDate': order.returnForDate!.toIso8601String(),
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
      if (parsed.ok) {
        // 上传成功才清 dirty，否则保留等待下次 flush 重试
        await DatabaseService.instance
            .markOrderSyncedByOrderNo(order.orderNo);
      }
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

  Order? _orderFromCloudJson(
    Map<String, dynamic> m, {
    String? deliveryPhotoPath,
  }) {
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
          price: JsonCoercion.toDouble(map['price']),
          quantity: JsonCoercion.toDouble(map['quantity']),
          subtotal: map['subtotal'] == null
              ? null
              : JsonCoercion.toDouble(map['subtotal']),
        ));
      }
    }
    final trackingRaw = m['trackingNos'];
    List<String> trackingNos = [];
    if (trackingRaw is String && trackingRaw.trim().isNotEmpty) {
      trackingNos = TrackingNosCodec.fromDb({'tracking_nos': trackingRaw});
    } else if (trackingRaw is List) {
      trackingNos = trackingRaw.map((e) => e.toString()).toList();
    }
    final isReturnRaw = m['isReturn'] ?? m['is_return'];
    final returnForDateRaw = m['returnForDate'] ?? m['return_for_date'];
    return Order(
      orderNo: orderNo,
      customerName: m['customerName'] as String? ?? m['customer_name'] as String?,
      customerPhone:
          m['customerPhone'] as String? ?? m['customer_phone'] as String?,
      remark: m['remark'] as String?,
      totalAmount: JsonCoercion.toDouble(
        m['totalAmount'] ?? m['total_amount'],
      ),
      totalQuantity: JsonCoercion.toInt(
        m['totalQuantity'] ?? m['total_quantity'],
      ),
      createdAt: _parseCloudDateTime(m['createdAt'] ?? m['created_at']),
      createdByUserId: JsonCoercion.intOrNull(
        m['creatorUserId'] ?? m['creator_user_id'],
      ),
      createdByPhone:
          m['creatorPhone'] as String? ?? m['creator_phone'] as String?,
      createdByName: m['creatorName'] as String? ?? m['creator_name'] as String?,
      isPaid: m['isPaid'] == true || JsonCoercion.toInt(m['isPaid']) == 1,
      isShipped: m['isShipped'] == true || JsonCoercion.toInt(m['isShipped']) == 1,
      isDelivered:
          m['isDelivered'] == true || JsonCoercion.toInt(m['isDelivered']) == 1,
      trackingNos: trackingNos,
      deliveryPhotoPath: deliveryPhotoPath,
      // 兼容旧服务端：未返回 isReturn 字段时按 false 处理
      isReturn: isReturnRaw == true || JsonCoercion.toInt(isReturnRaw) == 1,
      returnForDate: returnForDateRaw == null
          ? null
          : (returnForDateRaw.toString().trim().isEmpty
              ? null
              : _parseCloudDateTime(returnForDateRaw)),
      items: items,
    );
  }

  Future<({bool ok, String? error, int count})> pullOrdersToLocal() async {
    final base = await _baseUrl();
    final clientId = await ClientIdService.instance.getOrCreate();
    // 分页：服务端单次最多返回 500 条；循环拉取直到拉不满一页或达到上限。
    // 上限 maxPages 防御性兜底，避免坏服务端返回非递减分页让客户端死循环。
    const pageSize = 500;
    const maxPages = 50; // 总上限 25000 条已超出任何团队的实际订单量
    var count = 0;
    String? lastItemError;
    final cloudOrderNos = <String>{};
    try {
      for (var page = 0; page < maxPages; page++) {
        final resp = await _dio.get<Map<String, dynamic>>(
          '$base/api/v1/team/orders',
          queryParameters: {
            'clientId': clientId,
            'full': '1',
            'limit': '$pageSize',
            'offset': '${page * pageSize}',
          },
        );
        final parsed = PlatformApi.parse(resp.data);
        if (!parsed.ok) {
          // 首页失败按错误返回，否则把已拉到的算成功
          if (page == 0) {
            return (ok: false, error: parsed.message, count: 0);
          }
          lastItemError = parsed.message;
          break;
        }
        final list = PlatformApi.asList(parsed.data);
        if (list.isEmpty) break;
        for (final item in list) {
          if (item is! Map) continue;
          try {
            final map = Map<String, dynamic>.from(item);
            String? photoPath;
            final b64 = map['deliveryPhotoBase64']?.toString();
            if (b64 != null && b64.isNotEmpty) {
              final orderNo =
                  (map['orderNo'] ?? map['order_no'] ?? '').toString();
              photoPath = await DeliveryPhotoStorage.instance
                  .saveFromBase64(b64, orderNo);
            }
            final order =
                _orderFromCloudJson(map, deliveryPhotoPath: photoPath);
            if (order == null) continue;
            cloudOrderNos.add(order.orderNo);
            await DatabaseService.instance.upsertOrderFromCloud(order);
            count++;
          } catch (e) {
            lastItemError = PlatformApi.errorMessage(e);
          }
        }
        // 不满一页说明已到末页
        if (list.length < pageSize) break;
      }
      // 云端已硬删的订单不会出现在列表里：把本地仍显示的「已同步」旧单移入回收站
      final creatorId = PermissionService.isTeamMember
          ? PermissionService.profile.userId
          : null;
      final pruned =
          await DatabaseService.instance.reconcileOrdersMissingFromCloud(
        cloudOrderNos,
        creatorUserId: creatorId,
      );
      if (count > 0 || pruned > 0) {
        DataChangeNotifier.instance.orders.bump();
      }
      return (ok: true, error: lastItemError, count: count);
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
    var attempted = 0;
    String? lastError;
    for (final brief in orders) {
      if (brief.id == null) continue;
      final order = await DatabaseService.instance.getOrderWithItems(brief.id!);
      if (order == null) continue;
      attempted++;
      final r = await uploadOrder(order);
      if (r.ok) {
        count++;
      } else {
        lastError = r.error;
      }
    }
    if (attempted == 0) {
      return (ok: true, error: null, count: 0);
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
    final parts = <String>[];
    final warnings = <String>[];

    final cat = await pullCatalogToLocal();
    if (cat.ok) {
      if (cat.count > 0) parts.add('${cat.count} 个商品');
    } else {
      warnings.add(cat.error ?? '商品同步失败');
    }

    final categories = await CategoryService.instance.pullFromCloud();
    if (categories.ok) {
      if (categories.count > 0) parts.add('${categories.count} 个分类');
    } else {
      warnings.add(categories.error ?? '分类同步失败');
    }

    final shop = await pullShopToLocal();
    if (shop.ok) {
      parts.add('店铺信息');
    } else {
      warnings.add(shop.error ?? '店铺同步失败');
    }

    final orders = await pullOrdersToLocal();
    if (orders.ok) {
      if (orders.count > 0) parts.add('${orders.count} 笔订单');
      if (orders.error != null && orders.error!.isNotEmpty) {
        warnings.add('部分订单未写入：${orders.error}');
      }
    } else {
      warnings.add(orders.error ?? '订单同步失败');
    }

    final appPrefs = await AppPrefsSyncService.instance.pullFromCloud();
    if (appPrefs.ok && appPrefs.applied) {
      parts.add('打印模版与选项');
    } else if (!appPrefs.ok && appPrefs.error != null) {
      warnings.add('打印设置与客户恢复失败：${appPrefs.error}');
    }

    // 退包登记：pull → reconcile → push dirty（云端为准）
    final returnPkg = await ReturnPackageSyncService.instance.runFullSync();
    if (returnPkg.ok) {
      if (returnPkg.pushed > 0 || returnPkg.pulled > 0) {
        final tags = <String>[];
        if (returnPkg.pushed > 0) tags.add('上传 ${returnPkg.pushed}');
        if (returnPkg.pulled > 0) tags.add('下载 ${returnPkg.pulled}');
        parts.add('退包登记（${tags.join('、')}）');
      }
    } else if (returnPkg.error != null) {
      // 退包同步失败不阻断主流程：旧 API（404）或网络断都只记警告
      warnings.add('退包同步：${returnPkg.error}');
    }

    // 个人客户历史价：跨设备同步（按 user_id 隔离，只拉自己的）
    final userPrice = await UserPriceSyncService.instance.runFullSync();
    if (userPrice.ok) {
      if (userPrice.pushed > 0 || userPrice.pulled > 0) {
        final tags = <String>[];
        if (userPrice.pushed > 0) tags.add('上传 ${userPrice.pushed}');
        if (userPrice.pulled > 0) tags.add('下载 ${userPrice.pulled}');
        parts.add('客户历史价（${tags.join('、')}）');
      }
    } else if (userPrice.error != null) {
      // 旧服务端没这个接口时不阻断主流程
      warnings.add('客户历史价：${userPrice.error}');
    }

    // 库存流水：pull → reconcile → push dirty
    final stockMv = await StockMovementSyncService.instance.runFullSync();
    if (stockMv.ok) {
      if (stockMv.pushed > 0 || stockMv.pulled > 0) {
        final tags = <String>[];
        if (stockMv.pushed > 0) tags.add('上传 ${stockMv.pushed}');
        if (stockMv.pulled > 0) tags.add('下载 ${stockMv.pulled}');
        parts.add('库存流水（${tags.join('、')}）');
      }
    } else if (stockMv.error != null) {
      warnings.add('库存流水：${stockMv.error}');
    }

    final customerSync =
        await AppPrefsSyncService.instance.syncCustomersFromCloud();
    if (!customerSync.ok && customerSync.error != null) {
      warnings.add('客户同步失败：${customerSync.error}');
    }
    var customerCount = customerSync.count;
    if (customerCount == 0) {
      customerCount = (await CustomerService.instance.loadAll()).length;
    }
    if (customerCount == 0) {
      final imported =
          await CustomerService.instance.importUniqueFromOrders();
      if (imported > 0) {
        customerCount = imported;
        parts.add('从订单恢复客户 $imported 位');
        if (PermissionService.profile.isOwner) {
          unawaited(AppPrefsSyncService.instance.pushToCloud());
        }
      }
    } else if (customerSync.count > 0) {
      parts.add('客户 $customerCount 位');
    }

    if (parts.isEmpty && warnings.isNotEmpty) {
      return (ok: false, error: warnings.join('；'), summary: '');
    }

    var summary = parts.isEmpty ? '云端数据已同步' : '已同步 ${parts.join('、')}';
    if (warnings.isNotEmpty) {
      summary = '$summary（${warnings.join('；')}）';
    }
    return (
      ok: true,
      error: warnings.isEmpty ? null : warnings.join('；'),
      summary: summary,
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
    final prefsUp = await AppPrefsSyncService.instance.pushToCloud();
    if (prefsUp.ok) {
      parts.add('个人设置');
    } else if (prefsUp.error != null) {
      // 设置备份失败不阻断商品/订单上传（旧版 API 可能未部署 prefs）
      parts.add('设置备份跳过：${prefsUp.error}');
    }
    return (
      ok: true,
      error: null,
      summary: parts.isEmpty ? '本地暂无新数据需上传' : '已上传 ${parts.join('、')}',
    );
  }

  /// 从云端拉取数据覆盖本地（以服务器为准，不上传本地数据）。
  ///
  /// 关键时序：**先 flush 离线队列再 pull**。
  /// - 若先 pull 后 flush，云端会用旧数据覆盖本地刚改但还没推上去的订单
  ///   （例如：员工保存订单 → 立刻断网 → 进入回收站 → 重连网 → pull
  ///   → 本地订单的履约/明细被回滚），属于生产事故级 bug。
  /// - flush 失败的订单仍保留在队列里，finally 块会再尝试一次。
  Future<({bool ok, String? error, String? message})> pullCloudData() async {
    if (!await AuthService.instance.isLoggedIn) {
      return (ok: false, error: '未登录', message: null);
    }
    try {
      await ensureProfileForSync();
      final profile = PermissionService.profile;
      if (profile.role == TeamRole.none) {
        return (
          ok: false,
          error: '无法识别账号角色，请检查网络后重试',
          message: null,
        );
      }

      // 先把所有未推送的本地订单变更同步到云端，避免下一步 pull 覆盖。
      await CloudSyncQueueService.instance.flushPendingOrders();

      final pull = await pullAllFromCloud();
      if (!pull.ok) {
        return (ok: false, error: pull.error, message: null);
      }

      final refresh = await refreshTeamAndShopFromServer();
      final parts = <String>[pull.summary];
      if (!refresh.ok && refresh.error != null) {
        parts.add('资料刷新失败：${refresh.error}');
      }

      return (
        ok: true,
        error: null,
        message: parts.join('；'),
      );
    } catch (e) {
      return (
        ok: false,
        error: PlatformApi.errorMessage(e),
        message: null,
      );
    } finally {
      await CloudSyncQueueService.instance.flushPendingOrders();
    }
  }

  /// 同 [pullCloudData]。
  Future<({bool ok, String? error, String? message})> syncCloudData() =>
      pullCloudData();

  /// 登录后必须从云端同步。
  Future<({bool ok, String? error, String? message})> syncAfterLogin() =>
      pullCloudData();

  /// 成员登录后：拉取老板商品 + 分类 + 店铺设置 + 订单
  Future<({bool ok, String? error})> syncFromBoss() async {
    final r = await pullAllFromCloud();
    return (ok: r.ok, error: r.error);
  }
}
