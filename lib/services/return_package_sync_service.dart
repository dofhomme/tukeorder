import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

import '../models/return_package.dart';
import 'auth_service.dart';
import 'cloud_cache_refresh.dart';
import 'cloud_cache_sync.dart';
import 'data_change_notifier.dart';
import 'client_id_service.dart';
import 'database_service.dart';
import 'platform_api.dart';
import 'platform_config_service.dart';

/// 退包登记云端同步。
///
/// 与订单同步模式保持一致：
/// - **单条 upsert**：`POST /api/v1/team/return-packages`
/// - **全量 pull**：`GET  /api/v1/team/return-packages?clientId=&full=1`
/// - **硬删**：`POST /api/v1/team/return-packages/delete`
///
/// 与订单不同：**退包数据团队共享**（员工也能看老板/同事的退包），
/// 因为退包是档口的日常协作场景，所有人都需要看到全部包裹状态。
class ReturnPackageSyncService {
  ReturnPackageSyncService._();
  static final ReturnPackageSyncService instance = ReturnPackageSyncService._();

  final Dio _dio = PlatformApi.dio();

  /// 同一 cloud_uid 的 push 串行排队，避免「先 update 后 markHandled」时
  /// 后一次被跳过、云端仍停留在未处理状态。
  static final Map<String, Future<void>> _pushChain = {};

  /// 整体后台同步是否正在跑（避免短时间重复 pull/push）。
  static bool _fullSyncRunning = false;

  Future<String?> _baseUrl() async {
    final base = await PlatformConfigService.instance.getPlatformBaseUrl();
    if (base == null || base.isEmpty) return PlatformApi.defaultBaseUrl;
    return base;
  }

  // -------------------- 推送：单条 upsert / 删除 --------------------

  /// 同步推送单条到云端。成功后把本地 cloud_dirty 置 0。
  ///
  /// 推送前 **重新读库** 取最新 is_handled / handled_at，避免调用方
  /// 传入过期的 [pkg] 快照。同一 cloud_uid 串行排队，不会丢后到的修改。
  Future<({bool ok, String? error})> pushOne(ReturnPackage pkg) async {
    if (!await AuthService.instance.isLoggedIn) {
      return (ok: false, error: '未登录');
    }
    final uid = (pkg.cloudUid ?? '').trim();
    final id = pkg.id;
    if (uid.isEmpty || id == null) {
      return (ok: false, error: '记录缺少 cloud_uid 或本地 id');
    }

    final previous = _pushChain[uid] ?? Future<void>.value();
    final gate = Completer<void>();
    _pushChain[uid] = gate.future;
    await previous;

    try {
      final fresh = await DatabaseService.instance.getReturnPackage(id);
      if (fresh == null) {
        return (ok: false, error: '本地记录不存在');
      }
      final freshUid = (fresh.cloudUid ?? '').trim();
      if (freshUid.isEmpty) {
        return (ok: false, error: '记录缺少 cloud_uid');
      }
      final pushedUpdatedAt = fresh.updatedAt.millisecondsSinceEpoch;

      final base = await _baseUrl();
      final clientId = await ClientIdService.instance.getOrCreate();
      try {
        final resp = await _dio.post<Map<String, dynamic>>(
          '$base/api/v1/team/return-packages',
          data: {
            'clientId': clientId,
            'cloudUid': freshUid,
            'trackingNo': fresh.trackingNo,
            'carrier': fresh.carrier,
            'packageCount': fresh.packageCount,
            'items': fresh.items.map((e) => e.toJson()).toList(),
            'remark': fresh.remark,
            'isHandled': fresh.isHandled,
            'handledAt': fresh.handledAt?.toIso8601String(),
            'createdAt': fresh.createdAt.toIso8601String(),
            'updatedAt': fresh.updatedAt.toIso8601String(),
            'deletedAt': fresh.deletedAt?.toIso8601String(),
          },
        );
        final parsed = PlatformApi.parse(resp.data);
        if (parsed.ok) {
          // 推送过程中若又有新修改（updated_at 变了），不能清 dirty
          await DatabaseService.instance.markReturnPackageSyncedIfUnchanged(
            id,
            expectedUpdatedAtMs: pushedUpdatedAt,
          );
          return (ok: true, error: null);
        }
        return (ok: false, error: parsed.message);
      } catch (e) {
        return (ok: false, error: PlatformApi.errorMessage(e));
      }
    } finally {
      gate.complete();
      if (identical(_pushChain[uid], gate.future)) {
        _pushChain.remove(uid);
      }
    }
  }

