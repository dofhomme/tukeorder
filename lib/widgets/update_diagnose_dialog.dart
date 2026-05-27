import 'dart:async';
import 'dart:io' show exit;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemNavigator;

import '../config/app_config.dart';
import '../models/app_update_info.dart';
import '../services/app_update_service.dart';
import '../services/app_version_service.dart';
import '../utils/app_toast.dart' show rootNavigatorKey;
import '../utils/platform_detect_stub.dart'
    if (dart.library.io) '../utils/platform_detect_io.dart' as detect;

/// 「检查更新」诊断对话框
///
/// 与原 [AppUpdateDialog] 的差异：
/// - **始终弹出**：无论本机是否最新、是否检查失败，用户都能看到一份完整的版本对比
///   与失败原因；不再依赖 toast 一闪而过。
/// - 永远提供「强制下载安装最新版」按钮：绕过 `isNewerThanInstalled` 比较，
///   避免极少数情况下本机 build 号读取异常 / 服务端缓存导致明明有新版本也判定为
///   「已是最新」。
/// - 自动调起跟服务端最新版本的完整对话流程，避免与 [AppUpdateDialog] 重复维护。
class UpdateDiagnoseDialog {
  UpdateDiagnoseDialog._();

  static bool _open = false;

  /// 弹出诊断对话框；用户在「我的 → 检查更新」点击时调用。
  static Future<void> show(BuildContext context) async {
    if (_open) return;
    _open = true;
    try {
      // 弹一个 loading 表明已经开始动作（即使后续网络很慢用户也不会觉得"按了没反应"）。
      final nav = rootNavigatorKey.currentState ?? Navigator.of(context, rootNavigator: true);
      unawaited(showDialog<void>(
        context: nav.context,
        useRootNavigator: true,
        barrierDismissible: false,
        builder: (_) => const PopScope(
          canPop: false,
          child: AlertDialog(
            content: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(),
                SizedBox(width: 16),
                Expanded(child: Text('正在检查版本…')),
              ],
            ),
          ),
        ),
      ));

      await AppVersionService.refresh();
      AppUpdateInfo? remote;
      String? error;
      try {
        remote = await AppUpdateService.instance.checkForUpdate(manual: true);
        error = AppUpdateService.instance.lastCheckError;
      } catch (e) {
        error = e.toString();
      }

      // 关掉 loading
      try {
        if (nav.canPop()) nav.pop();
      } catch (_) {}
      // 等动画走完再 push 主对话框，避免叠帧导致主框不显示
      await Future<void>.delayed(const Duration(milliseconds: 120));

      final installedBuild = AppVersionService.installedBuildNumber;
      final installedVer = AppVersionService.versionName;
      final isNewer = remote?.isNewerThanInstalled() ?? false;

      final navForResult = rootNavigatorKey.currentState;
      if (navForResult == null || !navForResult.mounted) return;
      // ignore: use_build_context_synchronously
      await showDialog<void>(
        context: navForResult.context,
        useRootNavigator: true,
        barrierDismissible: true,
        builder: (_) => _DiagnoseDialog(
          installedVersion: installedVer,
          installedBuild: installedBuild,
          remote: remote,
          fetchError: error,
          isNewer: isNewer,
        ),
      );
    } finally {
      _open = false;
    }
  }
}

class _DiagnoseDialog extends StatefulWidget {
  const _DiagnoseDialog({
    required this.installedVersion,
    required this.installedBuild,
    required this.remote,
    required this.fetchError,
    required this.isNewer,
  });

  final String installedVersion;
  final int installedBuild;
  final AppUpdateInfo? remote;
  final String? fetchError;
  final bool isNewer;

  @override
  State<_DiagnoseDialog> createState() => _DiagnoseDialogState();
}

class _DiagnoseDialogState extends State<_DiagnoseDialog> {
  bool _downloading = false;
  double _progress = 0;
  String? _status;
  String? _resultMessage;

  AppUpdateInfo get _fallbackRemote => AppUpdateInfo(
        version: 'unknown',
        build: 0,
        downloadUrl: kIsWeb
            ? AppConfig.defaultApkDownloadUrl
            : (detect.isWindows
                ? AppConfig.defaultWindowsDownloadUrl
                : AppConfig.defaultApkDownloadUrl),
      );

  /// 用于「强制下载」按钮：远端拉到了就用远端 URL；拉不到就用 [AppConfig] 默认直链。
  AppUpdateInfo get _effectiveRemote => widget.remote ?? _fallbackRemote;

