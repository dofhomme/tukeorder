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

  /// 是否运行在桌面（Windows / macOS / Linux） —— 仅做预览
  static bool get isDesktop {
    if (kIsWeb) return false;
    return detect.isWindows || detect.isMacOS || detect.isLinux;
  }

  /// 是否运行在 Web
  static bool get isWeb => kIsWeb;

  /// 是否处于"演示模式"（桌面 / Web）：无真实蓝牙硬件，使用模拟打印机
  static bool get isDemoMode => !isMobile;
}
