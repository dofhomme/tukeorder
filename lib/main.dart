import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'config/app_config.dart';
import 'config/theme.dart';
import 'providers/main_shell_provider.dart';
import 'providers/auth_provider.dart';
import 'providers/cart_provider.dart';
import 'providers/printer_provider.dart';
import 'providers/sales_sheet_provider.dart';
import 'screens/login_screen.dart';
import 'screens/main_shell_screen.dart';
import 'services/advanced_settings_service.dart';
import 'services/app_update_service.dart';
import 'services/app_version_service.dart';
import 'widgets/app_startup_loading.dart';
import 'services/auth_session_store.dart';
import 'services/auth_service.dart';
import 'services/cloud_sync_coordinator.dart';
import 'services/database_service.dart';
import 'services/print_options_service.dart';
import 'services/print_template_service.dart';
import 'services/sales_sheet_column_service.dart';
import 'services/session_guard_service.dart';
import 'services/printer/printer.dart';
import 'services/shop_settings_service.dart';
import 'utils/app_messenger.dart';
import 'utils/app_toast.dart';
import 'utils/app_update_trigger.dart';
import 'utils/platform_helper.dart';
import 'utils/window_title.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await AppVersionService.init();
  AppUpdateService.resetForNewLaunch();
  await AuthSessionStore.instance.restoreToPreferencesIfNeeded();

  runApp(const TukeApp());
}

class TukeApp extends StatelessWidget {
  const TukeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => CartProvider()),
        ChangeNotifierProvider(create: (_) => SalesSheetProvider()),
        ChangeNotifierProvider(create: (_) => MainShellProvider()),
        ChangeNotifierProvider(create: (_) => PrinterProvider()),
      ],
      child: Builder(
        builder: (context) {
          final auth = context.read<AuthProvider>();
          auth.bindSalesSheet(context.read<SalesSheetProvider>());
          SessionGuardService.bind(
            isLoggedIn: () => auth.isLoggedIn,
            onRemoteLogout: auth.logoutDueToRemoteLogin,
          );
          return MaterialApp(
            title: AppConfig.appName,
            debugShowCheckedModeBanner: false,
            scaffoldMessengerKey: rootScaffoldMessengerKey,
            navigatorKey: rootNavigatorKey,
            theme: AppTheme.light(),
            locale: const Locale('zh', 'CN'),
            supportedLocales: const [
              Locale('zh', 'CN'),
              Locale('en', 'US'),
            ],
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: const _Bootstrap(),
          );
        },
      ),
    );
  }
}

/// 启动：鉴权 → 进入主界面；后台同步云端；Android 冷启动检查 APK 更新
class _Bootstrap extends StatefulWidget {
  const _Bootstrap();

  @override
  State<_Bootstrap> createState() => _BootstrapState();
}

