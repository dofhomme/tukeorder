import 'dart:async';

import 'platform_api.dart';
import 'team_service.dart';

/// 云端同步协调：后台执行，避免阻塞登录与手动操作 UI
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
      final r = await TeamService.instance.syncCloudData();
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
}
