import 'dart:async';

import 'package:flutter/material.dart';

import '../services/app_update_service.dart';
import '../services/printer/printer.dart';
import '../utils/platform_helper.dart';
import '../widgets/app_update_dialog.dart';
import 'home_screen.dart';
import 'mine_tab_screen.dart';
import 'my_products_tab_screen.dart';
import 'print_preview_dialog.dart';
import 'print_text_tab_screen.dart';

/// 主框架：底部四栏导航
class MainShellScreen extends StatefulWidget {
  const MainShellScreen({super.key});

  @override
  State<MainShellScreen> createState() => _MainShellScreenState();
}

class _MainShellScreenState extends State<MainShellScreen> {
  int _index = 0;
  StreamSubscription<PrintPreview>? _printSub;

  @override
  void initState() {
    super.initState();
    if (Printer.instance.isDemoMode) {
      _printSub = Printer.instance.printStream.listen((preview) {
        if (!mounted) return;
        PrintPreviewDialog.show(context, preview);
      });
    }

    if (AppUpdateService.instance.isSupported) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        AppUpdateDialog.showIfNeeded(context);
      });
    }
  }

  @override
  void dispose() {
    _printSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final body = IndexedStack(
      index: _index,
      children: const [
        HomeScreen(),
        MyProductsTabScreen(),
        PrintTextTabScreen(),
        MineTabScreen(),
      ],
    );

    final shell = Scaffold(
      body: body,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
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
            icon: Icon(Icons.edit_note_outlined),
            selectedIcon: Icon(Icons.edit_note),
            label: '打印文本',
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
