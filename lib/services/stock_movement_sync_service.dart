import 'dart:async';

import 'package:dio/dio.dart';

import '../models/stock_movement.dart';
import '../utils/json_coercion.dart';
import 'auth_service.dart';
import 'client_id_service.dart';
import 'database_service.dart';
import 'cloud_cache_refresh.dart';
import 'cloud_cache_sync.dart';
import 'platform_api.dart';
import 'platform_config_service.dart';

/// 库存流水（stock_movements）云端同步。
///
/// 设计：
/// - 团队共享：老板和员工都能看到全部流水（与本地权限保持一致）。
/// - **只追加，不修改**：流水是历史审计数据，云端按 `cloud_uid` 幂等
///   upsert；服务端发现 uid 已存在则忽略本次写入。
/// - 写入时机：StockService 每次成功调整库存后 fire-and-forget 调
///   [pushAsync]；登录/手动同步时 [TeamService.pullAllFromCloud] 调
///   [runFullSync] 拉云端流水补本地缺失。
/// - 数量级：单店每天数十至数百条；客户端单次最多推 500 条 / 单次最多
///   拉 2000 条，足够支撑 95% 团队场景。
class StockMovementSyncService {
  StockMovementSyncService._();
  static final StockMovementSyncService instance =
      StockMovementSyncService._();

  final Dio _dio = PlatformApi.dio();
  bool _running = false;

  Future<String?> _baseUrl() async {
    var base = await PlatformConfigService.instance.getPlatformBaseUrl();
    if (base == null || base.isEmpty) {
      base = PlatformApi.defaultBaseUrl;
    }
    return base;
  }

  /// 推送本地 dirty 流水。
  Future<({bool ok, String? error, int pushed})> pushDirty() async {
    if (!await AuthService.instance.isLoggedIn) {
      return (ok: false, error: '未登录', pushed: 0);
    }
    final dirty = await DatabaseService.instance.listDirtyStockMovements();
    if (dirty.isEmpty) return (ok: true, error: null, pushed: 0);

    final base = await _baseUrl();
    final clientId = await ClientIdService.instance.getOrCreate();
    var pushed = 0;
    String? lastError;
    try {
      // 单次请求最多 100 条，避免单包过大 / 网关超时
      const chunkSize = 100;
      for (var i = 0; i < dirty.length; i += chunkSize) {
        final end =
            (i + chunkSize) < dirty.length ? (i + chunkSize) : dirty.length;
        final chunk = dirty.sublist(i, end);
        final resp = await _dio.post<Map<String, dynamic>>(
          '$base/api/v1/team/stock-movements',
          data: {
            'clientId': clientId,
            'movements': chunk.map((m) {
              return {
                'cloudUid': m.cloudUid,
                'productCode': m.productCode,
                'productName': m.productName,
                'type': m.type.id,
                'quantity': m.quantity,
                'stockBefore': m.stockBefore,
                'stockAfter': m.stockAfter,
                'remark': m.remark,
                'orderNo': m.orderNo,
                'createdByUserId': m.createdByUserId,
                'createdByPhone': m.createdByPhone,
                'createdByName': m.createdByName,
                'createdAt': m.createdAt.toIso8601String(),
              };
            }).toList(),
          },
        );
        final parsed = PlatformApi.parse(resp.data);
        if (!parsed.ok) {
          lastError = parsed.message;
          continue; // 单批失败不影响其他批；下次同步重试
        }
        for (final m in chunk) {
          final uid = m.cloudUid;
          if (uid != null && uid.isNotEmpty) {
            await DatabaseService.instance.markStockMovementSynced(uid);
          }
        }
        pushed += chunk.length;
      }
      return (
        ok: lastError == null,
        error: lastError,
        pushed: pushed,
      );
    } catch (e) {
      return (ok: false, error: PlatformApi.errorMessage(e), pushed: pushed);
    }
  }

  /// 拉云端流水补本地缺失（按 cloud_uid 幂等）。
  Future<({bool ok, String? error, int pulled})> pullFromCloud() async {
    if (!await AuthService.instance.isLoggedIn) {
      return (ok: false, error: '未登录', pulled: 0);
    }
    final base = await _baseUrl();
    final clientId = await ClientIdService.instance.getOrCreate();
    try {
      final resp = await _dio.get<Map<String, dynamic>>(
        '$base/api/v1/team/stock-movements',
        queryParameters: {'clientId': clientId, 'limit': '2000'},
      );
      final parsed = PlatformApi.parse(resp.data);
      if (!parsed.ok) return (ok: false, error: parsed.message, pulled: 0);
      var n = 0;
      final cloudUids = <String>{};
      for (final item in PlatformApi.asList(parsed.data)) {
        if (item is! Map) continue;
        final m = Map<String, dynamic>.from(item);
        final uid = (m['cloudUid'] ?? m['cloud_uid'] ?? '').toString().trim();
        if (uid.isEmpty) continue;
        cloudUids.add(uid);
        final code = (m['productCode'] ?? m['product_code'] ?? '').toString();
        final name = (m['productName'] ?? m['product_name'] ?? '').toString();
        if (code.isEmpty && name.isEmpty) continue;
        final ts = (m['createdAt'] ?? m['created_at'] ?? '').toString();
        final dt = DateTime.tryParse(ts) ??
            DateTime.tryParse('${ts}Z') ??
            DateTime.now();
        final mv = StockMovement(
          cloudUid: uid,
          productId: null, // 云端不传 product_id（不同设备主键不一致）
          productCode: code.isEmpty ? name : code,
          productName: name.isEmpty ? code : name,
          type: StockMovementType.fromId(m['type'] as String?),
          quantity: JsonCoercion.toInt(m['quantity']),
          stockBefore: JsonCoercion.intOrNull(m['stockBefore'] ?? m['stock_before']),
          stockAfter: JsonCoercion.intOrNull(m['stockAfter'] ?? m['stock_after']),
          remark: m['remark'] as String?,
          orderNo: m['orderNo'] as String? ?? m['order_no'] as String?,
          createdByUserId: JsonCoercion.intOrNull(
            m['createdByUserId'] ?? m['created_by_user_id'],
          ),
          createdByPhone:
              m['createdByPhone'] as String? ?? m['created_by_phone'] as String?,
          createdByName:
              m['createdByName'] as String? ?? m['created_by_name'] as String?,
          createdAt: dt,
          cloudDirty: false,
        );
        final rows =
            await DatabaseService.instance.upsertStockMovementFromCloud(mv);
        if (rows > 0) n++;
      }
      final pruned = await DatabaseService.instance
          .reconcileStockMovementsMissingFromCloud(cloudUids);
      return (ok: true, error: null, pulled: n + pruned);
    } catch (e) {
      return (ok: false, error: PlatformApi.errorMessage(e), pulled: 0);
    }
  }

  /// 全同步：先 pull 对齐，再 push dirty。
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

  /// 写入流水后推送并异步拉齐缓存。
  void pushAsync() {
    unawaited(() async {
      try {
        final r = await pushDirty();
        if (r.ok) CloudCacheRefresh.schedulePull();
      } catch (_) {}
    }());
  }
}
