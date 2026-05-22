import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../config/app_config.dart';
import '../providers/printer_provider.dart';
import '../providers/sales_sheet_provider.dart';
import '../services/database_service.dart';
import '../services/printer/printer.dart';
import '../services/shop_settings_service.dart';
import '../utils/formatters.dart';
import '../widgets/customer_picker_dialog.dart';
import 'print_preview_dialog.dart';
import 'printer_settings_screen.dart';
import 'settings_screen.dart';

/// 首页：销售开单本子（货号 / 单位 / 数量 / 单价 / 总额）
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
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
  }

  @override
  void dispose() {
    _printSub?.cancel();
    super.dispose();
  }

  Future<void> _pickCustomer(SalesSheetProvider sheet) async {
    final c = await CustomerPickerDialog.show(
      context,
      selected: sheet.selectedCustomer,
    );
    if (!mounted) return;
    sheet.selectCustomer(c);
  }

  Future<void> _clearSheet(SalesSheetProvider sheet) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清空本单？'),
        content: const Text('将清空所有行和客户选择'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (ok == true) sheet.clearAll();
  }

  Future<void> _printSheet(SalesSheetProvider sheet) async {
    final order = sheet.buildOrder();
    if (order == null) {
      _toast('请先填写至少一行（货号 + 数量）');
      return;
    }

    final printer = context.read<PrinterProvider>();
    if (!printer.isConnected) {
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const PrinterSettingsScreen()),
      );
      if (!context.read<PrinterProvider>().isConnected) return;
    }

    await DatabaseService.instance.saveOrder(order);
    if (!mounted) return;

    _toast('正在打印...');
    final shop = await ShopSettingsService.instance.load();
    final ok = await Printer.instance.printOrder(
      order,
      shopName: shop.name,
      footer: shop.footer,
      logoPath: shop.logoPath,
      address: shop.address,
      phone: shop.phone,
    );
    if (!mounted) return;
    _toast(ok ? '打印完成' : '打印失败');
    if (ok) sheet.clearAll();
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(AppConfig.appName),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: '设置',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const SettingsScreen()),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          if (Printer.instance.isDemoMode) _demoBanner(),
          _customerBar(),
          _tableHeader(),
          Expanded(child: _salesTable()),
          _bottomBar(),
        ],
      ),
    );
  }

  Widget _demoBanner() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      color: const Color(0xFFFFF8E1),
      child: const Text(
        '预览模式：打印将显示小票预览',
        style: TextStyle(fontSize: 12, color: Color(0xFF8D6E63)),
        textAlign: TextAlign.center,
      ),
    );
  }

  Widget _customerBar() {
    return Consumer<SalesSheetProvider>(
      builder: (_, sheet, __) => Material(
        color: Colors.white,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            children: [
              OutlinedButton.icon(
                onPressed: () => _pickCustomer(sheet),
                icon: const Icon(Icons.person_outline, size: 18),
                label: const Text('选择客户'),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  sheet.selectedCustomer == null
                      ? '未选客户'
                      : '客户：${sheet.selectedCustomer!.name}'
                          '${sheet.selectedCustomer!.phone != null ? '  ${sheet.selectedCustomer!.phone}' : ''}',
                  style: TextStyle(
                    fontSize: 14,
                    color: sheet.selectedCustomer == null
                        ? Colors.grey
                        : Colors.black87,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (sheet.selectedCustomer != null)
                IconButton(
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: () => sheet.selectCustomer(null),
                  tooltip: '取消客户',
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tableHeader() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.5),
        border: Border(bottom: BorderSide(color: Colors.grey.shade300)),
      ),
      child: const Row(
        children: [
          _HeaderCell('序号', flex: 1),
          _HeaderCell('货号', flex: 3),
          _HeaderCell('单位', flex: 2),
          _HeaderCell('数量', flex: 2),
          _HeaderCell('单价', flex: 2),
          _HeaderCell('总额', flex: 2),
        ],
      ),
    );
  }

  Widget _salesTable() {
    return Consumer<SalesSheetProvider>(
      builder: (_, sheet, __) => ListView.builder(
        itemCount: sheet.rows.length + 1,
        itemBuilder: (context, index) {
          if (index == sheet.rows.length) {
            return TextButton.icon(
              onPressed: sheet.addRow,
              icon: const Icon(Icons.add),
              label: const Text('增加一行'),
            );
          }
          return _SalesRowLine(
            index: index,
            row: sheet.rows[index],
            onChanged: () => sheet.updateRow(index),
            onCodeDone: () => sheet.lookupProductCode(index),
          );
        },
      ),
    );
  }

  Widget _bottomBar() {
    return Consumer2<SalesSheetProvider, PrinterProvider>(
      builder: (_, sheet, printer, __) => SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          decoration: BoxDecoration(
            color: Colors.white,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.06),
                blurRadius: 6,
                offset: const Offset(0, -2),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Text(
                    '已填 ${sheet.filledRowCount} 行',
                    style: const TextStyle(fontSize: 13),
                  ),
                  const Spacer(),
                  const Text('合计 ', style: TextStyle(fontSize: 14)),
                  Text(
                    '¥${Formatters.money(sheet.totalAmount)}',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: Colors.redAccent,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: sheet.isEmpty
                          ? null
                          : () => _clearSheet(sheet),
                      icon: const Icon(Icons.delete_sweep_outlined),
                      label: const Text('清空'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton.icon(
                      onPressed: sheet.isEmpty
                          ? null
                          : () => _printSheet(sheet),
                      icon: const Icon(Icons.print),
                      label: Text(
                        printer.isConnected ? '打印' : '连接并打印',
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeaderCell extends StatelessWidget {
  const _HeaderCell(this.text, {required this.flex});
  final String text;
  final int flex;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      flex: flex,
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontWeight: FontWeight.bold,
          fontSize: 13,
        ),
      ),
    );
  }
}

class _SalesRowLine extends StatefulWidget {
  const _SalesRowLine({
    required this.index,
    required this.row,
    required this.onChanged,
    required this.onCodeDone,
  });

  final int index;
  final SalesRowData row;
  final VoidCallback onChanged;
  final VoidCallback onCodeDone;

  @override
  State<_SalesRowLine> createState() => _SalesRowLineState();
}

class _SalesRowLineState extends State<_SalesRowLine> {
  late final TextEditingController _codeCtrl;
  late final TextEditingController _unitCtrl;
  late final TextEditingController _qtyCtrl;
  late final TextEditingController _priceCtrl;

  @override
  void initState() {
    super.initState();
    final r = widget.row;
    _codeCtrl = TextEditingController(text: r.productCode);
    _unitCtrl = TextEditingController(text: r.unit);
    _qtyCtrl = TextEditingController(text: r.quantityText);
    _priceCtrl = TextEditingController(text: r.priceText);
  }

  @override
  void didUpdateWidget(covariant _SalesRowLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    final r = widget.row;
    if (r.productCode != _codeCtrl.text) {
      _codeCtrl.text = r.productCode;
    }
    if (r.unit != _unitCtrl.text) _unitCtrl.text = r.unit;
    if (r.quantityText != _qtyCtrl.text) _qtyCtrl.text = r.quantityText;
    if (r.priceText != _priceCtrl.text) _priceCtrl.text = r.priceText;
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    _unitCtrl.dispose();
    _qtyCtrl.dispose();
    _priceCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rowNo = widget.index + 1;
    final row = widget.row;
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: Colors.grey.shade200)),
        color: rowNo.isOdd ? Colors.white : const Color(0xFFFAFAFA),
      ),
      padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            flex: 1,
            child: Center(
              child: Text(
                '$rowNo',
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
            ),
          ),
          Expanded(
            flex: 3,
            child: _cellField(
              controller: _codeCtrl,
              hint: '货号',
              onChanged: (v) {
                row.productCode = v;
                widget.onChanged();
              },
              onSubmitted: (_) => widget.onCodeDone(),
            ),
          ),
          Expanded(
            flex: 2,
            child: _cellField(
              controller: _unitCtrl,
              hint: '单位',
              onChanged: (v) {
                row.unit = v;
                widget.onChanged();
              },
            ),
          ),
          Expanded(
            flex: 2,
            child: _cellField(
              controller: _qtyCtrl,
              hint: '数量',
              keyboard: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (v) {
                row.quantityText = v;
                widget.onChanged();
              },
            ),
          ),
          Expanded(
            flex: 2,
            child: _cellField(
              controller: _priceCtrl,
              hint: '单价',
              keyboard: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (v) {
                row.priceText = v;
                widget.onChanged();
              },
            ),
          ),
          Expanded(
            flex: 2,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                row.subtotal > 0 ? Formatters.money(row.subtotal) : '',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Colors.redAccent,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _cellField({
    required TextEditingController controller,
    required String hint,
    required ValueChanged<String> onChanged,
    TextInputType? keyboard,
    ValueChanged<String>? onSubmitted,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: TextField(
        controller: controller,
        decoration: InputDecoration(
          hintText: hint,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          border: const OutlineInputBorder(),
        ),
        style: const TextStyle(fontSize: 13),
        textAlign: TextAlign.center,
        keyboardType: keyboard,
        inputFormatters: keyboard != null
            ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))]
            : null,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
      ),
    );
  }
}