  Future<void> _doDownload({required bool forceIgnoreCompare}) async {
    if (_downloading) return;
    setState(() {
      _downloading = true;
      _progress = 0;
      _status = '正在连接服务器…';
      _resultMessage = null;
    });

    try {
      final info = _effectiveRemote;
      final url = AppUpdateService.resolveApkUrl(info.downloadUrl);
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
          _resultMessage = err;
        });
        return;
      }

      // Windows：安装器已启动，必须主动退出本进程
      if (!kIsWeb && detect.isWindows) {
        setState(() {
          _progress = 1;
          _status = '安装程序已启动，正在关闭本程序以便完成安装…';
        });
        unawaited(Future<void>.delayed(const Duration(milliseconds: 800), () {
          try {
            exit(0);
          } catch (_) {
            SystemNavigator.pop();
          }
        }));
        return;
      }

      if (!inApp) {
        Navigator.of(context).pop();
        return;
      }

      setState(() {
        _downloading = false;
        _resultMessage = '已打开系统安装界面，请按系统提示点「安装」完成更新';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _resultMessage = '更新失败：$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final remote = widget.remote;
    final hasError = remote == null;
    final isNewer = widget.isNewer;
    // 标题颜色：有更新=橙；已最新=绿；失败=红
    final Color titleColor;
    final String title;
    final IconData icon;
    if (hasError) {
      title = '版本检查失败';
      titleColor = Colors.red.shade700;
      icon = Icons.error_outline;
    } else if (isNewer) {
      title = '发现新版本 V${remote.version}';
      titleColor = Colors.orange.shade800;
      icon = Icons.system_update;
    } else {
      title = '已是最新版本';
      titleColor = Colors.green.shade700;
      icon = Icons.check_circle_outline;
    }

    final notes = remote?.notes?.trim();
    final downloadUrl = AppUpdateService.resolveApkUrl(
      remote?.downloadUrl ?? _fallbackRemote.downloadUrl,
    );

    return PopScope(
      canPop: !_downloading,
      child: AlertDialog(
        title: Row(
          children: [
            Icon(icon, color: titleColor),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  color: titleColor,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _kv('本机版本', 'V${widget.installedVersion}'
                  '${widget.installedBuild > 0 ? " (build ${widget.installedBuild})" : ""}'),
              const SizedBox(height: 4),
              _kv(
                '服务器版本',
                remote != null
                    ? 'V${remote.version} (build ${remote.build})'
                    : '获取失败',
                valueColor: remote != null ? Colors.black87 : Colors.red.shade700,
              ),
              const SizedBox(height: 4),
              _kv(
                '更新来源',
                AppConfig.defaultPlatformApiUrl,
              ),
              const SizedBox(height: 4),
              _kv(
                '下载链接',
                downloadUrl,
                small: true,
              ),
              if (widget.fetchError != null && widget.fetchError!.isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFEBEE),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0xFFEF5350)),
                  ),
                  child: Text(
                    '错误：${widget.fetchError}',
                    style: TextStyle(
                      color: Colors.red.shade900,
                      fontSize: 12,
                    ),
                  ),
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
              if (!isNewer && remote != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE8F5E9),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '本机已是最新或更高版本；如仍想强制重新安装最新包，可点下方「强制下载并安装最新版」。',
                    style:
                        TextStyle(color: Colors.green.shade900, fontSize: 12),
                  ),
                ),
              ],
              if (!kIsWeb && detect.isAndroid) ...[
                const SizedBox(height: 10),
                Text(
                  '若安装时提示「签名不一致」：请先卸载旧版再安装；'
                  '登录后可在「同步」恢复云端数据。',
                  style: TextStyle(
                    color: Colors.blueGrey.shade700,
                    fontSize: 12,
                  ),
                ),
              ],
              if (_downloading) ...[
                const SizedBox(height: 14),
                LinearProgressIndicator(value: _progress > 0 ? _progress : null),
                const SizedBox(height: 6),
                Text(
                  _status ?? '正在处理…',
                  style: TextStyle(color: Colors.grey.shade700, fontSize: 12),
                ),
              ],
              if (_resultMessage != null) ...[
                const SizedBox(height: 10),
                Text(
                  _resultMessage!,
                  style: TextStyle(color: Colors.red.shade700, fontSize: 13),
                ),
              ],
            ],
          ),
        ),
        actions: [
          if (!_downloading)
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('关闭'),
            ),
          if (!_downloading && isNewer)
            FilledButton.icon(
              onPressed: () => _doDownload(forceIgnoreCompare: false),
              icon: const Icon(Icons.download),
              label: const Text('下载并安装最新版'),
            ),
          if (!_downloading && !isNewer)
            FilledButton.tonalIcon(
              onPressed: () => _doDownload(forceIgnoreCompare: true),
              icon: const Icon(Icons.refresh),
              label: const Text('强制下载并安装最新版'),
            ),
          if (_downloading)
            const TextButton(onPressed: null, child: Text('下载中…')),
        ],
      ),
    );
  }

  Widget _kv(String k, String v, {Color? valueColor, bool small = false}) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 76,
          child: Text(
            k,
            style: TextStyle(
              color: Colors.grey.shade700,
              fontSize: small ? 11 : 13,
            ),
          ),
        ),
        Expanded(
          child: SelectableText(
            v,
            style: TextStyle(
              color: valueColor ?? Colors.black87,
              fontSize: small ? 11 : 13,
              fontWeight: small ? FontWeight.w400 : FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }
}
