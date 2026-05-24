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
import 'services/auth_service.dart';
import 'services/database_service.dart';
import 'services/printer/printer.dart';
import 'services/team_service.dart';
import 'widgets/app_update_dialog.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await DatabaseService.warmUp();
  Printer.instance.tryAutoReconnect();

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

class _BootstrapState extends State<_Bootstrap> {
  bool _ready = false;
  bool _startupTasksScheduled = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    await context.read<AuthProvider>().refresh();
    if (!mounted) return;
    setState(() => _ready = true);
  }

  void _scheduleStartupTasks() {
    if (_startupTasksScheduled) return;
    _startupTasksScheduled = true;

    unawaited(_syncCloudInBackground());

    if (AppUpdateService.instance.isSupported) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        AppUpdateDialog.showIfNeeded(context, onStartup: true);
      });
    }
  }

  Future<void> _syncCloudInBackground() async {
    if (!await AuthService.instance.isLoggedIn) return;
    try {
      await TeamService.instance.syncCloudData();
    } catch (_) {
      // 启动同步失败不阻断使用，可在「同步云端数据」重试
    }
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
        if (!auth.isLoggedIn) {
          return const LoginScreen();
        }
        return const MainShellScreen();
      },
    );
  }
}
