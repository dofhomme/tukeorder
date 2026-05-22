import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/printer_provider.dart';
import '../services/printer/printer.dart';
import '../utils/permission_helper.dart';
import '../utils/platform_helper.dart';

class PrinterSettingsScreen extends StatefulWidget {
  const PrinterSettingsScreen({super.key});

  @override
  State<PrinterSettingsScreen> createState() => _PrinterSettingsScreenState();
}

class _PrinterSettingsScreenState extends State<PrinterSettingsScreen> {
  final PrinterService _service = Printer.instance;
  PrinterDevice? _selected;
  int _paperWidth = 58;

  @override
  void initState() {
    super.initState();
    _loadPaperWidth();
    _checkAndScan();
  }

  Future<void> _loadPaperWidth() async {
    final mm = await _service.paperWidth();
    if (mounted) setState(() => _paperWidth = mm);
  }

  Future<void> _checkAndScan() async {
    if (PlatformHelper.isMobile) {
      final ok = await PermissionHelper.requestBluetoothPermissions();
      if (!ok) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('未授予蓝牙/定位权限，无法扫描')),
          );
        }
        return;
      }
    }
    await _service.startScan();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('打印机设置'),
        actions: [
          StreamBuilder<bool>(
            stream: _service.isScanning,
            initialData: false,
            builder: (_, snap) => IconButton(
              icon: Icon(snap.data == true ? Icons.stop : Icons.refresh),
              tooltip: '刷新',
              onPressed: () async {
                if (snap.data == true) {
                  await _service.stopScan();
                } else {
                  await _checkAndScan();
                }
              },
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          _connectionBar(),
          _paperWidthBar(),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                _service.isDemoMode ? '可用的演示打印机' : '附近的蓝牙设备',
                style: const TextStyle(
                    fontWeight: FontWeight.bold, fontSize: 16),
              ),
            ),
          ),
          Expanded(
            child: StreamBuilder<List<PrinterDevice>>(
              stream: _service.scanResults,
              initialData: const [],
              builder: (_, snap) {
                final list = snap.data ?? const [];
                if (list.isEmpty) {
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(32),
                      child: Text(
                        '未发现设备\n请确认：\n1. 打印机已开机\n2. 已开启手机蓝牙\n3. 已授予权限\n\n点击右上角刷新重新扫描',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.grey),
                      ),
                    ),
                  );
                }
                return ListView.separated(
                  itemCount: list.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final d = list[i];
                    final isCurrent =
                        _service.currentDevice?.address == d.address;
                    return ListTile(
                      leading: Icon(
                        Icons.bluetooth,
                        color: isCurrent ? Colors.green : Colors.blueGrey,
                      ),
                      title: Text(d.name?.isNotEmpty == true
                          ? d.name!
                          : '未命名设备'),
                      subtitle: Text(d.address ?? ''),
                      trailing: isCurrent
                          ? const Text('已连接',
                              style: TextStyle(color: Colors.green))
                          : (_selected?.address == d.address
                              ? const Icon(Icons.check_circle,
                                  color: Colors.blue)
                              : null),
                      onTap: () => setState(() => _selected = d),
                    );
                  },
                );
              },
            ),
          ),
          _bottomBar(),
        ],
      ),
    );
  }

  // ---------- 顶部连接状态条 ----------
  Widget _connectionBar() {
    return Consumer<PrinterProvider>(
      builder: (_, p, __) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        color: p.isConnected ? Colors.green.shade50 : Colors.orange.shade50,
        child: Row(
          children: [
            Icon(
              p.isConnected ? Icons.check_circle : Icons.warning_amber,
              color: p.isConnected ? Colors.green : Colors.orange,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                p.isConnected
                    ? '已连接: ${p.deviceName ?? '未知设备'}${p.isDemoMode ? '（演示）' : ''}'
                    : '未连接打印机',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            if (p.isConnected)
              TextButton(
                onPressed: () async {
                  await _service.disconnect();
                },
                child: const Text('断开'),
              ),
          ],
        ),
      ),
    );
  }

  // ---------- 纸张宽度选择 ----------
  Widget _paperWidthBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          const Text('小票纸宽: ', style: TextStyle(fontSize: 16)),
          const SizedBox(width: 8),
          ChoiceChip(
            label: const Text('58mm'),
            selected: _paperWidth == 58,
            onSelected: (_) async {
              await _service.setPaperWidth(58);
              setState(() => _paperWidth = 58);
            },
          ),
          const SizedBox(width: 8),
          ChoiceChip(
            label: const Text('80mm'),
            selected: _paperWidth == 80,
            onSelected: (_) async {
              await _service.setPaperWidth(80);
              setState(() => _paperWidth = 80);
            },
          ),
        ],
      ),
    );
  }

  // ---------- 底部操作按钮 ----------
  Widget _bottomBar() {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                icon: const Icon(Icons.print_outlined),
                label: const Text('打印测试页'),
                onPressed: _service.isConnected
                    ? () async {
                        try {
                          await _service.printSelfTest();
                          _toast('已发送测试指令');
                        } catch (e) {
                          _toast('打印失败: $e');
                        }
                      }
                    : null,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ElevatedButton.icon(
                icon: const Icon(Icons.link),
                label: const Text('连接'),
                onPressed: _selected == null
                    ? null
                    : () async {
                        _toast('正在连接...');
                        final ok = await _service.connect(_selected!);
                        _toast(ok ? '连接成功' : '连接失败');
                      },
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }
}
