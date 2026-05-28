import 'dart:async';

import 'cloud_sync_coordinator.dart';
import 'data_change_notifier.dart';

/// 云端数据变更后，防抖触发全量 pull，使本地缓存与云端一致。
class CloudCacheRefresh {
  CloudCacheRefresh._();

  static Timer? _debounce;
  static bool _scheduled = false;

  /// 写操作推云成功后调用；合并 800ms 内的多次请求为一次 pull。
  static void schedulePull({
    Duration delay = const Duration(milliseconds: 800),
  }) {
    _debounce?.cancel();
    _debounce = Timer(delay, () {
      _debounce = null;
      if (_scheduled) return;
      _scheduled = true;
      CloudSyncCoordinator.runInBackground(
        skipIfRunning: true,
        onFinished: (_) {
          _scheduled = false;
          _bumpAll();
        },
      );
    });
  }

  static void _bumpAll() {
    final n = DataChangeNotifier.instance;
    n.orders.bump();
    n.returnPackages.bump();
    n.products.bump();
    n.customers.bump();
  }
}
