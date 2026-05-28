import 'dart:async';

import 'package:dio/dio.dart';

import '../utils/json_coercion.dart';
import 'auth_service.dart';
import 'client_id_service.dart';
import 'database_service.dart';
import 'cloud_cache_refresh.dart';
import 'cloud_cache_sync.dart';
import 'platform_api.dart';
import 'platform_config_service.dart';

/// 客户历史价（每个用户对各货号的成交价记忆）云端同步。
///
/// 设计：
/// - 服务端按当前登录用户 `user['id']` 隔离存储；客户端不需要传 user_key
///   （服务端用 `uid:{userId}` 作为唯一键），防止泄露他人记忆价。
/// - 客户端只同步 `user_key = uid:{自己 userId}` 的本地行；未登录场景
///   `client:{clientId}` 的本地行不上云。
/// - 双向：push 本地 dirty + pull 云端最新（按 updated_at 合并）。
/// - 跨设备：用同一手机号登录另一台设备，pull 会把云端价格灌进本地。
class UserPriceSyncService {
  UserPriceSyncService._();
  static final UserPriceSyncService instance = UserPriceSyncService._();

  final Dio _dio = PlatformApi.dio();
  bool _running = false;

  Future<String?> _baseUrl() async {
    var base = await PlatformConfigService.instance.getPlatformBaseUrl();
    if (base == null || base.isEmpty) {
      base = PlatformApi.defaultBaseUrl;
    }
    return base;
  }

  /// 当前登录用户对应的 user_key（与 [UserPriceMemoryService.currentUserKey]
  /// 同步）。未登录返回 null。
  Future<String?> _loggedInUserKey() async {
    final userId = await AuthService.instance.userId;
    if (userId == null) return null;
    return 'uid:$userId';
  }

  /// 推送本地 dirty 历史价到云端。
  Future<({bool ok, String? error, int pushed})> pushDirty() async {
    if (!await AuthService.instance.isLoggedIn) {
      return (ok: false, error: '未登录', pushed: 0);
    }
    final userKey = await _loggedInUserKey();
    if (userKey == null) return (ok: true, error: null, pushed: 0);
    final dirty = await DatabaseService.instance.listDirtyUserPrices(userKey);
    if (dirty.isEmpty) return (ok: true, error: null, pushed: 0);

    final base = await _baseUrl();
    final clientId = await ClientIdService.instance.getOrCreate();
    try {
      final resp = await _dio.post<Map<String, dynamic>>(
        '$base/api/v1/team/user-prices',
        data: {
          'clientId': clientId,
          'prices': dirty.map((r) {
            final ts = (r['updated_at'] as int?) ?? 0;
            return {
              'productCode': r['product_code'],
              'price': r['price'],
              'updatedAt': DateTime.fromMillisecondsSinceEpoch(ts)
                  .toUtc()
                  .toIso8601String(),
            };
          }).toList(),
        },
      );
      final parsed = PlatformApi.parse(resp.data);
      if (!parsed.ok) {
        return (ok: false, error: parsed.message, pushed: 0);
      }
      final codes = dirty.map((r) => r['product_code'] as String).toList();
      await DatabaseService.instance.markUserPricesSynced(userKey, codes);
      return (ok: true, error: null, pushed: dirty.length);
    } catch (e) {
      return (ok: false, error: PlatformApi.errorMessage(e), pushed: 0);
    }
  }

  /// 从云端拉自己的历史价合并到本地。
  Future<({bool ok, String? error, int pulled})> pullFromCloud() async {
    if (!await AuthService.instance.isLoggedIn) {
      return (ok: false, error: '未登录', pulled: 0);
    }
    final userKey = await _loggedInUserKey();
    if (userKey == null) return (ok: true, error: null, pulled: 0);
    final base = await _baseUrl();
    final clientId = await ClientIdService.instance.getOrCreate();
    try {
      final resp = await _dio.get<Map<String, dynamic>>(
        '$base/api/v1/team/user-prices',
        queryParameters: {'clientId': clientId},
      );
      final parsed = PlatformApi.parse(resp.data);
      if (!parsed.ok) return (ok: false, error: parsed.message, pulled: 0);
      var n = 0;
      final cloudCodes = <String>{};
      for (final item in PlatformApi.asList(parsed.data)) {
        if (item is! Map) continue;
        final m = Map<String, dynamic>.from(item);
        final code = (m['productCode'] ?? m['product_code'] ?? '')
            .toString()
            .trim();
        if (code.isEmpty) continue;
        cloudCodes.add(code);
        final price = JsonCoercion.toDouble(m['price']);
        final updRaw = (m['updatedAt'] ?? m['updated_at'] ?? '').toString();
        final dt = DateTime.tryParse(updRaw) ??
            DateTime.tryParse('${updRaw}Z') ??
            DateTime.now();
        await DatabaseService.instance.upsertUserPriceFromCloud(
          userKey: userKey,
          productCode: code,
          price: price,
          updatedAtMs: dt.millisecondsSinceEpoch,
        );
        n++;
      }
      final pruned = await DatabaseService.instance
          .reconcileUserPricesMissingFromCloud(userKey, cloudCodes);
      return (ok: true, error: null, pulled: n + pruned);
    } catch (e) {
      return (ok: false, error: PlatformApi.errorMessage(e), pulled: 0);
    }
  }

  /// 一键全同步：先 pull 对齐缓存，再 push 本地 dirty。
  Future<({bool ok, String? error, int pushed, int pulled})>
      runFullSync() async {
    if (_running) {
      return (ok: true, error: null, pushed: 0, pulled: 0);
    }
    _running = true;
    try {
      return await runPullThenPush(
        pull: pullFromCloud,
        pushDirty: pushDirty,
      );
    } finally {
      _running = false;
    }
  }

  /// 写历史价后推送并异步拉齐云端缓存。
  void pushAsync() {
    unawaited(() async {
      try {
        final r = await pushDirty();
        if (r.ok) CloudCacheRefresh.schedulePull();
      } catch (_) {}
    }());
  }
}
