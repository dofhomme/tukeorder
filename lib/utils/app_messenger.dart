import 'package:flutter/material.dart';

import 'app_toast.dart';

/// 兼容旧代码：保留 ScaffoldMessengerKey 但不再触发底部 SnackBar，
/// 全部转发到顶部 [AppToast]（无 BuildContext 路径，仅依赖根 Navigator）。
final rootScaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();

/// 全局通知（后台同步完成时无 BuildContext 可用）——顶部 toast 展示。
void showAppSnackBar(
  String message, {
  Duration duration = const Duration(seconds: 4),
}) {
  AppToast.showGlobal(message, duration: duration);
}

String formatCloudSyncMessage(({bool ok, String? error, String? message}) r) {
  if (r.ok) return r.message ?? '已从云端同步数据';
  final err = r.error?.trim();
  if (err == null || err.isEmpty) return '同步失败';
  if (err.contains('is not a subtype of type')) {
    return '同步失败：云端数据格式异常，请稍后重试或联系客服';
  }
  return err;
}
