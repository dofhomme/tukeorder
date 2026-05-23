import 'package:flutter/material.dart';

import '../models/print_options_settings.dart';
import '../services/print_options_service.dart';
import '../widgets/settings_radio_toggle.dart';
import 'printer_device_screen.dart';

/// 打印设置（截图样式：开关列表 + 步进 + 模式 + 保存/恢复默认）
class PrinterSettingsScreen extends StatefulWidget {
  const PrinterSettingsScreen({super.key});

  @override
  State<PrinterSettingsScreen> createState() => _PrinterSettingsScreenState();
}

class _PrinterSettingsScreenState extends State<PrinterSettingsScreen> {
  PrintOptionsSettings _s = PrintOptionsSettings.defaults;
  bool _loading = true;
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = await PrintOptionsService.instance.load();
    if (mounted) {
      setState(() {
        _s = s;
        _loading = false;
        _dirty = false;
      });
    }
  }

  void _patch(PrintOptionsSettings next) {
    setState(() {
      _s = next;
      _dirty = true;
    });
  }

  Future<void> _save() async {
    await PrintOptionsService.instance.save(_s);
    if (mounted) {
      setState(() => _dirty = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已保存')),
      );
    }
  }

  Future<void> _reset() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('恢复默认设置'),
        content: const Text('确定恢复打印设置为默认值？'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('确定')),
        ],
      ),
    );
    if (ok != true) return;
    await PrintOptionsService.instance.resetDefaults();
    await _load();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已恢复默认')),
      );
    }
  }

  Future<void> _pickPrintMode() async {
    final picked = await showModalBottomSheet<PrintMode>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: PrintMode.values
              .map(
                (m) => ListTile(
                  title: Text(m.label),
                  trailing: _s.printMode == m
                      ? const Icon(Icons.check, color: Colors.blue)
                      : null,
                  onTap: () => Navigator.pop(ctx, m),
                ),
              )
              .toList(),
        ),
      ),
    );
    if (picked != null) _patch(_s.copyWith(printMode: picked));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('打印机设置')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Expanded(
                  child: ListView(
                    children: [
                      SettingsRadioToggle(
                        title: '打印利润：',
                        subtitle: '小票上面打印利润(模版3、4)',
                        value: _s.printProfit,
                        onChanged: (v) => _patch(_s.copyWith(printProfit: v)),
                      ),
                      const Divider(height: 1),
                      SettingsRadioToggle(
                        title: '添加打印编号：',
                        subtitle: '小票上面商品名字之前都加个编号',
                        value: _s.printLineNumber,
                        onChanged: (v) =>
                            _patch(_s.copyWith(printLineNumber: v)),
                      ),
                      const Divider(height: 1),
                      SettingsRadioToggle(
                        title: '添加打印欠款：',
                        subtitle: '小票上面显示当前客户的欠款数',
                        value: _s.printArrears,
                        onChanged: (v) => _patch(_s.copyWith(printArrears: v)),
                      ),
                      const Divider(height: 1),
                      SettingsRadioToggle(
                        title: '添加打印地址：',
                        subtitle: '小票上面显示当前用户设置的地址',
                        value: _s.printAddress,
                        onChanged: (v) => _patch(_s.copyWith(printAddress: v)),
                      ),
                      const Divider(height: 1),
                      SettingsRadioToggle(
                        title: '自动保存订单：',
                        subtitle: '打印完成自动保存订单',
                        value: _s.autoSaveOrderAfterPrint,
                        onChanged: (v) =>
                            _patch(_s.copyWith(autoSaveOrderAfterPrint: v)),
                      ),
                      const Divider(height: 1),
                      _stepperRow(),
                      const Divider(height: 1),
                      InkWell(
                        onTap: _pickPrintMode,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 14),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: const [
                                    Text(
                                      '切换打印模式：',
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    SizedBox(height: 4),
                                    Text(
                                      '默认打印模式出现缺失时切换至此模式',
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: Color(0xFFE53935),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Text(
                                _s.printMode.label,
                                style: const TextStyle(
                                  fontSize: 15,
                                  color: Colors.blue,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const Divider(height: 8, thickness: 8, color: Color(0xFFF5F5F5)),
                      ListTile(
                        leading: const Icon(Icons.bluetooth),
                        title: const Text('连接蓝牙打印机'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const PrinterDeviceScreen(),
                          ),
                        ),
                      ),
                      ListTile(
                        leading: const Icon(Icons.description_outlined),
                        title: const Text('打印模版设置'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const PrintTemplateConfigScreen(),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    child: Column(
                      children: [
                        SizedBox(
                          width: double.infinity,
                          height: 48,
                          child: FilledButton(
                            onPressed: _dirty ? _save : _save,
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF2196F3),
                            ),
                            child: const Text('保存', style: TextStyle(fontSize: 17)),
                          ),
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          height: 48,
                          child: FilledButton(
                            onPressed: _reset,
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFFE53935),
                            ),
                            child: const Text(
                              '恢复默认设置',
                              style: TextStyle(fontSize: 17),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _stepperRow() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Text(
                  '打印缺失修正：',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
                SizedBox(height: 4),
                Text(
                  '打印缺失时微调(增大)此参数',
                  style: TextStyle(fontSize: 13, color: Color(0xFFE53935)),
                ),
              ],
            ),
          ),
          Row(
            children: [
              _stepBtn(Icons.remove, () {
                if (_s.printMissingCorrection > 0) {
                  _patch(_s.copyWith(
                      printMissingCorrection: _s.printMissingCorrection - 1));
                }
              }),
              SizedBox(
                width: 36,
                child: Text(
                  '${_s.printMissingCorrection}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 16),
                ),
              ),
              _stepBtn(Icons.add, () {
                if (_s.printMissingCorrection < 20) {
                  _patch(_s.copyWith(
                      printMissingCorrection: _s.printMissingCorrection + 1));
                }
              }),
            ],
          ),
        ],
      ),
    );
  }

  Widget _stepBtn(IconData icon, VoidCallback onTap) {
    return Material(
      color: Colors.grey.shade200,
      borderRadius: BorderRadius.circular(4),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        child: SizedBox(
          width: 32,
          height: 32,
          child: Icon(icon, size: 18),
        ),
      ),
    );
  }
}
