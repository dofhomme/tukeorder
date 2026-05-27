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
    if (!manual &&
        _lastRun != null &&
        now.difference(_lastRun!) < const Duration(seconds: 3)) {
      return;
    }
    _lastRun = now;

    unawaited(Future<void>.delayed(
      manual ? Duration.zero : delay,
      () => _run(
        onStartup: onStartup,
        manual: manual,
        allowRetry: onStartup,
        context: context,
      ),
    ));
  }

  static Future<void> _run({
    required bool onStartup,
    required bool manual,
    required bool allowRetry,
    BuildContext? context,
  }) async {
    var ctx = _resolveContext(context);
    if (ctx == null || !ctx.mounted) {
      if (manual) {
        await Future<void>.delayed(const Duration(milliseconds: 300));
        ctx = _resolveContext(context);
      }
      if ((ctx == null || !ctx.mounted) && allowRetry) {
        await Future<void>.delayed(const Duration(seconds: 2));
        ctx = _resolveContext(context);
      }
      if (ctx == null || !ctx.mounted) {
        if (manual) {
          AppToast.showGlobal('无法打开更新界面，请稍后重试');
        }
        return;
      }
    }

    await AppUpdateDialog.showIfNeeded(
      ctx,
      manual: manual,
      onStartup: onStartup,
    );

    if (!allowRetry || manual) return;

    final service = AppUpdateService.instance;
    if (service.lastCheckError == null) return;

    await Future<void>.delayed(const Duration(seconds: 2));
    ctx = _resolveContext(context);
    if (ctx == null || !ctx.mounted) return;
    await AppUpdateDialog.showIfNeeded(
      ctx,
      manual: false,
      onStartup: true,
    );
  }

  static BuildContext? _resolveContext(BuildContext? preferred) {
    if (preferred != null && preferred.mounted) return preferred;
    final root = rootNavigatorKey.currentContext;
    if (root != null && root.mounted) return root;
    return null;
  }
}
