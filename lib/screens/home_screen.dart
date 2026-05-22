import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../config/app_colors.dart';
import '../models/product.dart';
import '../providers/printer_provider.dart';
import '../providers/sales_sheet_provider.dart';
import '../services/database_service.dart';
import '../services/printer/printer.dart';
import '../services/printer/receipt_text_renderer.dart';
import '../services/shop_settings_service.dart';
import '../utils/formatters.dart';
import '../widgets/customer_picker_dialog.dart';
import 'printer_settings_screen.dart';
import 'product_list_screen.dart';

/// 首页：销售开单本子（参考截图布局）
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  Future<void> _pickCustomer(BuildContext context, SalesSheetProvider sheet) async {
    final c = await CustomerPickerDialog.show(
      context,
      selected: sheet.selectedCustomer,
    );
    if (context.mounted) sheet.selectCustomer(c);
  }

  Future<void> _pickDate(BuildContext context, SalesSheetProvider sheet) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: sheet.sheetDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked != null) sheet.setSheetDate(picked);
  }

  Future<void> _pickProductForRow(BuildContext context, int index) async {
    final sheet = context.read<SalesSheetProvider>();
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => ProductListScreen(
          onPick: (p) => sheet.applyProductToRow(index, p),
        ),
      ),
    );
  }

  Future<bool> _saveOrder(
    BuildContext context,
    SalesSheetProvider sheet, {
    bool alsoPrint = false,
  }) async {
    final order = sheet.buildOrder();
    if (order == null) {
      _toast(context, '请先填写商品名和数量');
      return false;
    }

    await DatabaseService.instance.saveOrder(order);

    if (!alsoPrint) {
      _toast(context, '已保存');
      return true;
    }

    final printer = context.read<PrinterProvider>();
    if (!printer.isConnected) {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const PrinterSettingsScreen()),
      );
      if (!context.mounted || !context.read<PrinterProvider>().isConnected) {
        return false;
      }
    }

    final shop = await ShopSettingsService.instance.load();
    final ok = await Printer.instance.printOrder(
      order,
      shopName: shop.name,
      footer: shop.footer,
      logoPath: shop.logoPath,
      address: shop.address,
      phone: shop.phone,
    );
    if (context.mounted) {
      _toast(context, ok ? '打印完成' : '打印失败');
    }
    return ok;
  }

  void _shareText(BuildContext context, SalesSheetProvider sheet) {
    final order = sheet.buildOrder();
    if (order == null) {
      _toast(context, '当前无内容可分享');
      return;
    }
    ShopSettingsService.instance.load().then((shop) {
      final text = ReceiptTextRenderer.render(
        order,
        shopName: shop.name,
        footer: shop.footer,
        address: shop.address,
        phone: shop.phone,
      );
      Clipboard.setData(ClipboardData(text: text));
      _toast(context, '小票文本已复制');
    });
  }

  void _toast(BuildContext context, String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<SalesSheetProvider>(
      builder: (context, sheet, _) {
        final dateStr = DateFormat('yyyy-MM-dd').format(sheet.sheetDate);
        final customerLabel = sheet.selectedCustomer?.name ?? '添加客户';

        return Column(
          children: [
            _ToolbarPanel(
              customerLabel: customerLabel,
              dateStr: dateStr,
              total: sheet.totalAmount,
              onAddCustomer: () => _pickCustomer(context, sheet),
              onEditDate: () => _pickDate(context, sheet),
              onPrint: () async {
                final ok = await _saveOrder(context, sheet, alsoPrint: true);
                if (ok && context.mounted) sheet.clearAll(keepUndo: true);
              },
              onSaveAs: () => _toast(context, '另存为：已保存当前单子'),
              onSave: () async {
                final ok = await _saveOrder(context, sheet);
                if (ok && context.mounted) sheet.clearAll(keepUndo: true);
              },
              onShare: () => _shareText(context, sheet),
              onStockIn: () => _toast(context, '入库：请在「我的商品」中维护'),
              onStockOut: () => _toast(context, '出库：请在「我的商品」中维护'),
              onRestore: () {
                if (sheet.canRestore) {
                  sheet.restoreUndo();
                  _toast(context, '已还原');
                } else {
                  _toast(context, '没有可还原的内容');
                }
              },
              onClear: () {
                if (sheet.isEmpty) return;
                sheet.snapshotForUndo();
                sheet.clearAll(keepUndo: true);
                _toast(context, '已清空');
              },
            ),
            _TableHeader(),
            Expanded(
              child: ListView.builder(
                itemCount: sheet.rows.length,
                itemBuilder: (context, i) => _SalesRowLine(
                  index: i,
                  row: sheet.rows[i],
                  onChanged: () => sheet.updateRow(i),
                  onNameDone: () => sheet.lookupProductAtRow(i),
                  onPickProduct: () => _pickProductForRow(context, i),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ToolbarPanel extends StatelessWidget {
  const _ToolbarPanel({
    required this.customerLabel,
    required this.dateStr,
    required this.total,
    required this.onAddCustomer,
    required this.onEditDate,
    required this.onPrint,
    required this.onSaveAs,
    required this.onSave,
    required this.onShare,
    required this.onStockIn,
    required this.onStockOut,
    required this.onRestore,
    required this.onClear,
  });

  final String customerLabel;
  final String dateStr;
  final double total;
  final VoidCallback onAddCustomer;
  final VoidCallback onEditDate;
  final VoidCallback onPrint;
  final VoidCallback onSaveAs;
  final VoidCallback onSave;
  final VoidCallback onShare;
  final VoidCallback onStockIn;
  final VoidCallback onStockOut;
  final VoidCallback onRestore;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.toolbarBlue,
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
      child: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      InkWell(
                        onTap: onAddCustomer,
                        child: Text(
                          customerLabel,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      InkWell(
                        onTap: onEditDate,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '($dateStr)',
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 14,
                              ),
                            ),
                            const SizedBox(width: 4),
                            const Icon(
                              Icons.edit,
                              color: Colors.white70,
                              size: 16,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                _ToolbarBtn(
                  label: '打印',
                  icon: Icons.print,
                  large: true,
                  onTap: onPrint,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _ToolbarBtn(label: '另存为', icon: Icons.save_as, onTap: onSaveAs),
                _ToolbarBtn(label: '保存', icon: Icons.save, onTap: onSave),
                _ToolbarBtn(label: '分享', icon: Icons.share, onTap: onShare),
                _ToolbarBtn(label: '入库', icon: Icons.move_to_inbox, onTap: onStockIn),
                _ToolbarBtn(label: '出库', icon: Icons.outbox, onTap: onStockOut),
                _ToolbarBtn(label: '还原', icon: Icons.restore, onTap: onRestore),
                _ToolbarBtn(label: '清空', icon: Icons.clear_all, onTap: onClear),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '合计 ¥${Formatters.money(total)}',
              textAlign: TextAlign.right,
              style: const TextStyle(color: Colors.white, fontSize: 15),
            ),
          ],
        ),
      ),
    );
  }
}

class _ToolbarBtn extends StatelessWidget {
  const _ToolbarBtn({
    required this.label,
    required this.icon,
    required this.onTap,
    this.large = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool large;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.toolbarButtonBlue,
      borderRadius: BorderRadius.circular(6),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: large ? 20 : 12,
            vertical: large ? 12 : 8,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: Colors.white, size: large ? 22 : 18),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: large ? 16 : 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TableHeader extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.tableHeaderBg,
        border: Border(
          bottom: BorderSide(color: AppColors.tableBorder),
        ),
      ),
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
      child: const Row(
        children: [
          _HCell('', flex: 1),
          _HCell('', flex: 1),
          _HCell('商品名', flex: 4),
          _HCell('单位', flex: 2),
          _HCell('数量', flex: 2),
          _HCell('单价', flex: 2),
        ],
      ),
    );
  }
}

class _HCell extends StatelessWidget {
  const _HCell(this.text, {required this.flex});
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
          fontSize: 14,
          color: Color(0xFF333333),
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
    required this.onNameDone,
    required this.onPickProduct,
  });

  final int index;
  final SalesRowData row;
  final VoidCallback onChanged;
  final VoidCallback onNameDone;
  final VoidCallback onPickProduct;

  @override
  State<_SalesRowLine> createState() => _SalesRowLineState();
}

class _SalesRowLineState extends State<_SalesRowLine> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _unitCtrl;
  late final TextEditingController _qtyCtrl;
  late final TextEditingController _priceCtrl;

  @override
  void initState() {
    super.initState();
    final r = widget.row;
    _nameCtrl = TextEditingController(text: r.productName);
    _unitCtrl = TextEditingController(text: r.unit);
    _qtyCtrl = TextEditingController(text: r.quantityText);
    _priceCtrl = TextEditingController(text: r.priceText);
  }

  @override
  void didUpdateWidget(covariant _SalesRowLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    final r = widget.row;
    if (r.productName != _nameCtrl.text) _nameCtrl.text = r.productName;
    if (r.unit != _unitCtrl.text) _unitCtrl.text = r.unit;
    if (r.quantityText != _qtyCtrl.text) _qtyCtrl.text = r.quantityText;
    if (r.priceText != _priceCtrl.text) _priceCtrl.text = r.priceText;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _unitCtrl.dispose();
    _qtyCtrl.dispose();
    _priceCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final no = widget.index + 1;
    final row = widget.row;

    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: AppColors.tableBorder)),
      ),
      padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 2),
      child: Row(
        children: [
          Expanded(
            flex: 1,
            child: Center(
              child: Text(
                '$no',
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                ),
              ),
            ),
          ),
          Expanded(
            flex: 1,
            child: IconButton(
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
              icon: const Icon(Icons.list_alt, color: AppColors.toolbarBlue),
              onPressed: widget.onPickProduct,
              tooltip: '选商品',
            ),
          ),
          Expanded(
            flex: 4,
            child: _cell(
              _nameCtrl,
              onChanged: (v) {
                row.productName = v;
                widget.onChanged();
              },
              onSubmitted: (_) => widget.onNameDone(),
            ),
          ),
          Expanded(
            flex: 2,
            child: _cell(
              _unitCtrl,
              onChanged: (v) {
                row.unit = v;
                widget.onChanged();
              },
            ),
          ),
          Expanded(
            flex: 2,
            child: _cell(
              _qtyCtrl,
              numeric: true,
              onChanged: (v) {
                row.quantityText = v;
                widget.onChanged();
              },
            ),
          ),
          Expanded(
            flex: 2,
            child: _cell(
              _priceCtrl,
              numeric: true,
              onChanged: (v) {
                row.priceText = v;
                widget.onChanged();
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _cell(
    TextEditingController controller, {
    required ValueChanged<String> onChanged,
    bool numeric = false,
    ValueChanged<String>? onSubmitted,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: TextField(
        controller: controller,
        decoration: const InputDecoration(
          isDense: true,
          filled: true,
          fillColor: Colors.white,
          contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 10),
          border: OutlineInputBorder(
            borderSide: BorderSide(color: AppColors.tableBorder),
          ),
          enabledBorder: OutlineInputBorder(
            borderSide: BorderSide(color: AppColors.tableBorder),
          ),
        ),
        style: const TextStyle(fontSize: 14),
        textAlign: TextAlign.center,
        keyboardType: numeric
            ? const TextInputType.numberWithOptions(decimal: true)
            : TextInputType.text,
        inputFormatters: numeric
            ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))]
            : null,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
      ),
    );
  }
}
