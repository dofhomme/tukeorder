import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../config/app_colors.dart';
import '../models/order.dart';
import '../models/product.dart';
import '../providers/printer_provider.dart';
import '../providers/sales_sheet_provider.dart';
import '../services/auth_service.dart';
import '../services/database_service.dart';
import '../services/print_options_service.dart';
import '../services/printer/printer.dart';
import '../services/permission_service.dart';
import '../services/advanced_settings_service.dart';
import '../services/shop_settings_service.dart';
import '../services/sales_sheet_column_service.dart';
import '../services/stock_service.dart';
import '../services/team_service.dart';
import '../widgets/stock_adjust_dialog.dart';
import '../utils/formatters.dart';
import '../widgets/customer_picker_dialog.dart';
import '../widgets/order_image_export.dart';
import '../widgets/order_fulfillment_bar.dart';
import '../widgets/product_name_suggest_field.dart';
import 'printer_device_screen.dart';

/// 首页：销售开单本子（参考截图布局）
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  Future<void> _pickCustomer(BuildContext context, SalesSheetProvider sheet) async {
    final c = await CustomerPickerDialog.show(
      context,
      selected: sheet.selectedCustomer,
      allowManage: PermissionService.profile.isOwner,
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

  Future<Order> _attachCreator(Order order) async {
    final userId = await AuthService.instance.userId;
    final phone = await AuthService.instance.loggedInPhone;
    final name = PermissionService.profile.displayName;
    return order.copyWith(
      createdByUserId: userId,
      createdByPhone: phone,
      createdByName: name.isNotEmpty ? name : phone,
    );
  }

  Future<bool> _saveOrder(
    BuildContext context,
    SalesSheetProvider sheet, {
    bool alsoPrint = false,
  }) async {
    final raw = await sheet.buildOrder();
    if (raw == null) {
      if (context.mounted) {
        _toast(context, '请先填写商品名和数量');
      }
      return false;
    }

    final order = await _attachCreator(raw);
    if (!alsoPrint) {
      await DatabaseService.instance.saveOrder(order);
      await _maybeAutoStockOut(context, order);
      final cloud = await TeamService.instance.uploadOrder(order);
      if (context.mounted) {
        _toast(
          context,
          cloud.ok
              ? '已保存'
              : '已保存到本机；云端：${cloud.error ?? "上传失败"}',
        );
      }
      return true;
    }

    await PrintOptionsService.instance.load();
    final opts = PrintOptionsService.instance.current;

    if (!context.mounted) return false;
    final printer = context.read<PrinterProvider>();
    if (!printer.isConnected) {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const PrinterDeviceScreen()),
      );
      if (!context.mounted || !context.read<PrinterProvider>().isConnected) {
        return false;
      }
    }

    final shop = await ShopSettingsService.instance.load();
    // 抬头/足部/模版类型以「打印模版设置」为准；店铺仅提供 Logo、地址、电话
    final ok = await Printer.instance.printOrder(
      order,
      logoPath: shop.logoPath,
      address: shop.address,
      phone: shop.phone,
    );
    if (ok && opts.autoSaveOrderAfterPrint) {
      await DatabaseService.instance.saveOrder(order);
      await _maybeAutoStockOut(context, order);
      final cloud = await TeamService.instance.uploadOrder(order);
      if (context.mounted && !cloud.ok) {
        _toast(context, '已保存到本机；云端：${cloud.error ?? "上传失败"}');
      }
    }
    if (context.mounted) {
      _toast(context, ok ? '打印完成' : '打印失败');
    }
    return ok;
  }

  Future<void> _exportImage(BuildContext context, SalesSheetProvider sheet) async {
    final order = await sheet.buildOrder();
    if (order == null) {
      _toast(context, '当前无内容可导出');
      return;
    }
    await OrderImageExportDialog.show(
      context,
      order: order,
      sheetDate: sheet.sheetDate,
    );
  }

  void _toast(BuildContext context, String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  String? _firstProductKeyword(SalesSheetProvider sheet) {
    for (final r in sheet.rows) {
      final name = r.productName.trim();
      if (name.isNotEmpty) return name;
    }
    return null;
  }

  Future<void> _stockAdjust(
    BuildContext context,
    SalesSheetProvider sheet, {
    required bool stockIn,
  }) async {
    final ok = await StockAdjustDialog.show(
      context,
      stockIn: stockIn,
      initialKeyword: _firstProductKeyword(sheet),
    );
    if (ok && context.mounted) {
      _toast(context, stockIn ? '入库成功' : '出库成功');
    }
  }

  Future<void> _maybeAutoStockOut(BuildContext context, Order order) async {
    await AdvancedSettingsService.instance.load();
    if (!AdvancedSettingsService.instance.current.autoStockOutOnSave) {
      return;
    }
    final res = await StockService.instance.stockOutForOrder(order);
    if (!context.mounted || !res.hasWarnings) return;
    final tip = res.warnings.length == 1
        ? res.warnings.first
        : '${res.warnings.first} 等 ${res.warnings.length} 项';
    _toast(context, '库存提示：$tip');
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
                await _saveOrder(context, sheet, alsoPrint: true);
              },
              onSaveAs: () async {
                final ok = await _saveOrder(context, sheet);
                if (ok && context.mounted) {
                  _toast(context, '已另存为订单');
                }
              },
              onSave: () async {
                await _saveOrder(context, sheet);
              },
              onExportImage: () => _exportImage(context, sheet),
              onStockIn: () => _stockAdjust(context, sheet, stockIn: true),
              onStockOut: () => _stockAdjust(context, sheet, stockIn: false),
              onRestore: () {
                if (sheet.canRestore) {
                  sheet.restoreUndo();
                  _toast(context, '已恢复');
                } else {
                  _toast(context, '没有可恢复的内容');
                }
              },
              onClear: () {
                final hasCustomer = sheet.selectedCustomer != null;
                if (sheet.isEmpty && !hasCustomer) {
                  _toast(context, '当前无内容');
                  return;
                }
                sheet.snapshotForUndo();
                sheet.clearAll(keepUndo: true);
                _toast(context, '已清空');
              },
            ),
            const OrderFulfillmentBar(),
            _TableHeader(),
            const Expanded(child: _AdaptiveSalesTable()),
          ],
        );
      },
    );
  }
}

