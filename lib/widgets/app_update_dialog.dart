import 'dart:async';
import 'dart:io' show exit;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemNavigator;

import '../config/app_config.dart';
import '../services/app_version_service.dart';
import '../utils/platform_detect_stub.dart'
    if (dart.library.io) '../utils/platform_detect_io.dart' as detect;
import '../models/app_update_info.dart';
import '../services/app_update_service.dart';
import '../utils/app_toast.dart' show AppToast, rootNavigatorKey;

/// 展示版本更新弹窗（App 内下载 + 安装）
class AppUpdateDialog {
  AppUpdateDialog._();

  /// 返回 `true` 表示检查流程已结束（无需重试）；`false` 表示应稍后重试（如 Navigator 未就绪）。
  static Future<bool> showIfNeeded(
    BuildContext context, {
    bool manual = false,
    bool onStartup = false,
  }) async {
    final service = AppUpdateService.instance;
    if (!service.isSupported) {
      if (manual && context.mounted) {
        _toast(context, '当前平台无需检查 APK 更新');
      }
      return true;
    }

    await AppVersionService.refresh();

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
        final err = service.lastCheckError;
        _toast(
          context,
          err != null && err.isNotEmpty ? err : '检查失败，请稍后重试',
        );
      }
      // 启动自检：网络失败时稍后重试
      return manual;
    }

    if (!info.isNewerThanInstalled()) {
      if (manual && context.mounted) {
        final remote = '${info.versionDisplay} (build ${info.build})';
        _toast(
          context,
          '已是最新版本 ${AppVersionService.versionFullDisplay}\n'
          '服务器：$remote\n'
          '若 GitHub 已发新版但此处仍是旧号，请确认 CI 已部署到 api.imageok.cn',
        );
      }
      return true;
    }

    if (!manual &&
        !info.isMandatoryUpdate &&
        !await service.shouldShowPrompt(info, onStartup: onStartup)) {
      return true;
    }

    final dialogContext = rootNavigatorKey.currentContext ?? context;
    if (!dialogContext.mounted) return false;

    await showDialog<void>(
      context: dialogContext,
      useRootNavigator: true,
      // 始终允许点击遮罩关闭；强更场景的「关闭」按钮另有二次确认，避免下载失败时把用户挡死。
      barrierDismissible: true,
      builder: (ctx) => _UpdateDialog(info: info),
    );
    return true;
  }

  static void _toast(BuildContext context, String msg) {
    AppToast.info(context, msg);
  }
}

class _UpdateDialog extends StatefulWidget {
  const _UpdateDialog({required this.info});

  final AppUpdateInfo info;

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  bool _downloading = false;
  double _progress = 0;
  String? _status;

  void _dismissLater() {
    AppUpdateService.instance.snoozeUntilNextLaunch();
    Navigator.pop(context);
  }

  Future<void> _dismissMandatory() async {
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('确认暂时关闭？'),
        content: const Text(
          '当前版本已停止维护，强烈建议立即更新。\n'
          '如下载失败，可先关闭后稍后在「我的 → 检查更新」重试，或联系客服获取安装包。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('继续更新'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('暂时关闭'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      AppUpdateService.instance.snoozeUntilNextLaunch();
      Navigator.pop(context);
    }
  }

