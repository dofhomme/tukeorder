import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../services/cloud_sync_coordinator.dart';
import '../utils/app_messenger.dart';

/// 触发云端双向同步（后台执行，不阻塞界面）
Future<void> runCloudSync(BuildContext context) async {
  if (!await AuthService.instance.isLoggedIn) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('请先登录账号')),
    );
    return;
  }

  if (CloudSyncCoordinator.isRunning) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('云端同步正在进行中…')),
    );
    return;
  }

  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('已在后台同步云端数据，可继续使用'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  CloudSyncCoordinator.runInBackground(
    onFinished: (r) => showAppSnackBar(formatCloudSyncMessage(r)),
  );
}

/// 登录/注册成功后后台同步
void scheduleCloudSyncAfterLogin() {
  CloudSyncCoordinator.runInBackground(
    onFinished: (r) {
      if (r.ok) {
        showAppSnackBar(formatCloudSyncMessage(r));
      } else {
        showAppSnackBar('云端同步失败：${r.error ?? "未知错误"}');
      }
    },
  );
}
