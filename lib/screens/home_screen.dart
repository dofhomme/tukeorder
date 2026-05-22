import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/app_config.dart';
import '../providers/printer_provider.dart';
import '../services/database_service.dart';
import '../services/printer/printer.dart';
import 'about_screen.dart';
import 'create_order_screen.dart';
import 'order_history_screen.dart';
import 'print_preview_dialog.dart';
import 'printer_settings_screen.dart';
import 'product_list_screen.dart';
import 'sync_settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _productCount = 0;
  StreamSubscription<PrintPreview>? _printSub;

  @override
  void initState() {
    super.initState();
    _loadStats();
    // 全局监听打印事件：演示模式下自动弹出小票预览
    if (Printer.instance.isDemoMode) {
      _printSub = Printer.instance.printStream.listen((preview) {
        if (!mounted) return;
        PrintPreviewDialog.show(context, preview);
      });
    }
  }

  @override
  void dispose() {
    _printSub?.cancel();
    super.dispose();
  }

  Future<void> _loadStats() async {
    final c = await DatabaseService.instance.productCount();
    if (mounted) setState(() => _productCount = c);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(AppConfig.appName),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(AppConfig.versionDisplay,
                  style: const TextStyle(fontSize: 11)),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.info_outline),
            tooltip: '关于',
            onPressed: () => _push(const AboutScreen()),
          ),
          IconButton(
            icon: const Icon(Icons.print),
            tooltip: '打印机',
            onPressed: () => _push(const PrinterSettingsScreen()),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadStats,
        child: ListView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            if (Printer.instance.isDemoMode) _demoModeCard(),
            _printerCard(),
            _statsCard(),
            const SizedBox(height: 8),
            _gridSection(),
          ],
        ),
      ),
    );
  }

  // ---------- 演示模式提示 ----------
  Widget _demoModeCard() {
    return Card(
      color: const Color(0xFFFFF8E1),
      child: const Padding(
        padding: EdgeInsets.all(12),
        child: Row(
          children: [
            Icon(Icons.info_outline, color: Colors.orange),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                '当前为电脑预览模式：所有打印动作都会弹出"小票预览"窗口，'
                '不会真正发送到打印机。把 App 打成 APK 安装到 Android 手机即可使用真蓝牙打印。',
                style: TextStyle(fontSize: 13, color: Color(0xFF8D6E63)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------- 打印机状态卡片 ----------
  Widget _printerCard() {
    return Consumer<PrinterProvider>(
      builder: (_, p, __) => Card(
        child: ListTile(
          leading: Icon(
            Icons.print,
            size: 32,
            color: p.isConnected ? Colors.green : Colors.grey,
          ),
          title: Text(p.isConnected ? '打印机已连接' : '打印机未连接',
              style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text(p.isConnected
              ? '${p.deviceName ?? '未知设备'}${p.isDemoMode ? '（演示）' : ''}'
              : '点击进入打印机设置，连接蓝牙打印机'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _push(const PrinterSettingsScreen()),
        ),
      ),
    );
  }

  // ---------- 商品库统计 ----------
  Widget _statsCard() {
    return Card(
      child: ListTile(
        leading: const Icon(Icons.inventory_2_outlined, size: 32),
        title: const Text('本地商品库',
            style: TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text('共 $_productCount 条商品'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () async {
          await _push(const ProductListScreen());
          _loadStats();
        },
      ),
    );
  }

  // ---------- 主功能入口 ----------
  Widget _gridSection() {
    final actions = <_HomeAction>[
      _HomeAction(
        icon: Icons.receipt_long,
        label: '开单',
        color: Colors.blue,
        onTap: () => _push(const CreateOrderScreen()),
      ),
      _HomeAction(
        icon: Icons.history,
        label: '订单历史',
        color: Colors.orange,
        onTap: () => _push(const OrderHistoryScreen()),
      ),
      _HomeAction(
        icon: Icons.cloud_download_outlined,
        label: '同步数据',
        color: Colors.teal,
        onTap: () async {
          await _push(const SyncSettingsScreen());
          _loadStats();
        },
      ),
      _HomeAction(
        icon: Icons.bluetooth,
        label: '打印机',
        color: Colors.purple,
        onTap: () => _push(const PrinterSettingsScreen()),
      ),
    ];

    return Padding(
      padding: const EdgeInsets.all(12),
      child: GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
        childAspectRatio: 1.3,
        children: actions
            .map((a) => InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: a.onTap,
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.05),
                          blurRadius: 6,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(a.icon, color: a.color, size: 40),
                        const SizedBox(height: 8),
                        Text(a.label,
                            style: const TextStyle(
                                fontSize: 16, fontWeight: FontWeight.w500)),
                      ],
                    ),
                  ),
                ))
            .toList(),
      ),
    );
  }

  Future<void> _push(Widget page) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
}

class _HomeAction {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  _HomeAction({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });
}
