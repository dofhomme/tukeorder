import 'dart:async';

import 'auth_service.dart';

/// 单设备登录：轮询会话状态，被其它端顶下线时自动退出并提示。
class SessionGuardService {
  SessionGuardService._();

  static Timer? _timer;
  static bool _checking = false;
  static bool Function()? _isLoggedIn;
  static Future<void> Function(String message)? onRemoteLogout;

  static void bind({
    required bool Function() isLoggedIn,
    required Future<void> Function(String message) onRemoteLogout,
  }) {
    _isLoggedIn = isLoggedIn;
    SessionGuardService.onRemoteLogout = onRemoteLogout;
  }

  static void ensureStarted() {
    if (_timer != null) return;
    _timer = Timer.periodic(const Duration(seconds: 15), (_) {
      unawaited(verifyOrKick());
    });
    unawaited(verifyOrKick());
  }

  static void stop() {
    _timer?.cancel();
    _timer = null;
  }

  /// 任意 API 返回「请先登录」时调用；若确为被顶号则退出。
  static Future<bool> verifyOrKick() async {
    if (_checking) return false;
    _checking = true;
    try {
      final status = await AuthService.instance.checkSessionStatus();
      if (status.valid) return false;
      if (_isLoggedIn?.call() != true) return false;
      final handler = onRemoteLogout;
      if (handler == null) return false;
      stop();
      if (status.kicked) {
        await handler(
          status.message ?? '您的账号已在其它设备登录，本设备已自动退出',
        );
        return true;
      }
      if (status.message != null && status.message!.isNotEmpty) {
        await handler(status.message!);
        return true;
      }
      return false;
    } finally {
      _checking = false;
    }
  }

  /// App 从后台回到前台时立即检查。
  static void onAppResumed() {
    if (_isLoggedIn?.call() != true) return;
    unawaited(verifyOrKick());
  }
}
