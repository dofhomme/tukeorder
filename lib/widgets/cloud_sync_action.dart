import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../services/team_service.dart';

/// 执行云端双向同步，并弹出进度与结果提示。
Future<void> runCloudSync(BuildContext context) async {
  if (!await AuthService.instance.isLoggedIn) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('请先登录账号')),
    );
    return;
  }

  if (!context.mounted) return;
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const PopScope(
      canPop: false,
      child: AlertDialog(
        content: Row(
          children: [
            CircularProgressIndicator(),
            SizedBox(width: 20),
            Expanded(child: Text('正在同步云端数据…')),
          ],
        ),
      ),
    ),
  );

  final r = await TeamService.instance.syncCloudData();

  if (!context.mounted) return;
  Navigator.of(context, rootNavigator: true).pop();

  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        r.ok
            ? (r.message ?? '云端数据已同步')
            : (r.error ?? '同步失败'),
      ),
      duration: const Duration(seconds: 4),
    ),
  );
}
