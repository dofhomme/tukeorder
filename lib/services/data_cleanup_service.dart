import 'package:dio/dio.dart';

import 'auth_service.dart';
import 'client_id_service.dart';
import 'data_change_notifier.dart';
import 'database_service.dart';
import 'permission_service.dart';
import 'platform_api.dart';
import 'platform_config_service.dart';
import 'team_service.dart';

/// 一次性「脏数据清理」入口。
///
/// 触发场景：早期版本由于打印/退单自动保存逻辑缺陷，可能在客户名为空时
/// 也写入了订单（含明细），导致回收站、统计、对账出现"无名单"。本服务
/// 会把：
///
/// - 本地 orders 中 `customer_name` 为空（含纯空格）的整单 + 明细全部
///   物理删除；
/// - 云端 team_orders 中同条件的整单 + 明细 + 履约 + 仓库附件全部硬删；
///
/// 走的是 owner-only 接口（`/team/maintenance/purge-empty-customer-orders`），
/// 防止员工误触；员工账号触发时仍会清理本地、对云端调用直接被服务端拒
/// 绝。客户端清完会 bump 一次 `DataChangeNotifier.instance.orders`，
/// 让历史订单 / 统计页立即刷新。
class DataCleanupService {
  DataCleanupService._();
  static final DataCleanupService instance = DataCleanupService._();

  final Dio _dio = PlatformApi.dio();

  Future<String?> _baseUrl() async {
    var base = await PlatformConfigService.instance.getPlatformBaseUrl();
    if (base == null || base.isEmpty) {
      base = PlatformApi.defaultBaseUrl;
    }
    return base;
  }

  /// 入口：清理「无客户名称」的所有订单。
  ///
  /// 返回：本地 / 云端各删除多少条，以及云端失败原因（如有）。
  Future<({bool ok, int localPurged, int cloudPurged, String? cloudError})>
      purgeOrdersWithoutCustomer() async {
    final localPurged =
        await DatabaseService.instance.purgeOrdersWithoutCustomer();
    if (localPurged > 0) {
      DataChangeNotifier.instance.orders.bump();
    }

    if (!await AuthService.instance.isLoggedIn) {
      return (
        ok: true,
        localPurged: localPurged,
        cloudPurged: 0,
        cloudError: null,
      );
    }
    if (!PermissionService.profile.isOwner) {
      // 员工无权清理云端；本地已清完即可
      return (
        ok: true,
        localPurged: localPurged,
        cloudPurged: 0,
        cloudError: '员工账号仅清理本地（云端需老板操作）',
      );
    }

    final base = await _baseUrl();
    final clientId = await ClientIdService.instance.getOrCreate();
    try {
      final resp = await _dio.post<Map<String, dynamic>>(
        '$base/api/v1/team/maintenance/purge-empty-customer-orders',
        data: {'clientId': clientId},
      );
      final parsed = PlatformApi.parse(resp.data);
      if (!parsed.ok) {
        return (
          ok: false,
          localPurged: localPurged,
          cloudPurged: 0,
          cloudError: parsed.message,
        );
      }
      final body = PlatformApi.asMap(parsed.data) ?? {};
      final raw = body['purged'];
      final purged = raw is int
          ? raw
          : int.tryParse('${raw ?? 0}') ?? 0;
      return (
        ok: true,
        localPurged: localPurged,
        cloudPurged: purged,
        cloudError: null,
      );
    } catch (e) {
      return (
        ok: false,
        localPurged: localPurged,
        cloudPurged: 0,
        cloudError: PlatformApi.errorMessage(e),
      );
    }
  }

  /// 批量永删订单时，挨条通知云端硬删（emptyAll 等场景）。
  Future<int> deleteOrdersFromCloud(Iterable<String> orderNos) async {
    if (!await AuthService.instance.isLoggedIn) return 0;
    var ok = 0;
    for (final no in orderNos) {
      final trimmed = no.trim();
      if (trimmed.isEmpty) continue;
      final r = await TeamService.instance.deleteOrderFromCloud(trimmed);
      if (r.ok) ok++;
    }
    return ok;
  }
}
