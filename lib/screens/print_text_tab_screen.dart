import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/app_colors.dart';
import '../providers/printer_provider.dart';
import '../services/custom_print_text_service.dart';
import '../widgets/app_page_ui.dart';
import '../services/printer/printer.dart';
import 'printer_device_screen.dart';

/// 底部栏：自定义打印文本（大文本框，直接打印）
class PrintTextTabScreen extends StatefulWidget {
  const PrintTextTabScreen({super.key});

  @override
  State<PrintTextTabScreen> createState() => _PrintTextTabScreenState();
}

class _PrintTextTabScreenState extends State<PrintTextTabScreen> {
  final _textCtrl = TextEditingController();
  bool _loading = true;
  bool _printing = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final text = await CustomPrintTextService.instance.load();
    if (!mounted) return;
    setState(() {
      _textCtrl.text = text;
      _loading = false;
    });
  }

  @override
  void dispose() {
    _textCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    await CustomPrintTextService.instance.save(_textCtrl.text);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已保存自定义文本')),
    );
  }

  Future<void> _print() async {
    final text = _textCtrl.text.trim();
    if (text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先输入要打印的内容')),
      );
      return;
    }

    await _save();

    if (!mounted) return;
    final printer = context.read<PrinterProvider>();
    if (!printer.isConnected) {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const PrinterDeviceScreen()),
      );
      if (!mounted) return;
      if (!context.read<PrinterProvider>().isConnected) {
        return;
      }
    }

    setState(() => _printing = true);
    final ok = await Printer.instance.printRawText(text);
    if (mounted) {
      setState(() => _printing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ok ? '已发送打印' : '打印失败，请检查打印机连接')),
      );
    }
  }

  void _openTemplateSettings() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const PrintTemplateConfigScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.pageBg,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppTabHeader(
            title: '自定义打印',
            actions: [
              TextButton(
                onPressed: _openTemplateSettings,
                child: const Text(
                  '打印模版',
                  style: TextStyle(color: Colors.white),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              '在此输入要打印的内容，按行输出到热敏纸。抬头、时间、足部可在「打印模版」中设置。',
              style: TextStyle(fontSize: 13, color: Colors.grey.shade700),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: TextField(
                controller: _textCtrl,
                maxLines: null,
                expands: true,
                textAlignVertical: TextAlignVertical.top,
                decoration: InputDecoration(
                  hintText: '请输入自定义打印文本…\n\n例如：\n欢迎光临\n今日特价商品\n……',
                  filled: true,
                  fillColor: Colors.grey.shade50,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  contentPadding: const EdgeInsets.all(16),
                ),
                style: const TextStyle(fontSize: 16, height: 1.5),
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _save,
                      icon: const Icon(Icons.save_outlined),
                      label: const Text('保存'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: FilledButton.icon(
                      onPressed: _printing ? null : _print,
                      icon: _printing
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.print),
                      label: const Text('打印'),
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
}