class _AdaptiveSalesTable extends StatefulWidget {
  const _AdaptiveSalesTable();

  /// 单行大约高度（与 [_SalesRowLine] 布局一致）。
  static const rowHeight = 44.0;

  @override
  State<_AdaptiveSalesTable> createState() => _AdaptiveSalesTableState();
}

class _AdaptiveSalesTableState extends State<_AdaptiveSalesTable> {
  final ScrollController _scrollController = ScrollController();
  double? _lastViewportHeight;
  bool _appending = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _syncRowsForHeight(double height) {
    if (height <= 0) return;
    if (_lastViewportHeight != null &&
        (height - _lastViewportHeight!).abs() < 1) {
      return;
    }
    _lastViewportHeight = height;

    // 多留 1 行，保证始终可滚动以便无限追加。
    final minRows =
        (height / _AdaptiveSalesTable.rowHeight).ceil().clamp(1, 9999) + 1;
    if (!mounted) return;
    // 不能在 build 阶段直接 notifyListeners，延后到本帧结束
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<SalesSheetProvider>().ensureMinRows(minRows);
    });
  }

  void _onScroll() {
    if (!_scrollController.hasClients || _appending) return;
    final pos = _scrollController.position;
    if (pos.pixels < pos.maxScrollExtent - _AdaptiveSalesTable.rowHeight * 2) {
      return;
    }
    _appending = true;
    context.read<SalesSheetProvider>().appendRows();
    _appending = false;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        _syncRowsForHeight(constraints.maxHeight);

        final sheet = context.watch<SalesSheetProvider>();

        return NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            if (notification is ScrollStartNotification) {
              ProductNameSuggestField.dismissAll();
            }
            if (notification is ScrollUpdateNotification ||
                notification is ScrollEndNotification) {
              _onScroll();
            }
            return false;
          },
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () {
              FocusManager.instance.primaryFocus?.unfocus();
              ProductNameSuggestField.dismissAll();
            },
            child: ListView.builder(
              controller: _scrollController,
              padding: EdgeInsets.zero,
              physics: const AlwaysScrollableScrollPhysics(),
              itemCount: sheet.rows.length,
              itemBuilder: (context, i) => SizedBox(
                height: _AdaptiveSalesTable.rowHeight,
                child: _SalesRowLine(
                  key: ObjectKey(sheet.rows[i]),
                  index: i,
                  row: sheet.rows[i],
                  onChanged: () => sheet.updateRow(i),
                  onSelectProduct: (p) async {
                    await sheet.applyProductToRow(i, p);
                  },
                ),
              ),
            ),
          ),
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
    required this.onExportImage,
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
  final VoidCallback onExportImage;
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
                _ToolbarBtn(label: '导出图片', icon: Icons.image, onTap: onExportImage),
                _ToolbarBtn(label: '入库', icon: Icons.move_to_inbox, onTap: onStockIn),
                _ToolbarBtn(label: '出库', icon: Icons.outbox, onTap: onStockOut),
                _ToolbarBtn(label: '恢复', icon: Icons.restore, onTap: onRestore),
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

