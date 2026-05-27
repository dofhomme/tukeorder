import 'dart:async';

import 'package:flutter/material.dart';

import '../services/app_update_service.dart';
import '../widgets/app_update_dialog.dart';
import 'app_toast.dart' show AppToast, rootNavigatorKey;

/// 统一调度应用内更新检查（Android / Windows）。
///
/// 设计原则：**始终非阻塞**。冷启动时由 `_Bootstrap` 在主界面渲染完后
/// 调度，避免网络抖动让 splash 卡 10+ 秒。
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

    if (onStartup && AppUpdateService.coldStartUpdateChecked) {
      return;
    }

    final now = DateTime.now();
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
    final maxAttempts = manual ? 2 : (onStartup ? 2 : 1);
    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      if (attempt > 0) {
        await Future<void>.delayed(const Duration(seconds: 1));
      }

      final ctx = _resolveContext(context);
      if (ctx == null || !ctx.mounted) {
        if (manual && attempt == maxAttempts - 1) {
          AppToast.showGlobal('无法打开更新界面，请稍后重试');
        }
        continue;
      }

      final completed = await AppUpdateDialog.showIfNeeded(
        ctx,
        manual: manual,
        onStartup: onStartup,
      );
      if (completed) {
        if (onStartup) {
          AppUpdateService.coldStartUpdateChecked = true;
        }
        return;
      }
    }

    // 网络异常也标记已尝试，避免不停打弹窗；下次冷启动/手动检查仍会重试。
    if (onStartup) {
      AppUpdateService.coldStartUpdateChecked = true;
    }
  }

  static BuildContext? _resolveContext(BuildContext? preferred) {
    if (preferred != null && preferred.mounted) return preferred;
    final root = rootNavigatorKey.currentContext;
    if (root != null && root.mounted) return root;
    return null;
  }
}