  /// 永久从云端删除（用于「回收站永久删除」/「立即清空」场景）。
  ///
  /// **幂等**：cloud_uid 不存在时也返回 ok。
  Future<({bool ok, String? error})> deleteOnCloud(String cloudUid) async {
    final uid = cloudUid.trim();
    if (uid.isEmpty) return (ok: true, error: null);
    if (!await AuthService.instance.isLoggedIn) {
      return (ok: false, error: '未登录');
    }
    final base = await _baseUrl();
    final clientId = await ClientIdService.instance.getOrCreate();
    try {
      final resp = await _dio.post<Map<String, dynamic>>(
        '$base/api/v1/team/return-packages/delete',
        data: {'clientId': clientId, 'cloudUid': uid},
      );
      final parsed = PlatformApi.parse(resp.data);
      return (ok: parsed.ok, error: parsed.ok ? null : parsed.message);
    } catch (e) {
      return (ok: false, error: PlatformApi.errorMessage(e));
    }
  }

  /// 把本地所有 cloud_dirty=1 的记录推到云端。
  ///
  /// 不抛异常，逐条尝试，单条失败不影响其它条；最后返回成功条数。
  Future<({bool ok, String? error, int count})> pushDirty() async {
    if (!await AuthService.instance.isLoggedIn) {
      return (ok: false, error: '未登录', count: 0);
    }
    final dirties = await DatabaseService.instance.listDirtyReturnPackages();
    if (dirties.isEmpty) {
      return (ok: true, error: null, count: 0);
    }
    var ok = 0;
    String? lastErr;
    for (final p in dirties) {
      final r = await pushOne(p);
      if (r.ok) {
        ok++;
      } else {
        lastErr = r.error;
      }
    }
    return (ok: lastErr == null, error: lastErr, count: ok);
  }

  // -------------------- 拉取：云端 → 本地 --------------------

  /// 从云端拉取整个团队的退包记录，按 cloud_uid 在本地 upsert。
  ///
  /// 本地 cloud_dirty=1 的记录会被跳过（保留本地未推送修改）。
  /// 云端返回包含 deleted_at 字段，本地会同步设置 → 实现「软删跨设备同步」。
  Future<({bool ok, String? error, int count})> pullFromCloud() async {
    if (!await AuthService.instance.isLoggedIn) {
      return (ok: false, error: '未登录', count: 0);
    }
    final base = await _baseUrl();
    final clientId = await ClientIdService.instance.getOrCreate();
    try {
      final resp = await _dio.get<Map<String, dynamic>>(
        '$base/api/v1/team/return-packages',
        queryParameters: {'clientId': clientId, 'full': '1'},
      );
      final parsed = PlatformApi.parse(resp.data);
      if (!parsed.ok) {
        return (ok: false, error: parsed.message, count: 0);
      }
      var count = 0;
      final cloudUids = <String>{};
      for (final raw in PlatformApi.asList(parsed.data)) {
        if (raw is! Map) continue;
        final pkg = _packageFromCloudJson(Map<String, dynamic>.from(raw));
        if (pkg == null) continue;
        final uid = (pkg.cloudUid ?? '').trim();
        if (uid.isNotEmpty) cloudUids.add(uid);
        final n =
            await DatabaseService.instance.upsertReturnPackageFromCloud(pkg);
        if (n > 0) count++;
      }
      final pruned = await DatabaseService.instance
          .reconcileReturnPackagesMissingFromCloud(cloudUids);
      if (pruned > 0) {
        DataChangeNotifier.instance.returnPackages.bump();
      }
      return (ok: true, error: null, count: count + pruned);
    } catch (e) {
      return (ok: false, error: PlatformApi.errorMessage(e), count: 0);
    }
  }

  ReturnPackage? _packageFromCloudJson(Map<String, dynamic> m) {
    final uid = (m['cloudUid'] ?? m['cloud_uid'] ?? '').toString().trim();
    if (uid.isEmpty) return null;
    final trackingNo =
        (m['trackingNo'] ?? m['tracking_no'] ?? '').toString().trim();
    if (trackingNo.isEmpty) return null;

    final itemsRaw = m['items'] ?? m['items_json'];
    final items = <ReturnPackageItem>[];
    if (itemsRaw is List) {
      for (final it in itemsRaw) {
        if (it is! Map) continue;
        items.add(ReturnPackageItem.fromJson(Map<String, dynamic>.from(it)));
      }
    } else if (itemsRaw is String && itemsRaw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(itemsRaw);
        if (decoded is List) {
          for (final it in decoded) {
            if (it is! Map) continue;
            items.add(
                ReturnPackageItem.fromJson(Map<String, dynamic>.from(it)));
          }
        }
      } catch (_) {}
    }

    int parseInt(Object? raw, [int fallback = 0]) {
      if (raw == null) return fallback;
      if (raw is int) return raw;
      if (raw is num) return raw.toInt();
      return int.tryParse(raw.toString()) ?? fallback;
    }

