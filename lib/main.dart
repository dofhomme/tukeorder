import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'config/app_config.dart';
import 'config/theme.dart';
import 'providers/auth_provider.dart';
import 'providers/cart_provider.dart';
import 'providers/printer_provider.dart';
import 'providers/sales_sheet_provider.dart';
import 'screens/login_screen.dart';
import 'screens/main_shell_screen.dart';
import 'screens/onboarding_screen.dart';
import 'services/database_service.dart';
import 'services/permission_service.dart';
import 'services/printer/printer.dart';
import 'services/team_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 桌面/Web 才切换 SQLite FFI；Android 仅 sqflite
  await DatabaseService.ensureInitialized();

  // 启动后尝试重连打印机（演示模式下自动连上模拟设备）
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
            home: const _Bootstrap(),
          );
        },
      ),
    );
  }
}

/// 启动决策：第一次进来走引导页，之后直接进首页
class _Bootstrap extends StatefulWidget {
  const _Bootstrap();

  @override
  State<_Bootstrap> createState() => _BootstrapState();
}

class _BootstrapState extends State<_Bootstrap> {
  bool? _onboarded;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    final done = await OnboardingScreen.isFinished();
    if (done && mounted) {
      await context.read<AuthProvider>().refresh();
      if (PermissionService.profile.isMember) {
        await TeamService.instance.syncFromBoss();
      }
    }
    if (!mounted) return;
    setState(() => _onboarded = done);
  }

  @override
  Widget build(BuildContext context) {
    if (_onboarded == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (!_onboarded!) {
      return OnboardingScreen(
        onFinished: () async {
          await context.read<AuthProvider>().refresh();
          if (mounted) setState(() => _onboarded = true);
        },
      );
    }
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
