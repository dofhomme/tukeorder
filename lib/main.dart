import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'config/app_config.dart';
import 'config/theme.dart';
import 'providers/cart_provider.dart';
import 'providers/printer_provider.dart';
import 'providers/sales_sheet_provider.dart';
import 'screens/home_screen.dart';
import 'screens/onboarding_screen.dart';
import 'services/database_service.dart';
import 'services/printer/printer.dart';
import 'utils/platform_helper.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  // 桌面平台需要先把 SQLite 切换到 FFI 后端
  DatabaseService.ensureInitialized();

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
        ChangeNotifierProvider(create: (_) => CartProvider()),
        ChangeNotifierProvider(create: (_) => SalesSheetProvider()),
        ChangeNotifierProvider(create: (_) => PrinterProvider()),
      ],
      child: MaterialApp(
        title: AppConfig.appName,
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        home: const _Bootstrap(),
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
        onFinished: () => setState(() => _onboarded = true),
      );
    }
    return const _RootWithDemoBanner();
  }
}

/// 演示模式（桌面 / Web）顶部加一条提示条
class _RootWithDemoBanner extends StatelessWidget {
  const _RootWithDemoBanner();

  @override
  Widget build(BuildContext context) {
    final home = const HomeScreen();
    if (!PlatformHelper.isDemoMode) return home;
    return Banner(
      message: '预览模式',
      location: BannerLocation.topEnd,
      color: Colors.orange,
      child: home,
    );
  }
}