    bool parseBool(Object? raw) {
      if (raw is bool) return raw;
      if (raw is int) return raw != 0;
      if (raw is num) return raw != 0;
      final s = raw?.toString().trim().toLowerCase();
      return s == '1' || s == 'true' || s == 'yes';
    }

    int? parseUserId(Object? raw) {
      if (raw == null) return null;
      if (raw is int) return raw;
      if (raw is num) return raw.toInt();
      return int.tryParse(raw.toString());
    }

    final carrierRaw = m['carrier'];
    final carrier = (carrierRaw is String && carrierRaw.trim().isNotEmpty)
        ? carrierRaw.trim()
        : null;
    final remarkRaw = m['remark'];
    final remark = (remarkRaw is String && remarkRaw.trim().isNotEmpty)
        ? remarkRaw.trim()
        : null;

    return ReturnPackage(
      cloudUid: uid,
      trackingNo: trackingNo,
      carrier: carrier,
      packageCount: parseInt(m['packageCount'] ?? m['package_count'], 1)
          .clamp(1, 9999),
      items: items,
      remark: remark,
      isHandled: parseBool(m['isHandled'] ?? m['is_handled']),
      handledAt: _parseDate(m['handledAt'] ?? m['handled_at']),
      createdByUserId: parseUserId(m['creatorUserId'] ??
          m['creator_user_id'] ??
          m['createdByUserId'] ??
          m['created_by_user_id']),
      createdByPhone: (m['creatorPhone'] ??
              m['creator_phone'] ??
              m['createdByPhone'] ??
              m['created_by_phone'])
          ?.toString(),
      createdByName: (m['creatorName'] ??
              m['creator_name'] ??
              m['createdByName'] ??
              m['created_by_name'])
          ?.toString(),
      createdAt:
          _parseDate(m['createdAt'] ?? m['created_at']) ?? DateTime.now(),
      updatedAt:
          _parseDate(m['updatedAt'] ?? m['updated_at']) ?? DateTime.now(),
      deletedAt: _parseDate(m['deletedAt'] ?? m['deleted_at']),
      cloudDirty: false,
    );
  }

  DateTime? _parseDate(Object? raw) {
    if (raw == null) return null;
    if (raw is int) return DateTime.fromMillisecondsSinceEpoch(raw);
    final s = raw.toString().trim();
    if (s.isEmpty) return null;
    final n = int.tryParse(s);
    if (n != null) return DateTime.fromMillisecondsSinceEpoch(n);
    final dt = DateTime.tryParse(s);
    if (dt != null) return dt;
    return DateTime.tryParse('${s}Z');
  }

  // -------------------- 组合：先 push 再 pull --------------------

  /// 完整双向同步：先把本地 dirty 推上去，再从云端拉回最新。
  Future<({bool ok, String? error, int pushed, int pulled})>
      runFullSync() async {
    if (_fullSyncRunning) {
      return (ok: true, error: null, pushed: 0, pulled: 0);
    }
    _fullSyncRunning = true;
    try {
      final r = await runPullThenPush(
        pull: () async {
          final p = await pullFromCloud();
          return (ok: p.ok, error: p.error, pulled: p.count);
        },
        pushDirty: () async {
          final p = await pushDirty();
          return (ok: p.ok, error: p.error, pushed: p.count);
        },
      );
      return (
        ok: r.ok,
        error: r.error,
        pushed: r.pushed,
        pulled: r.pulled,
      );
    } finally {
      _fullSyncRunning = false;
    }
  }

  /// fire-and-forget：业务写操作完成后调一下，把单条同步出去。
  ///
  /// 走 [pushOne] 串行队列；若期间又有新修改会自动补推。
  void pushAsync(int localId) {
    unawaited(() async {
      try {
        final pkg = await DatabaseService.instance.getReturnPackage(localId);
        if (pkg == null) return;
        var r = await pushOne(pkg);
        // push 期间产生新 dirty（典型：update 后立即 markHandled）时再推一次
        if (r.ok) {
          final again = await DatabaseService.instance.getReturnPackage(localId);
          if (again != null && again.cloudDirty) {
            await pushOne(again);
          }
          CloudCacheRefresh.schedulePull();
        }
      } catch (_) {}
    }());
  }

  /// 永久删除后通知云端（优先用 [ReturnPackageService.purge] 的 await 路径）。
  void deleteAsync(String cloudUid) {
    unawaited(() async {
      try {
        final r = await deleteOnCloud(cloudUid);
        if (r.ok) CloudCacheRefresh.schedulePull();
      } catch (_) {}
    }());
  }
}
