import 'dart:async';
import 'dart:io' show exit;

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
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

  /// 同一时刻只允许一个更新弹窗在屏上（避免冷启动+resume 重叠触发）。
  /// 用 [DateTime] 而不是 bool：弹窗异常未关时不会卡死整个更新流程。
  static DateTime? _dialogOpenedAt;
  static bool get _dialogOpen {
    final at = _dialogOpenedAt;
    if (at == null) return false;
    // 60 秒后强制视为已关闭，避免极少数情况下 finally 没走到导致永久卡死
    if (DateTime.now().difference(at) > const Duration(seconds: 60)) {
      _dialogOpenedAt = null;
      return false;
    }
    return true;
  }

  /// 返回 `true` 表示检查流程已结束（无需重试）；`false` 表示应稍后重试（如 Navigator 未就绪）。
  ///
  /// **传入的 [context] 仅作为兜底**：实际显示一律使用 [rootNavigatorKey]，
  /// 避免触发页（如「我的」Tab）被切走或重建后弹窗丢失。
  static Future<bool> showIfNeeded(
    BuildContext context, {
    bool manual = false,
    bool onStartup = false,
  }) async {
    final service = AppUpdateService.instance;
    debugPrint(
      '[AppUpdateDialog] showIfNeeded begin '
      '(manual=$manual, onStartup=$onStartup, supported=${service.isSupported})',
    );

    if (!service.isSupported) {
      if (manual) {
        AppToast.showGlobal('当前平台无需检查 APK 更新');
      }
      return true;
    }

    if (_dialogOpen) {
      debugPrint('[AppUpdateDialog] 已有弹窗在屏，跳过');
      return true;
    }

    await AppVersionService.refresh();

    // ----- Loading（仅手动）-----
    NavigatorState? rootNav() => rootNavigatorKey.currentState;
    var loadingShown = false;
    void showLoading() {
      final nav = rootNav();
      if (nav == null) return;
      final ctx = nav.context;
      loadingShown = true;
      showDialog<void>(
        context: ctx,
        useRootNavigator: true,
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

    void hideLoading() {
      if (!loadingShown) return;
      loadingShown = false;
      final nav = rootNav();
      if (nav == null) return;
      try {
        if (nav.canPop()) nav.pop();
      } catch (e) {
        debugPrint('[AppUpdateDialog] hideLoading failed: $e');
      }
    }

    if (manual) showLoading();

    // ----- 拉取远端版本 -----
    AppUpdateInfo? info;
    try {
      info = await service.checkForUpdate(manual: manual, onStartup: onStartup);
    } catch (e) {
      debugPrint('[AppUpdateDialog] checkForUpdate threw: $e');
      service.lastCheckError = '$e';
      info = null;
    }
    hideLoading();
    // pop 动画走完再 push 升级弹窗，避免叠帧导致新 dialog 不显示
    await Future<void>.delayed(const Duration(milliseconds: 120));

    final installed = AppVersionService.versionFullDisplay;
    debugPrint(
      '[AppUpdateDialog] installed=$installed, remote='
      '${info == null ? "(null)" : "V${info.version} (build ${info.build})"}, '
      'err=${service.lastCheckError}',
    );

    // ----- 情况 1：拉不到远端 -----
    if (info == null) {
      final err = service.lastCheckError;
      final msg = err != null && err.isNotEmpty
          ? '检查失败：$err\n当前版本 $installed'
          : '检查失败，请稍后重试。\n当前版本 $installed';
      if (manual) {
        AppToast.showGlobal(msg, duration: const Duration(seconds: 5));
      } else {
        debugPrint('[AppUpdateDialog] 自检失败：$err');
      }
      return manual; // 自检失败仍返回 manual 让上层重试节流
    }

    // ----- 情况 2：本机已是最新或更高 -----
    if (!info.isNewerThanInstalled()) {
      if (manual) {
        AppToast.showGlobal(
          '已是最新版本\n'
          '本机：$installed\n'
          '服务器：${info.versionFullDisplay}',
          duration: const Duration(seconds: 5),
        );
      }
      return true;
    }

    // ----- 情况 3：有新版本，决定是否弹窗 -----
    if (!manual &&
        !info.isMandatoryUpdate &&
        !await service.shouldShowPrompt(info, onStartup: onStartup)) {
      debugPrint('[AppUpdateDialog] shouldShowPrompt=false，跳过自检弹窗');
      return true;
    }

    final nav = rootNav();
    if (nav == null) {
      debugPrint('[AppUpdateDialog] root navigator 未就绪，稍后重试');
      if (manual) AppToast.showGlobal('界面尚未就绪，请稍后再试');
      return false;
    }

    _dialogOpenedAt = DateTime.now();
    try {
      await showDialog<void>(
        context: nav.context,
        useRootNavigator: true,
        // 始终允许点击遮罩关闭；强更场景的「关闭」按钮另有二次确认，避免下载失败时把用户挡死。
        barrierDismissible: true,
        builder: (ctx) => _UpdateDialog(info: info!),
      );
    } finally {
      _dialogOpenedAt = null;
    }
    return true;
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