class _TableHeader extends StatefulWidget {
  @override
  State<_TableHeader> createState() => _TableHeaderState();
}

class _TableHeaderState extends State<_TableHeader> {
  SalesSheetColumnLabels _labels = SalesSheetColumnLabels.defaults;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final labels = await SalesSheetColumnService.instance.load();
    if (mounted) setState(() => _labels = labels);
  }

  Future<void> _update(SalesSheetColumnLabels next) async {
    await SalesSheetColumnService.instance.save(next);
    if (mounted) setState(() => _labels = next);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.tableHeaderBg,
        border: Border(
          bottom: BorderSide(color: AppColors.tableBorder),
        ),
      ),
      height: _AdaptiveSalesTable.rowHeight,
      child: Row(
        children: [
          const _HCell('', flex: 1),
          const _ColDivider(),
          _EditableHeaderCell(
            text: _labels.productName,
            flex: 5,
            onCommit: (v) => _update(
              _labels.copyWith(
                productName: v.trim().isEmpty ? '商品名' : v.trim(),
              ),
            ),
          ),
          const _ColDivider(),
          _EditableHeaderCell(
            text: _labels.unit,
            flex: 2,
            onCommit: (v) => _update(
              _labels.copyWith(unit: v.trim().isEmpty ? '单位' : v.trim()),
            ),
          ),
          const _ColDivider(),
          _EditableHeaderCell(
            text: _labels.quantity,
            flex: 2,
            onCommit: (v) => _update(
              _labels.copyWith(
                quantity: v.trim().isEmpty ? '数量' : v.trim(),
              ),
            ),
          ),
          const _ColDivider(),
          _EditableHeaderCell(
            text: _labels.price,
            flex: 2,
            onCommit: (v) => _update(
              _labels.copyWith(price: v.trim().isEmpty ? '单价' : v.trim()),
            ),
          ),
          const _ColDivider(),
          _EditableHeaderCell(
            text: _labels.total,
            flex: 2,
            onCommit: (v) => _update(
              _labels.copyWith(total: v.trim().isEmpty ? '总价' : v.trim()),
            ),
          ),
        ],
      ),
    );
  }
}

class _ColDivider extends StatelessWidget {
  const _ColDivider();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      color: AppColors.tableBorder,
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
      child: Center(
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 14,
            color: Color(0xFF333333),
          ),
        ),
      ),
    );
  }
}

/// 表头列名：点击编辑，失焦自动保存。
class _EditableHeaderCell extends StatefulWidget {
  const _EditableHeaderCell({
    required this.text,
    required this.flex,
    required this.onCommit,
  });

  final String text;
  final int flex;
  final ValueChanged<String> onCommit;

  @override
  State<_EditableHeaderCell> createState() => _EditableHeaderCellState();
}

