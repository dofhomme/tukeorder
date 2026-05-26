import 'package:flutter/foundation.dart' show kIsWeb;

import 'platform_detect_stub.dart'
    if (dart.library.io) 'platform_detect_io.dart' as detect;

/// 平台判定（统一入口）
class PlatformHelper {
  /// 是否运行在移动设备（Android / iOS） —— 蓝牙打印的目标平台
  static bool get isMobile {
    if (kIsWeb) return false;
    return detect.isAndroid || detect.isIOS;
  }

  /// 是否运行在桌面（Windows / macOS / Linux）
  static bool get isDesktop {
    if (kIsWeb) return false;
    return detect.isWindows || detect.isMacOS || detect.isLinux;
  }

  /// Windows 桌面（用于切换 Windows 蓝牙打印实现）
  static bool get isWindows => !kIsWeb && detect.isWindows;

  /// 是否运行在 Web
  static bool get isWeb => kIsWeb;

  /// 登录/会话接口用的设备类型（单设备互踢）
  static String get loginDeviceType => isMobile ? 'mobile' : 'desktop';

  /// 是否处于"演示模式"：当前仅 macOS / Linux / Web 没有真实打印通道；
  /// Android / iOS 走 [BluetoothPrinterService]，Windows 走
  /// [WindowsBluetoothPrinterService]。
  static bool get isDemoMode {
    if (kIsWeb) return true;
    return !(isMobile || isWindows);
  }
}
