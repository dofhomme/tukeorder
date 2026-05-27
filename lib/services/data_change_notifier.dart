import 'package:flutter/foundation.dart';

/// 一个对外可主动触发的 [ChangeNotifier]，把 protected
/// `notifyListeners()` 暴露成 public `bump()`。
class BumpNotifier extends ChangeNotifier {
  void bump() => notifyListeners();
}

/// 全局业务数据变更通知中心（单例）。
///
/// 解决问题：
/// - `MainShellScreen` 用 `IndexedStack` 常驻所有 Tab，子 Screen 只在
///   `initState` 时加载一次，无法在数据写入后自动刷新（用户反馈：
///   员工保存订单后切到「查看订单」Tab 看不到新单）。
/// - 跨 Service / Screen / Provider 的「订单 / 退包 / 商品等数据已变」
///   信号需要一个统一总线。
///
/// 用法：
/// ```dart
/// // 发出信号（任意写订单路径）
/// DataChangeNotifier.instance.orders.bump();
///
/// // 订阅信号（initState）
/// DataChangeNotifier.instance.orders.addListener(_reload);
/// // dispose 时记得 removeListener
/// ```
///
/// 设计：
/// - 各业务领域独立 [ChangeNotifier]，互不影响。
/// - **不携带具体数据**：只是「该重新加载了」的信号；订阅方收到信号后
///   自己查数据库/拉云端，避免内存泄漏与循环引用。
class DataChangeNotifier {
  DataChangeNotifier._();
  static final DataChangeNotifier instance = DataChangeNotifier._();

  /// 订单（保存、编辑、履约、软删、恢复、永久删除、云端 pull 完成等）
  final BumpNotifier orders = BumpNotifier();

  /// 退包登记
  final BumpNotifier returnPackages = BumpNotifier();

  /// 商品（库存、增删改）— 主要给「我的商品」Tab 用
  final BumpNotifier products = BumpNotifier();

  /// 客户列表
  final BumpNotifier customers = BumpNotifier();
}
