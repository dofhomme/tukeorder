import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/order.dart';
import 'auth_service.dart';
import 'database_service.dart';
import 'team_service.dart';

/// 离线或未联网时暂存待同步的订单；有网络后异步上传。
class CloudSyncQueueService {
  CloudSyncQueueService._();
  static final CloudSyncQueueService instance = CloudSyncQueueService._();

  static const _kPendingOrders = 'cloud_sync.pending_orders';

  bool _flushing = false;

  Future<Set<String>> _loadPending() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kPendingOrders);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return {};
      return decoded.map((e) => e.toString()).where((e) => e.isNotEmpty).toSet();
    } catch (_) {
      return {};
    }
  }

  Future<void> _savePending(Set<String> orderNos) async {
    final prefs = await SharedPreferences.getInstance();
    if (orderNos.isEmpty) {
      await prefs.remove(_kPendingOrders);
      return;
    }
    await prefs.setString(_kPendingOrders, jsonEncode(orderNos.toList()));
  }

  Future<void> enqueueOrder(String orderNo) async {
    final no = orderNo.trim();
    if (no.isEmpty) return;
    final pending = await _loadPending();
    pending.add(no);
    await _savePending(pending);
  }

  Future<void> markSynced(String orderNo) async {
    final no = orderNo.trim();
    if (no.isEmpty) return;
    final pending = await _loadPending();
    if (pending.remove(no)) {
      await _savePending(pending);
    }
  }

  Future<int> pendingCount() async => (await _loadPending()).length;

  /// 上传本地待同步订单（登录后、启动后、手动同步后调用）
  Future<({int synced, String? lastError})> flushPendingOrders() async {
    if (_flushing) return (synced: 0, lastError: null);
    if (!await AuthService.instance.isLoggedIn) {
      return (synced: 0, lastError: '未登录');
    }
    final pending = await _loadPending();
    if (pending.isEmpty) return (synced: 0, lastError: null);

    _flushing = true;
    var synced = 0;
    String? lastError;
    try {
      for (final orderNo in pending.toList()) {
        final order = await _loadOrderByNo(orderNo);
        if (order == null) {
          await markSynced(orderNo);
          continue;
        }
        final r = await TeamService.instance.uploadOrderDirect(order);
        if (r.ok) {
          synced++;
          await markSynced(orderNo);
        } else {
          lastError = r.error;
        }
      }
    } finally {
      _flushing = false;
    }
    return (synced: synced, lastError: lastError);
  }

  Future<Order?> _loadOrderByNo(String orderNo) async {
    final db = await DatabaseService.instance.database;
    final rows = await db.query(
      'orders',
      where: 'order_no = ? AND deleted_at IS NULL',
      whereArgs: [orderNo],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final id = rows.first['id'] as int?;
    if (id == null) return null;
    return DatabaseService.instance.getOrderWithItems(id);
  }

  void flushInBackground() {
    unawaited(flushPendingOrders());
  }
}
