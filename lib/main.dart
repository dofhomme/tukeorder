import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'config/app_config.dart';
import 'config/theme.dart';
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
import 'widgets/app_update_dialog.dart';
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
  }

  void _reportProgress(double value, String message) {
    if (!mounted) return;
    setState(() {
      _progress = value.clamp(0.0, 1.0);
      _statusMessage = message;
    });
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

    if (PlatformHelper.isDesktop) {
      _reportProgress(0.05, '正在初始化…');
      await DatabaseService.ensureInitialized();

      _reportProgress(0.22, '正在验证登录…');
      await auth.refresh();

      _reportProgress(0.48, '正在打开数据库…');
      await DatabaseService.warmUp();

      if (auth.isLoggedIn) {
        _reportProgress(0.72, '正在加载店铺与打印设置…');
        await _preloadLoggedInSettings();
      }

      _reportProgress(1.0, '加载完成');
      await Future<void>.delayed(const Duration(milliseconds: 280));

      Future<void>.delayed(const Duration(seconds: 4), () {
        unawaited(Printer.instance.tryAutoReconnect());
      });
    } else {
      _reportProgress(0.12, '正在验证登录…');
      await Future.wait([
        auth.refresh(),
        DatabaseService.warmUp(),
      ]);
      _reportProgress(1.0, '加载完成');
      await Future<void>.delayed(const Duration(milliseconds: 150));
      unawaited(Printer.instance.tryAutoReconnect());
    }

    if (!mounted) return;
    setState(() => _ready = true);
  }

  bool _updateCheckScheduled = false;

  void _scheduleStartupUpdateCheck() {
    if (_updateCheckScheduled || !AppUpdateService.instance.isSupported) {
      return;
    }
    _updateCheckScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future<void>.delayed(const Duration(milliseconds: 500), () {
        if (!mounted) return;
        final ctx = rootNavigatorKey.currentContext ?? context;
        if (!ctx.mounted) return;
        AppUpdateDialog.showIfNeeded(ctx, onStartup: true);
      });
    });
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
    _scheduleStartupUpdateCheck();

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
