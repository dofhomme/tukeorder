import 'package:flutter/material.dart';

/// 全局 SnackBar（后台同步完成时无 BuildContext 可用）
final rootScaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();

void showAppSnackBar(
  String message, {
  Duration duration = const Duration(seconds: 4),
}) {
  rootScaffoldMessengerKey.currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(message), duration: duration),
    );
}

String formatCloudSyncMessage(({bool ok, String? error, String? message}) r) {
  if (r.ok) return r.message ?? '云端数据已同步';
  return r.error ?? '同步失败';
}
