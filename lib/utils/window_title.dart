import 'dart:ffi';
import 'dart:io' show Platform;

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:win32/win32.dart';

import '../config/app_config.dart';

/// 跨平台的「窗口标题」工具。
///
/// Windows 端用 Win32 FFI 调 `EnumWindows + SetWindowTextW` 动态改标题，
/// 其它平台是 no-op（手机端没窗口标题概念）。
///
/// 用法：登录后或店铺名变化时调
/// ```dart
/// WindowTitle.setUser(displayName: '老张', shopName: '光屿超市');
/// ```
class WindowTitle {
  WindowTitle._();

  /// 给当前进程的所有顶层窗口设置标题。
  static void set(String title) {
    if (!_isWindowsDesktop) return;
    try {
      _setWindowsTitle(title);
    } catch (e) {
      if (kDebugMode) debugPrint('[WindowTitle] set "$title" failed: $e');
    }
  }

  /// 重置回默认标题（应用名）。
  static void reset() => set(AppConfig.appName);

  /// 登录后/店铺切换后调用：标题显示为「图可开单打印 - 店铺名 · 用户名」。
  ///
  /// - 当 [shopName] 与 [displayName] 都为空时回退到默认应用名
  /// - 留 [displayName] 为空时只展示店铺名，反之亦然
  static void setUser({String? displayName, String? shopName}) {
    final name = (displayName ?? '').trim();
    final shop = (shopName ?? '').trim();
    String title = AppConfig.appName;
    if (shop.isNotEmpty && name.isNotEmpty) {
      title = '$title · $shop（$name）';
    } else if (shop.isNotEmpty) {
      title = '$title · $shop';
    } else if (name.isNotEmpty) {
      title = '$title · $name';
    }
    set(title);
  }

  static bool get _isWindowsDesktop => !kIsWeb && Platform.isWindows;
}

// ============== Windows 实现 ==============

void _setWindowsTitle(String title) {
  final pid = GetCurrentProcessId();
  final cb = NativeCallable<WNDENUMPROC>.isolateLocal(
    _EnumWindowsCallback(pid, title).onWindow,
    exceptionalReturn: TRUE,
  );
  try {
    EnumWindows(cb.nativeFunction, 0);
  } finally {
    cb.close();
  }
}

class _EnumWindowsCallback {
  _EnumWindowsCallback(this.targetPid, this.title);

  final int targetPid;
  final String title;

  int onWindow(int hwnd, int lParam) {
    final pidPtr = calloc<Uint32>();
    try {
      GetWindowThreadProcessId(hwnd, pidPtr);
      if (pidPtr.value != targetPid) return TRUE; // 不是本进程，继续枚举
      // 只改顶层窗口（不改 console / 子窗口等）
      if (GetWindow(hwnd, GW_OWNER) != 0) return TRUE;
      // 只改可见窗口
      if (IsWindowVisible(hwnd) == 0) return TRUE;
      final wide = title.toNativeUtf16();
      try {
        SetWindowText(hwnd, wide);
      } finally {
        calloc.free(wide);
      }
    } finally {
      calloc.free(pidPtr);
    }
    return TRUE; // 继续枚举，让多窗口情况下都改到
  }
}
