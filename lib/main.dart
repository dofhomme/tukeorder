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
import 'services/app_update_service.dart';
import 'services/app_version_service.dart';
import 'services/auth_session_store.dart';
import 'services/auth_service.dart';
import 'services/cloud_sync_coordinator.dart';
import 'services/database_service.dart';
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
          context.read<AuthProvider>().bindSalesSheet(
                context.read<SalesSheetProvider>(),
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

  @override
  void initState() {
    super.initState();
    if (PlatformHelper.isMobile) {
      WidgetsBinding.instance.addObserver(this);
    }
    _init();
  }

  @override
  void dispose() {
    if (PlatformHelper.isMobile) {
      WidgetsBinding.instance.removeObserver(this);
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!PlatformHelper.isMobile || state != AppLifecycleState.resumed) {
      return;
    }
    unawaited(_restoreSessionAfterResume());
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

  Future<void> _init() async {
    await Future.wait([
      context.read<AuthProvider>().refresh(),
      DatabaseService.warmUp(),
    ]);
    unawaited(Printer.instance.tryAutoReconnect());
    if (!mounted) return;
    setState(() => _ready = true);
  }

  void _scheduleStartupTasks() {
    if (_startupTasksScheduled) return;
    _startupTasksScheduled = true;

    unawaited(_syncCloudInBackground());
    // 版本更新检查改在 MainShellScreen（进入主界面/从后台回到前台时），
    // 避免仅在登录页检查一次导致进主页后不再提示。
  }

  Future<void> _syncCloudInBackground() async {
    if (!await AuthService.instance.isLoggedIn) return;
    CloudSyncCoordinator.runInBackground();
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    _scheduleStartupTasks();

    return Consumer<AuthProvider>(
      builder: (_, auth, __) {
        if (!auth.checked) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        // 每次登录状态变更后刷新 Windows 窗口标题（非 Windows 平台是 no-op）。
        _refreshWindowTitle(auth.isLoggedIn);
        if (!auth.isLoggedIn) {
          return const LoginScreen();
        }
        return const MainShellScreen();
      },
    );
  }

  Future<void> _refreshWindowTitle(bool loggedIn) async {
    if (!loggedIn) {
      WindowTitle.reset();
      return;
    }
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
  }
}
