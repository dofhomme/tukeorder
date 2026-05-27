import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../services/app_update_service.dart';
import '../widgets/app_update_dialog.dart';
import 'app_toast.dart' show AppToast, rootNavigatorKey;

/// 统一调度应用内更新检查（Android / Windows）。
class AppUpdateTrigger {
  AppUpdateTrigger._();

  static DateTime? _lastRun;

  /// 启动页加载完成后执行（阻塞直到检查结束或更新弹窗关闭）。
  ///
  /// 在 [MaterialApp] 已挂载、Navigator 可用后调用；移动端冷启动必走此路径。
  static Future<void> runAfterStartup() async {
    if (!AppUpdateService.instance.isSupported) return;
    if (AppUpdateService.coldStartUpdateChecked) return;

    const maxAttempts = 10;
    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      if (attempt > 0) {
        await Future<void>.delayed(
          Duration(milliseconds: 300 + attempt * 200),
        );
      } else {
        await Future<void>.delayed(Duration.zero);
        await SchedulerBinding.instance.endOfFrame;
      }

      final ctx = rootNavigatorKey.currentContext;
      if (ctx == null || !ctx.mounted) continue;

      final completed = await AppUpdateDialog.showIfNeeded(
        ctx,
        onStartup: true,
        manual: false,
      );
      if (completed) {
        AppUpdateService.coldStartUpdateChecked = true;
        return;
      }
    }

    // 网络暂不可用也标记已尝试，避免登录页立刻重复；回前台仍会再检
    AppUpdateService.coldStartUpdateChecked = true;
  }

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
  }

  static BuildContext? _resolveContext(BuildContext? preferred) {
    if (preferred != null && preferred.mounted) return preferred;
    final root = rootNavigatorKey.currentContext;
    if (root != null && root.mounted) return root;
    return null;
  }
}
