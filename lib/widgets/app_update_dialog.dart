import 'package:flutter/material.dart';

import '../config/app_config.dart';
import '../models/app_update_info.dart';
import '../services/app_update_service.dart';

/// 展示版本更新弹窗
class AppUpdateDialog {
  AppUpdateDialog._();

  /// [manual] 手动检查；[onStartup] App 冷启动自动检查
  static Future<void> showIfNeeded(
    BuildContext context, {
    bool manual = false,
    bool onStartup = false,
  }) async {
    final service = AppUpdateService.instance;
    if (!service.isSupported) {
      if (manual && context.mounted) {
        _toast(context, '当前平台无需检查 APK 更新');
      }
      return;
    }

    if (manual && context.mounted) {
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
                Expanded(child: Text('正在检查更新…')),
              ],
            ),
          ),
        ),
      );
    }

    final info = await service.checkForUpdate(
      manual: manual,
      onStartup: onStartup,
    );

    if (manual && context.mounted) {
      Navigator.of(context, rootNavigator: true).pop();
    }

    if (info == null) {
      if (manual && context.mounted) {
        _toast(context, '检查失败，请稍后重试');
      }
      return;
    }

    if (!info.hasUpdate) {
      if (manual && context.mounted) {
        _toast(context, '已是最新版本 ${AppConfig.versionDisplay}');
      }
      return;
    }

    if (!manual && !await service.shouldShowPrompt(info)) return;
    if (!context.mounted) return;

    await showDialog<void>(
      context: context,
      barrierDismissible: !info.forceUpdate,
      builder: (ctx) => _UpdateDialog(info: info),
    );
  }

  static void _toast(BuildContext context, String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg)),
    );
  }
}

class _UpdateDialog extends StatelessWidget {
  const _UpdateDialog({required this.info});

  final AppUpdateInfo info;

  @override
  Widget build(BuildContext context) {
    final notes = info.notes?.trim();
    return PopScope(
      canPop: !info.forceUpdate,
      child: AlertDialog(
        title: Text('发现新版本 ${info.versionDisplay}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '当前版本：${AppConfig.versionFullDisplay}',
                style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
              ),
              const SizedBox(height: 8),
              Text(
                '最新版本：${info.versionDisplay} (build ${info.build})',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              if (notes != null && notes.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text(
                  '更新说明',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Text(notes),
              ],
              if (info.forceUpdate) ...[
                const SizedBox(height: 12),
                Text(
                  '此版本为重要更新，请尽快安装。',
                  style: TextStyle(color: Colors.orange.shade800, fontSize: 13),
                ),
              ],
            ],
          ),
        ),
        actions: [
          if (!info.forceUpdate)
            TextButton(
              onPressed: () async {
                await AppUpdateService.instance.skipVersion(info.build);
                if (context.mounted) Navigator.pop(context);
              },
              child: const Text('稍后'),
            ),
          FilledButton(
            onPressed: () async {
              final err = await AppUpdateService.instance.openDownload(
                info.downloadUrl,
              );
              if (!context.mounted) return;
              if (err != null) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(err)),
                );
              }
            },
            child: const Text('立即更新'),
          ),
        ],
      ),
    );
  }
}
