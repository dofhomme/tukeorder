import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

import 'platform_detect_stub.dart'
    if (dart.library.io) 'platform_detect_io.dart' as detect;

/// Android 应用内安装 APK（FileProvider + 系统安装器）。
class ApkInstaller {
  ApkInstaller._();

  static const _channel = MethodChannel('cn.tuke.kaidan_printer/install');

  static bool get isAndroid => !kIsWeb && detect.isAndroid;

  static Future<bool> canInstall() async {
    if (!isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('canInstallApk');
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> openInstallPermissionSettings() async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod<void>('openInstallPermissionSettings');
    } catch (_) {}
  }

  /// 调起系统安装界面；成功返回 null，失败返回用户可读说明。
  static Future<String?> install(String apkPath) async {
    if (!isAndroid) return '仅 Android 支持应用内安装';
    try {
      final ok = await _channel.invokeMethod<bool>(
        'installApk',
        <String, dynamic>{'path': apkPath},
      );
      return ok == true ? null : '无法启动安装程序';
    } on PlatformException catch (e) {
      if (e.code == 'NO_PERMISSION') {
        return '请先在系统设置中允许「图可开单打印」安装未知应用，然后返回 App 重试';
      }
      if (e.code == 'NOT_FOUND') {
        return '安装包不存在，请重新下载';
      }
      final msg = e.message?.trim();
      return msg != null && msg.isNotEmpty ? msg : '安装失败（${e.code}）';
    } catch (e) {
      return '安装失败：$e';
    }
  }
}
