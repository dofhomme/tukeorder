import 'dart:async';

import 'package:flutter/material.dart';

/// 全局顶部 Toast。
///
/// 替代 `ScaffoldMessenger.showSnackBar`：所有提示从窗口**顶部**滑入，
/// 避免在电脑端被任务栏/输入法挡住或与底部导航重叠。
///
/// 用法：
/// ```dart
/// AppToast.success(context, '已保存');
/// AppToast.error(context, '保存失败：xxx');
/// AppToast.info(context, '正在同步…');
/// ```
///
/// 无 BuildContext 场景（后台云同步等）可调 [showGlobal]，前提是
/// [rootNavigatorKey] 已挂到根 MaterialApp 上。
class AppToast {
  AppToast._();

  static OverlayEntry? _entry;
  static Timer? _timer;

  /// 默认显示时长
  static const _defaultDuration = Duration(seconds: 2);

  static void info(
    BuildContext context,
    String message, {
    Duration duration = _defaultDuration,
  }) =>
      _show(context, message, _ToastKind.info, duration);

  static void success(
    BuildContext context,
    String message, {
    Duration duration = _defaultDuration,
  }) =>
      _show(context, message, _ToastKind.success, duration);

  static void warn(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 3),
  }) =>
      _show(context, message, _ToastKind.warn, duration);

  static void error(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 4),
  }) =>
      _show(context, message, _ToastKind.error, duration);

  /// 无 context 场景：用根 Navigator 拿 Overlay。
  /// 调用前需保证 `MaterialApp(navigatorKey: rootNavigatorKey, ...)` 已挂载。
  static void showGlobal(String message, {Duration? duration}) {
    final state = rootNavigatorKey.currentState;
    final overlay = state?.overlay;
    if (overlay == null) return;
    _doShow(
      overlay,
      message,
      _ToastKind.info,
      duration ?? _defaultDuration,
    );
  }

  static void _show(
    BuildContext context,
    String message,
    _ToastKind kind,
    Duration duration,
  ) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    _doShow(overlay, message, kind, duration);
  }

  static void _doShow(
    OverlayState overlay,
    String message,
    _ToastKind kind,
    Duration duration,
  ) {
    _entry?.remove();
    _timer?.cancel();
    final entry = OverlayEntry(
      builder: (_) => _TopToastWidget(message: message, kind: kind),
    );
    overlay.insert(entry);
    _entry = entry;
    _timer = Timer(duration, () {
      if (_entry == entry) {
        try {
          entry.remove();
        } catch (_) {}
        _entry = null;
      }
    });
  }
}

/// 根 Navigator key（在 MaterialApp 上设置 `navigatorKey: rootNavigatorKey`）。
final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

enum _ToastKind { info, success, warn, error }

class _TopToastWidget extends StatefulWidget {
  const _TopToastWidget({required this.message, required this.kind});

  final String message;
  final _ToastKind kind;

  @override
  State<_TopToastWidget> createState() => _TopToastWidgetState();
}

class _TopToastWidgetState extends State<_TopToastWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  )..forward();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final colors = _kindColors(widget.kind);
    return Positioned(
      top: media.padding.top + 8,
      left: 0,
      right: 0,
      child: SafeArea(
        bottom: false,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, -1.4),
            end: Offset.zero,
          ).animate(
            CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic),
          ),
          child: FadeTransition(
            opacity: _ctrl,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Material(
                  elevation: 6,
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: Container(
                      decoration: BoxDecoration(
                        color: colors.bg,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: colors.border, width: 1),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(colors.icon, color: colors.fg, size: 20),
                          const SizedBox(width: 10),
                          Flexible(
                            child: Text(
                              widget.message,
                              style: TextStyle(
                                color: colors.fg,
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  _ToastColors _kindColors(_ToastKind k) {
    switch (k) {
      case _ToastKind.success:
        return const _ToastColors(
          bg: Color(0xFFE8F5E9),
          border: Color(0xFF66BB6A),
          fg: Color(0xFF1B5E20),
          icon: Icons.check_circle_outline,
        );
      case _ToastKind.warn:
        return const _ToastColors(
          bg: Color(0xFFFFF3E0),
          border: Color(0xFFFFA726),
          fg: Color(0xFFE65100),
          icon: Icons.warning_amber_rounded,
        );
      case _ToastKind.error:
        return const _ToastColors(
          bg: Color(0xFFFFEBEE),
          border: Color(0xFFEF5350),
          fg: Color(0xFFB71C1C),
          icon: Icons.error_outline,
        );
      case _ToastKind.info:
        return const _ToastColors(
          bg: Color(0xFFE3F2FD),
          border: Color(0xFF42A5F5),
          fg: Color(0xFF0D47A1),
          icon: Icons.info_outline,
        );
    }
  }
}

class _ToastColors {
  const _ToastColors({
    required this.bg,
    required this.border,
    required this.fg,
    required this.icon,
  });
  final Color bg;
  final Color border;
  final Color fg;
  final IconData icon;
}
