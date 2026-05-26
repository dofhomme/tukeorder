import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../services/auth_session_store.dart';
import '../services/cloud_sync_coordinator.dart';
import '../utils/app_messenger.dart';
import '../utils/app_toast.dart';

/// 从云端拉取数据覆盖本地（后台执行，不阻塞界面）
Future<void> runCloudSync(BuildContext context) async {
  await AuthSessionStore.instance.restoreToPreferencesIfNeeded();
  if (!await AuthService.instance.isLoggedIn) {
    if (!context.mounted) return;
    AppToast.info(context, '请先登录账号');
    return;
  }

  if (CloudSyncCoordinator.isRunning) {
    if (!context.mounted) return;
    AppToast.info(context, '云端同步正在进行中…');
    return;
  }

  if (context.mounted) {
    AppToast.info(context, '正在从云端同步数据，可继续使用',
        duration: const Duration(seconds: 2));
  }

  CloudSyncCoordinator.runInBackground(
    onFinished: (r) {
      showAppSnackBar(formatCloudSyncMessage(r));
    },
  );
}
