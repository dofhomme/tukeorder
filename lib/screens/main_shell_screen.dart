import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/main_shell_provider.dart';
import '../services/app_update_service.dart';
import '../services/auth_service.dart';
import '../services/cloud_sync_coordinator.dart';
import '../services/cloud_sync_queue_service.dart';
import '../services/printer/printer.dart';
import '../utils/app_update_trigger.dart';
import '../utils/platform_helper.dart';
import 'home_screen.dart';
import 'mine_tab_screen.dart';
import 'my_products_tab_screen.dart';
import 'print_preview_dialog.dart';
import 'order_history_screen.dart';

/// 主框架：底部四栏导航
class MainShellScreen extends StatefulWidget {
  const MainShellScreen({super.key});

  @override
  State<MainShellScreen> createState() => _MainShellScreenState();
}

class _MainShellScreenState extends State<MainShellScreen>
    with WidgetsBindingObserver {
  StreamSubscription<PrintPreview>? _printSub;
  DateTime? _lastAutoUpdateCheck;
  DateTime? _lastResumeSyncAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (Printer.instance.isDemoMode) {
      _printSub = Printer.instance.printStream.listen((preview) {
        if (!mounted) return;
        PrintPreviewDialog.show(context, preview);
      });
    }

  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _printSub?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkUpdateOnLaunch(fromResume: true);
      _syncOnResume();
    }
  }

  /// App 从后台回前台时尝试一次后台同步。
  ///
  /// - 节流 15 秒：电脑/手机切前后台后尽快对齐云端，又不至于抖动；
  /// - 仅在已登录时执行；
  /// - 始终 fire-and-forget，不阻塞 UI；
  /// - 先 flush 离线订单队列（断网期保存的订单），再走完整 pull。
  void _syncOnResume() {
    final now = DateTime.now();
    if (_lastResumeSyncAt != null &&
        now.difference(_lastResumeSyncAt!) < const Duration(seconds: 15)) {
      return;
    }
    _lastResumeSyncAt = now;
    unawaited(() async {
      try {
        if (!await AuthService.instance.isLoggedIn) return;
        await CloudSyncQueueService.instance.flushPendingOrders();
        CloudSyncCoordinator.runInBackground();
      } catch (_) {
        // 后台同步失败仅记忆下次重试，不打扰用户
      }
    }());
  }

  /// 从后台回到前台时检查更新（冷启动已在启动页完成自检）。
  void _checkUpdateOnLaunch({bool fromResume = false}) {
    if (!AppUpdateService.instance.isSupported || !mounted) return;
    if (!fromResume && AppUpdateService.coldStartUpdateChecked) return;
    final now = DateTime.now();
    if (_lastAutoUpdateCheck != null &&
        now.difference(_lastAutoUpdateCheck!) < const Duration(seconds: 2)) {
      return;
    }
    _lastAutoUpdateCheck = now;
    AppUpdateTrigger.schedule(
      onStartup: fromResume,
      delay: const Duration(milliseconds: 400),
    );
  }

  @override
  Widget build(BuildContext context) {
    final shellIndex = context.watch<MainShellProvider>().index;
    final body = IndexedStack(
      index: shellIndex,
      children: const [
        HomeScreen(),
        MyProductsTabScreen(),
        OrderHistoryScreen(),
        MineTabScreen(),
      ],
    );

    final shell = Scaffold(
      body: body,
      bottomNavigationBar: NavigationBar(
        selectedIndex: shellIndex,
        onDestinationSelected: (i) =>
            context.read<MainShellProvider>().selectTab(i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: '首页',
          ),
          NavigationDestination(
            icon: Icon(Icons.inventory_2_outlined),
            selectedIcon: Icon(Icons.inventory_2),
            label: '我的商品',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long),
            label: '查看订单',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: '我的',
          ),
        ],
      ),
    );

    if (!PlatformHelper.isDemoMode) return shell;
    return Banner(
      message: '预览',
      location: BannerLocation.topEnd,
      color: Colors.orange,
      child: shell,
    );
  }
}