class _EditableHeaderCellState extends State<_EditableHeaderCell> {
  final FocusNode _focusNode = FocusNode();
  late TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.text);
    _focusNode.addListener(_onFocusChanged);
  }

  @override
  void didUpdateWidget(covariant _EditableHeaderCell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_focusNode.hasFocus && widget.text != _ctrl.text) {
      _ctrl.text = widget.text;
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChanged);
    _focusNode.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (!_focusNode.hasFocus) {
      widget.onCommit(_ctrl.text);
    }
    setState(() {});
  }

  void _startEdit() {
    _focusNode.requestFocus();
    _ctrl.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _ctrl.text.length,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_focusNode.hasFocus) {
      return Expanded(
        flex: widget.flex,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _startEdit,
          child: Center(
            child: Text(
              widget.text,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 14,
                color: Color(0xFF333333),
              ),
            ),
          ),
        ),
      );
    }

    return Expanded(
      flex: widget.flex,
      child: TextField(
        controller: _ctrl,
        focusNode: _focusNode,
        autofocus: true,
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontWeight: FontWeight.bold,
          fontSize: 14,
          color: Color(0xFF333333),
        ),
        decoration: const InputDecoration(
          isDense: true,
          filled: false,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          contentPadding: EdgeInsets.symmetric(horizontal: 4),
        ),
        onSubmitted: widget.onCommit,
      ),
    );
  }
}

const _notebookInputDecoration = InputDecoration(
  isDense: true,
  filled: false,
  border: InputBorder.none,
  enabledBorder: InputBorder.none,
  focusedBorder: InputBorder.none,
  disabledBorder: InputBorder.none,
  contentPadding: EdgeInsets.symmetric(horizontal: 6),
);

class _SalesRowLine extends StatefulWidget {
  const _SalesRowLine({
    super.key,
    required this.index,
    required this.row,
    required this.onChanged,
    required this.onSelectProduct,
  });

  final int index;
  final SalesRowData row;
  final VoidCallback onChanged;
  final ValueChanged<Product> onSelectProduct;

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
      height: double.infinity,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: AppColors.tableBorder)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            flex: 1,
            child: Center(
              child: Text(
                '$no',
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                  color: Color(0xFF333333),
                ),
              ),
            ),
          ),
          const _ColDivider(),
          Expanded(
            flex: 5,
            child: ProductNameSuggestField(
              controller: _nameCtrl,
              notebookStyle: true,
              onChanged: (v) {
                row.productName = v;
                row.productCode = v.trim();
                widget.onChanged();
              },
              onProductSelected: widget.onSelectProduct,
            ),
          ),
          const _ColDivider(),
          Expanded(
            flex: 2,
            child: _cell(_unitCtrl, onChanged: (v) {
              row.unit = v;
              widget.onChanged();
            }),
          ),
          const _ColDivider(),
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
          const _ColDivider(),
          Expanded(
            flex: 2,
            child: _cell(
              _priceCtrl,
              numeric: true,
              onChanged: (v) {
                row.priceText = v;
                widget.onChanged();
              },
              onSubmitted: (_) => row.persistUserPrice(),
            ),
          ),
          const _ColDivider(),
          Expanded(flex: 2, child: _totalCell(row)),
        ],
      ),
    );
  }

  Widget _totalCell(SalesRowData row) {
    final q = row.quantity;
    final p = row.price;
    final text = (q != null && p != null && q > 0)
        ? Formatters.money(row.subtotal)
        : '';

    return Center(
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: text.isEmpty ? Colors.transparent : const Color(0xFFE53935),
        ),
      ),
    );
  }

  Widget _cell(
    TextEditingController controller, {
    required ValueChanged<String> onChanged,
    bool numeric = false,
    ValueChanged<String>? onSubmitted,
  }) {
    return TextField(
      controller: controller,
      expands: true,
      maxLines: null,
      decoration: _notebookInputDecoration,
      style: const TextStyle(fontSize: 14, color: Color(0xFF333333)),
      textAlign: TextAlign.center,
      textAlignVertical: TextAlignVertical.center,
      keyboardType: numeric
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
      inputFormatters: numeric
          ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))]
          : null,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
    );
  }
}