class _BootstrapState extends State<_Bootstrap> with WidgetsBindingObserver {
  bool _ready = false;
  bool _startupTasksScheduled = false;
  double _progress = 0;
  String _statusMessage = '正在启动…';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    if (PlatformHelper.isMobile) {
      unawaited(_restoreSessionAfterResume());
    }
    SessionGuardService.onAppResumed();
    _pullCloudOnResumeIfLoggedIn();
  }

  void _pullCloudOnResumeIfLoggedIn() {
    if (!mounted) return;
    final auth = context.read<AuthProvider>();
    if (!auth.isLoggedIn) return;
    CloudSyncCoordinator.runInBackground();
  }

  /// APK 安装完成回到前台时，若 prefs 被清空则从文件备份恢复登录态。
  Future<void> _restoreSessionAfterResume() async {
    final restored =
        await AuthSessionStore.instance.restoreToPreferencesIfNeeded();
    if (!mounted) return;
    final sessionOk = await AuthService.instance.isLoggedIn;
    if (!mounted) return;
    if (!restored && !sessionOk) return;
    final auth = context.read<AuthProvider>();
    if (!auth.isLoggedIn && sessionOk) {
      await auth.refresh();
      if (mounted) setState(() {});
    }
    if (mounted && context.read<AuthProvider>().isLoggedIn) {
      CloudSyncCoordinator.runInBackground();
    }
  }

  void _reportProgress(double value, String message) {
    if (!mounted) return;
    setState(() {
      _progress = value.clamp(0.0, 1.0);
      _statusMessage = message;
    });
  }

  /// 让进度条有机会刷新到屏幕，避免长时间 await 时一直停在上一帧（如 5%）。
  Future<void> _yieldToUi() async {
    await Future<void>.delayed(Duration.zero);
    if (!mounted) return;
    await SchedulerBinding.instance.endOfFrame;
  }

  Future<void> _runStep(
    double progress,
    String message,
    Future<void> Function() action,
  ) async {
    _reportProgress(progress, message);
    await _yieldToUi();
    await action();
  }

  Future<void> _preloadLoggedInSettings() async {
    await Future.wait([
      ShopSettingsService.instance.load(),
      PrintOptionsService.instance.load(),
      PrintTemplateService.instance.load(),
      SalesSheetColumnService.instance.load(),
      AdvancedSettingsService.instance.load(),
    ]);
  }

  Future<void> _init() async {
    final auth = context.read<AuthProvider>();

    try {
      if (PlatformHelper.isDesktop) {
        await _runStep(
          0.05,
          '正在初始化数据库…',
          DatabaseService.ensureInitialized,
        );

        // 冷启动不阻塞等待云端全量同步（后台拉取，避免卡在 5%/22%）
        await _runStep(
          0.32,
          '正在验证登录…',
          () => auth.refresh(),
        );

        await _runStep(
          0.62,
          '正在打开本地数据库…',
          DatabaseService.warmUp,
        );

        if (auth.isLoggedIn) {
          await _runStep(
            0.88,
            '正在加载店铺与打印设置…',
            _preloadLoggedInSettings,
          );
        }

        // 注意：版本更新检查改为「进入主界面后异步」执行，避免在网络抖动
        // 时阻塞 Bootstrap 10+ 秒导致界面卡死。详见 _scheduleStartupTasks。
        _reportProgress(1.0, '加载完成');
        await Future<void>.delayed(const Duration(milliseconds: 200));

        Future<void>.delayed(const Duration(seconds: 4), () {
          unawaited(Printer.instance.tryAutoReconnect());
        });
      } else {
        await _runStep(
          0.18,
          '正在验证登录…',
          () async {
            await Future.wait([
              auth.refresh(),
              DatabaseService.warmUp(),
            ]);
          },
        );
        // 注意：版本更新检查改为「进入主界面后异步」执行，移动端冷启动同样不阻塞。
        _reportProgress(1.0, '加载完成');
        await Future<void>.delayed(const Duration(milliseconds: 120));
        unawaited(Printer.instance.tryAutoReconnect());
      }
    } catch (e, st) {
      debugPrint('Bootstrap init failed: $e\n$st');
      _reportProgress(
        _progress > 0 ? _progress : 0.05,
        '启动异常：$e',
      );
      // 仍进入应用，便于登录或重试；云端同步可在「我的」手动触发
      try {
        if (!auth.checked) {
          await auth.refresh();
        }
      } catch (_) {}
    }

    if (!mounted) return;
    setState(() => _ready = true);
  }

  void _scheduleStartupTasks() {
    if (_startupTasksScheduled) return;
    _startupTasksScheduled = true;

    Future<void> pull() async {
      if (!await AuthService.instance.isLoggedIn) return;
      CloudSyncCoordinator.runInBackground();
    }

    if (PlatformHelper.isWindows) {
      Future<void>.delayed(const Duration(seconds: 3), pull);
    } else {
      unawaited(pull());
    }

    // 进入主界面后再异步检查版本更新，让 UI 先渲染完，避免冷启动被网络阻塞
    if (AppUpdateService.instance.isSupported) {
      AppUpdateTrigger.schedule(
        onStartup: true,
        // 桌面端晚一点，让 splash 退出动画完成；移动端可以稍快
        delay: PlatformHelper.isDesktop
            ? const Duration(milliseconds: 1500)
            : const Duration(milliseconds: 900),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return AppStartupLoading(
        progress: _progress,
        message: _statusMessage,
      );
    }

    _scheduleStartupTasks();

    return Consumer<AuthProvider>(
      builder: (_, auth, __) {
        if (!auth.checked) {
          return AppStartupLoading(
            progress: _progress,
            message: '正在验证登录…',
          );
        }
        // 每次登录状态变更后刷新 Windows 窗口标题（非 Windows 平台是 no-op）。
        _refreshWindowTitle(auth.isLoggedIn);
        if (auth.isLoggedIn) {
          SessionGuardService.ensureStarted();
        } else {
          SessionGuardService.stop();
        }
        if (!auth.isLoggedIn) {
          return const LoginScreen();
        }
        return const MainShellScreen();
      },
    );
  }

  void _refreshWindowTitle(bool loggedIn) {
    if (!loggedIn) {
      WindowTitle.reset();
      return;
    }
    unawaited(() async {
      try {
        final phone = await AuthService.instance.loggedInPhone;
        final shop = await ShopSettingsService.instance.load();
        WindowTitle.setUser(
          displayName: phone,
          shopName: shop.name,
        );
      } catch (_) {
        WindowTitle.reset();
      }
    }());
  }
}