  Future<void> _startUpdate() async {
    if (_downloading) return;
    setState(() {
      _downloading = true;
      _progress = 0;
      _status = '正在连接服务器…';
    });

    try {
      final url = AppUpdateService.resolveApkUrl(widget.info.downloadUrl);
      final inApp = AppUpdateService.shouldDownloadInApp(url);

      final err = inApp
          ? await AppUpdateService.instance.downloadAndInstallApk(
              url,
              onProgress: (p) {
                if (!mounted) return;
                setState(() {
                  _progress = p;
                  _status = p >= 1
                      ? '下载完成，正在打开安装程序…'
                      : '正在下载 ${(p * 100).toStringAsFixed(0)}%';
                });
              },
            )
          : await AppUpdateService.instance.openDownload(url);

      if (!mounted) return;

      if (err != null) {
        setState(() {
          _downloading = false;
          _status = err;
        });
        AppToast.info(context, err);
        return;
      }

      if (!inApp) {
        Navigator.pop(context);
        return;
      }

      // Windows：安装器已启动，必须主动关掉本进程，否则：
      //   1) 当前更新弹窗会和 Inno Setup 安装器视觉重影（两个顶层窗口叠在一起）；
      //   2) 旧版 exe 仍被占用，Inno Setup 必须再发 WM_CLOSE 才能写入新版本。
      if (!kIsWeb && detect.isWindows) {
        // 保持弹窗到进程被杀掉为止，避免一瞬间露出后面的主界面
        if (mounted) {
          setState(() {
            _progress = 1;
            _status = '安装程序已启动，正在关闭本程序以便完成安装…';
          });
        }
        AppToast.showGlobal('已启动安装程序，本程序将自动退出');
        unawaited(Future<void>.delayed(const Duration(milliseconds: 800), () {
          try {
            exit(0);
          } catch (_) {
            SystemNavigator.pop();
          }
        }));
        return;
      }

      // Android：系统安装器是独立 Activity，弹窗留着让用户点错时能再次触发
      setState(() {
        _downloading = false;
        _status = '已打开系统安装界面，请按系统提示点「安装」完成更新';
      });
    } catch (e) {
      if (!mounted) return;
      final msg = '更新失败：$e';
      setState(() {
        _downloading = false;
        _status = msg;
      });
      AppToast.info(context, msg);
    }
  }

  @override
  Widget build(BuildContext context) {
    final info = widget.info;
    final notes = info.notes?.trim();
    final inApp = AppUpdateService.shouldDownloadInApp(
      AppUpdateService.resolveApkUrl(info.downloadUrl),
    );

    final mandatory = info.isMandatoryUpdate;

    return PopScope(
      // 仅在下载中禁止返回，避免误打断；强更也允许返回，但「关闭」按钮会二次确认。
      canPop: !_downloading,
      child: AlertDialog(
        title: Text(mandatory ? '必须更新到 V${info.version}' : '发现新版本'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '将直接安装云端最新版，无需逐个版本升级。',
                style: TextStyle(color: Colors.blue.shade800, fontSize: 13),
              ),
              const SizedBox(height: 10),
              Text(
                '当前版本：${AppVersionService.versionFullDisplay}',
                style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
              ),
              const SizedBox(height: 6),
              Text(
                '最新版本：${info.versionFullDisplay}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              if (inApp) ...[
                const SizedBox(height: 8),
                Text(
                  '将从 ${AppConfig.defaultPlatformApiUrl} 下载安装包',
                  style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
                ),
              ],
              if (notes != null && notes.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text(
                  '更新说明',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Text(notes),
              ],
              if (!kIsWeb && detect.isAndroid) ...[
                const SizedBox(height: 12),
                Text(
                  '若安装时提示「签名不一致」：请先卸载旧版再安装；'
                  '登录后可在「同步」恢复云端数据。',
                  style: TextStyle(color: Colors.blueGrey.shade700, fontSize: 12),
                ),
              ],
              if (mandatory) ...[
                const SizedBox(height: 12),
                Text(
                  '当前版本过低，强烈建议立即安装 V${info.version} (build ${info.build})（含自动更新、打印收尾与客户同步等修复）。'
                  '\n若下载失败，可点「暂时关闭」稍后在「我的 → 检查更新」重试。',
                  style: TextStyle(color: Colors.orange.shade800, fontSize: 13),
                ),
              ],
              if (_downloading) ...[
                const SizedBox(height: 16),
                LinearProgressIndicator(value: _progress > 0 ? _progress : null),
                const SizedBox(height: 8),
                Text(
                  _status ?? '',
                  style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
                ),
              ] else if (_status != null) ...[
                const SizedBox(height: 12),
                Text(
                  _status!,
                  style: TextStyle(color: Colors.red.shade700, fontSize: 13),
                ),
              ],
            ],
          ),
        ),
        actions: [
          if (!_downloading)
            TextButton(
              onPressed: mandatory ? _dismissMandatory : _dismissLater,
              child: Text(mandatory ? '暂时关闭' : '稍后再说'),
            ),
          if (!_downloading)
            FilledButton(
              onPressed: _startUpdate,
              child: Text(inApp ? '下载并安装最新版' : '浏览器下载最新版'),
            ),
          if (_downloading)
            const TextButton(
              onPressed: null,
              child: Text('下载中…'),
            ),
        ],
      ),
    );
  }
}
