import 'dart:async';

import 'package:flutter/material.dart';

import '../services/app_update_service.dart';
import '../widgets/app_update_dialog.dart';
import 'app_toast.dart' show AppToast, rootNavigatorKey;

/// 统一调度应用内更新检查（Android / Windows）。
class AppUpdateTrigger {
  AppUpdateTrigger._();

  static DateTime? _lastRun;

  static void schedule({
    bool onStartup = false,
    bool manual = false,
    BuildContext? context,
    Duration delay = const Duration(milliseconds: 800),
  }) {
    if (!AppUpdateService.instance.isSupported) return;

    final now = DateTime.now();
    // 仅对非启动、非手动的重复调度做防抖；启动检查与「检查更新」必须执行。
    if (!manual &&
        !onStartup &&
        _lastRun != null &&
        now.difference(_lastRun!) < const Duration(seconds: 3)) {
      return;
    }
    if (!onStartup) {
      _lastRun = now;
    }

    unawaited(Future<void>.delayed(
      manual ? Duration.zero : delay,
      () => _run(
        onStartup: onStartup,
        manual: manual,
        context: context,
      ),
    ));
  }

  static Future<void> _run({
    required bool onStartup,
    required bool manual,
    BuildContext? context,
  }) async {
    final maxAttempts = onStartup ? 5 : (manual ? 2 : 1);
    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      if (attempt > 0) {
        await Future<void>.delayed(Duration(seconds: onStartup ? 2 : 1));
      }

      var ctx = _resolveContext(context);
      if (ctx == null || !ctx.mounted) {
        if (manual && attempt == maxAttempts - 1) {
          AppToast.showGlobal('无法打开更新界面，请稍后重试');
        }
        continue;
      }

      await AppUpdateDialog.showIfNeeded(
        ctx,
        manual: manual,
        onStartup: onStartup,
      );

      final service = AppUpdateService.instance;
      final done = manual ||
          service.lastCheckError == null ||
          service.lastFetchedRemote != null;
      if (done) return;
    }
  }

  static BuildContext? _resolveContext(BuildContext? preferred) {
    if (preferred != null && preferred.mounted) return preferred;
    final root = rootNavigatorKey.currentContext;
    if (root != null && root.mounted) return root;
    return null;
  }
}
