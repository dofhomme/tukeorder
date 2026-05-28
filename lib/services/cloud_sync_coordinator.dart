import 'dart:async';

import 'data_change_notifier.dart';
import 'platform_api.dart';
import 'team_service.dart';

/// 云端同步协调：默认仅从云端拉取（以服务器为准）。
class CloudSyncCoordinator {
  CloudSyncCoordinator._();

  static bool _running = false;

  static bool get isRunning => _running;

  /// 后台同步；若已在同步中则跳过（可选回调提示）
  static void runInBackground({
    void Function(({bool ok, String? error, String? message}) result)?
        onFinished,
    bool skipIfRunning = true,
  }) {
    if (_running) {
      if (!skipIfRunning) {
        onFinished?.call((
          ok: false,
          error: '同步正在进行中，请稍候',
          message: null,
        ));
      }
      return;
    }
    unawaited(_run(onFinished: onFinished));
  }

  static Future<({bool ok, String? error, String? message})> runAndWait() async {
    if (_running) {
      return (ok: false, error: '同步正在进行中，请稍候', message: null);
    }
    return _run();
  }

  static Future<({bool ok, String? error, String? message})> _run({
    void Function(({bool ok, String? error, String? message}) result)?
        onFinished,
  }) async {
    _running = true;
    try {
      final r = await TeamService.instance.pullCloudData();
      if (r.ok) {
        _bumpAllCaches();
      }
      onFinished?.call(r);
      return r;
    } catch (e) {
      final r = (ok: false, error: PlatformApi.errorMessage(e), message: null);
      onFinished?.call(r);
      return r;
    } finally {
      _running = false;
    }
  }

  static void _bumpAllCaches() {
    final n = DataChangeNotifier.instance;
    n.orders.bump();
    n.returnPackages.bump();
    n.products.bump();
    n.customers.bump();
  }
}
