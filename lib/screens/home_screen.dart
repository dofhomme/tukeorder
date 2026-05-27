import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../config/app_colors.dart';
import '../models/order.dart';
import '../models/product.dart';
import '../providers/sales_sheet_provider.dart';
import '../services/auth_service.dart';
import '../services/cloud_settings_sync_service.dart';
import '../services/data_change_notifier.dart';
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
import 'return_package_list_screen.dart';
import '../utils/chinese_date_picker.dart';
import '../utils/formatters.dart';
import '../widgets/customer_picker_dialog.dart';
import '../widgets/order_image_export.dart';
import '../widgets/order_fulfillment_bar.dart';
import '../widgets/product_name_suggest_field.dart';
import '../utils/app_toast.dart';
import '../utils/printer_connect_helper.dart';

/// 首页：销售开单本子（参考截图布局）
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  Future<void> _openReturnPackageList(BuildContext context) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ReturnPackageListScreen()),
    );
  }

  Future<void> _pickCustomer(BuildContext context, SalesSheetProvider sheet) async {
    final c = await CustomerPickerDialog.show(
      context,
      selected: sheet.selectedCustomer,
      allowManage: PermissionService.canManageCustomers,
    );
    if (context.mounted) sheet.selectCustomer(c);
  }

  /// 打印 / 退单打印前必须先选择客户。
  Future<bool> _ensureCustomerSelected(
    BuildContext context,
    SalesSheetProvider sheet,
  ) async {
    final name = sheet.selectedCustomer?.name.trim() ?? '';
    if (name.isNotEmpty) return true;
    if (!context.mounted) return false;
    _toast(context, '请先添加客户名称');
    await _pickCustomer(context, sheet);
    if (!context.mounted) return false;
    final after = sheet.selectedCustomer?.name.trim() ?? '';
    return after.isNotEmpty;
  }

  Future<void> _pickDate(BuildContext context, SalesSheetProvider sheet) async {
    final picked = await showChineseDatePicker(
      context,
      helpText: sheet.isReturnMode ? '选择退单日期' : '选择开单日期',
      initialDate: sheet.sheetDate,
    );
    if (picked != null) sheet.setSheetDate(picked);
  }

  Future<Order> _attachCreator(Order order, SalesSheetProvider sheet) async {
    if (sheet.activeOrderId != null &&
        (sheet.activeCreatedByUserId != null ||
            (sheet.activeCreatedByName?.isNotEmpty ?? false) ||
            (sheet.activeCreatedByPhone?.isNotEmpty ?? false))) {
      return order.copyWith(
        createdByUserId: sheet.activeCreatedByUserId,
        createdByPhone: sheet.activeCreatedByPhone,
        createdByName: sheet.activeCreatedByName,
      );
    }
    final userId = await AuthService.instance.userId;
    final phone = await AuthService.instance.loggedInPhone;
    final name = PermissionService.profile.displayName;
    return order.copyWith(
      createdByUserId: userId,
      createdByPhone: phone,
      createdByName: name.isNotEmpty ? name : phone,
    );
  }

  Future<bool> _confirmSaveAsNew(
    BuildContext context,
    Order order,
  ) async {
    final lines = await StockService.instance.previewAutoStockLines(order);
    final body = StringBuffer('将另存为新订单（新单号）。\n\n');
    if (lines.isEmpty) {
      body.write('当前商品均未启用库存跟踪。');
    } else {
      body.writeln('首次打印后将自动调整库存：');
      for (final l in lines) {
        final action = l.isReturn ? '入库' : '出库';
        body.writeln('· ${l.name}（${l.code}）$action ${l.quantity}');
      }
    }
    if (!context.mounted) return false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('另存为新单'),
        content: SingleChildScrollView(child: Text(body.toString())),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认另存'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<bool> _saveOrder(
    BuildContext context,
    SalesSheetProvider sheet, {
    bool alsoPrint = false,
    bool saveAsNew = false,
  }) async {
    final wasUpdate =
        !saveAsNew && sheet.activeOrderId != null && sheet.activeOrderNo != null;
    if (wasUpdate &&
        !PermissionService.canEditOrder(
          createdByUserId: sheet.activeCreatedByUserId,
        )) {
      if (context.mounted) {
        _toast(context, '您只能修改自己创建的订单');
      }
      return false;
    }

    final raw = await sheet.buildOrder(forceNewOrder: saveAsNew);
    if (raw == null) {
      if (context.mounted) {
        _toast(context, sheet.isReturnMode ? '请先填写退货商品和数量' : '请先填写商品名和数量');
      }
      return false;
    }

    if (saveAsNew) {
      final draft = await _attachCreator(raw, sheet);
      if (!context.mounted) return false;
      if (!await _confirmSaveAsNew(context, draft)) return false;
    }

    final order = await _attachCreator(raw, sheet);

    Future<Order> persistToDb() async {
      final orderId = await DatabaseService.instance.saveOrder(order);
      sheet.bindActiveOrder(orderId, order.orderNo);
      if (!wasUpdate) {
        sheet.activeCreatedByUserId = order.createdByUserId;
        sheet.activeCreatedByPhone = order.createdByPhone;
        sheet.activeCreatedByName = order.createdByName;
      }
      // 通知「查看订单」等所有订阅订单列表的页面立即刷新。
      DataChangeNotifier.instance.orders.bump();
      return order.copyWith(id: orderId);
    }

    if (!alsoPrint) {
      final saved = await persistToDb();
      final cloud = await TeamService.instance.uploadOrder(saved);
      if (context.mounted) {
        final action = wasUpdate ? '已更新' : (saveAsNew ? '已另存' : '已保存');
        _toast(
          context,
          cloud.ok
              ? '$action（${saved.orderNo}）'
              : '$action到本机（${saved.orderNo}）；云端：${cloud.error ?? "上传失败"}',
        );
      }
      return true;
    }

    await PrintOptionsService.instance.load();
    final opts = PrintOptionsService.instance.current;

    if (!context.mounted) return false;
    if (!await ensurePrinterConnectedBeforePrint(context)) {
      return false;
    }

    final shop = await ShopSettingsService.instance.load();

    // 关键修复：原逻辑允许「打印但不保存」，会出现「小票出了但订单历史
    // / 云端 / 库存全部丢失」的严重业务漏洞。改为：除非用户显式关闭
    // 「打印后自动保存」，否则**先保存再打印**，确保即使打印中途故障也有
    // 落地数据；用户显式关闭时则强提示后再打印。
    var toPrint = order;
    if (opts.autoSaveOrderAfterPrint) {
      toPrint = await persistToDb();
      final cloud = await TeamService.instance.uploadOrder(toPrint);
      if (context.mounted && !cloud.ok) {
        final verb = wasUpdate ? '已更新到本机' : '已保存到本机';
        _toast(context, '$verb；云端：${cloud.error ?? "上传失败"}');
      }
    }

    // 抬头/足部/模版类型以「打印模版设置」为准；店铺仅提供 Logo、地址、电话
    final ok = await Printer.instance.printOrder(
      toPrint,
      logoPath: shop.logoPath,
      address: shop.address,
      phone: shop.phone,
    );
    if (ok && context.mounted) {
      await _maybeAutoStockOnFirstPrint(context, toPrint);
    }
    if (context.mounted) {
      final suffix = opts.autoSaveOrderAfterPrint ? '' : '（未保存到订单）';
      _toast(
        context,
        ok
            ? '${order.isReturn ? "退单打印完成" : "打印完成"}$suffix'
            : '打印失败',
      );
    }
    return ok;
  }

  Future<void> _exportImage(BuildContext context, SalesSheetProvider sheet) async {
    final order = await sheet.buildOrder();
    if (!context.mounted) return;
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
    AppToast.info(context, msg);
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

  /// 仅在该单号首次打印（或退单首次打印）时自动调整库存；再次/重新打印不处理。
  Future<void> _maybeAutoStockOnFirstPrint(
    BuildContext context,
    Order order,
  ) async {
    await AdvancedSettingsService.instance.load();
    if (!AdvancedSettingsService.instance.current.autoStockOutOnSave) {
      return;
    }
    if (await StockService.instance.hasAutoStockForOrderNo(order.orderNo)) {
      return;
    }
    final res = await StockService.instance.applyStockForOrder(order);
    if (res.adjusted > 0) {
      CloudSettingsSyncService.instance.pushCatalogInBackground();
    }
    if (!context.mounted || !res.hasWarnings) return;
    final tip = res.warnings.length == 1
        ? res.warnings.first
        : '${res.warnings.first} 等 ${res.warnings.length} 项';
    _toast(context, '库存提示：$tip');
  }

  Future<void> _startReturnPrint(
    BuildContext context,
    SalesSheetProvider sheet,
  ) async {
    // 第一次点「退单打印」：仅选退单日期并进入退单模式，不打印。
    if (!sheet.isReturnMode) {
      final picked = await showChineseDatePicker(
        context,
        helpText: '选择退单日期',
        initialDate: sheet.returnForDate ?? sheet.sheetDate,
      );
      if (picked == null || !context.mounted) return;
      await sheet.startReturnMode(picked);
      if (context.mounted) {
        _toast(
          context,
          '已选择退单日期，请填写商品后再次点击「退单打印」',
        );
      }
      return;
    }

    if (!await _ensureCustomerSelected(context, sheet)) return;
    if (sheet.isEmpty) {
      if (context.mounted) {
        _toast(context, '请先填写退货商品');
      }
      return;
    }
    if (!context.mounted) return;
    await _saveOrder(context, sheet, alsoPrint: true);
  }

  Future<void> _startNormalPrint(
    BuildContext context,
    SalesSheetProvider sheet,
  ) async {
    if (!await _ensureCustomerSelected(context, sheet)) return;
    if (!context.mounted) return;
    await _saveOrder(context, sheet, alsoPrint: true);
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
              isReturnMode: sheet.isReturnMode,
              returnDateLabel: sheet.returnForDate != null
                  ? Formatters.date(sheet.returnForDate!)
                  : null,
              onAddCustomer: () => _pickCustomer(context, sheet),
              onEditDate: () => _pickDate(context, sheet),
              onPrint: () => _startNormalPrint(context, sheet),
              onReturnPrint: () => _startReturnPrint(context, sheet),
              onReturnPackage: () => _openReturnPackageList(context),
              onExitReturn: () {
                sheet.exitReturnMode();
                _toast(context, '已退出退单模式');
              },
              onSaveAs: () async {
                // 与打印同一套校验：先确认客户已选，再走 _saveOrder
                // （buildOrder 会校验商品/数量；空时弹"请先填写商品和数量"）。
                if (!await _ensureCustomerSelected(context, sheet)) return;
                if (!context.mounted) return;
                await _saveOrder(context, sheet, saveAsNew: true);
              },
              onSave: () async {
                if (!await _ensureCustomerSelected(context, sheet)) return;
                if (!context.mounted) return;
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
                  isReturnMode: sheet.isReturnMode,
                  onChanged: () => sheet.updateRow(i),
                  onSelectProduct: (p) async {
                    await sheet.applyProductToRow(i, p);
                  },
                  onLookupProduct: () async {
                    await sheet.lookupProductAtRow(i);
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
    required this.isReturnMode,
    this.returnDateLabel,
    required this.onAddCustomer,
    required this.onEditDate,
    required this.onPrint,
    required this.onReturnPrint,
    required this.onReturnPackage,
    this.onExitReturn,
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
  final bool isReturnMode;
  final String? returnDateLabel;
  final VoidCallback onAddCustomer;
  final VoidCallback onEditDate;
  final VoidCallback onPrint;
  final VoidCallback onReturnPrint;
  /// 「退包登记」：代理代发退回本档口的包裹登记
  final VoidCallback onReturnPackage;
  final VoidCallback? onExitReturn;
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
      decoration: const BoxDecoration(
        color: AppColors.toolbarBlue,
        boxShadow: [
          BoxShadow(
            color: Color(0x22000000),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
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
                        borderRadius: BorderRadius.circular(4),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Text(
                            customerLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      InkWell(
                        onTap: onEditDate,
                        borderRadius: BorderRadius.circular(4),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                dateStr,
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 13,
                                ),
                              ),
                              const SizedBox(width: 4),
                              const Icon(
                                Icons.calendar_today,
                                color: Colors.white54,
                                size: 14,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                _ToolbarTotalBadge(total: total, isReturnMode: isReturnMode),
              ],
            ),
            if (isReturnMode) ...[
              const SizedBox(height: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.orange.shade800.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.orange.shade200, width: 0.6),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        returnDateLabel != null
                            ? '退单模式 · 退单日期 $returnDateLabel'
                            : '退单模式 · 数量为负',
                        style:
                            const TextStyle(color: Colors.white, fontSize: 12),
                      ),
                    ),
                    if (onExitReturn != null)
                      TextButton(
                        onPressed: onExitReturn,
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: const Text('退出退单', style: TextStyle(fontSize: 12)),
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _ToolbarPrimaryBtn(
                    label: '打印',
                    icon: Icons.print,
                    onTap: onPrint,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _ToolbarPrimaryBtn(
                    label: '退单打印',
                    icon: Icons.assignment_return,
                    highlight: isReturnMode,
                    onTap: onReturnPrint,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            // 退包登记：代理代发退回本档口的包裹登记入口（与「退单打印」相关，独立路由）
            SizedBox(
              width: double.infinity,
              child: _ToolbarReturnPackageBtn(onTap: onReturnPackage),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  _ToolbarToolBtn(
                    label: '保存',
                    icon: Icons.save_outlined,
                    onTap: onSave,
                  ),
                  _ToolbarToolBtn(
                    label: '另存',
                    icon: Icons.save_as_outlined,
                    onTap: onSaveAs,
                  ),
                  _ToolbarToolBtn(
                    label: '入库',
                    icon: Icons.move_to_inbox_outlined,
                    onTap: onStockIn,
                  ),
                  _ToolbarToolBtn(
                    label: '出库',
                    icon: Icons.outbox_outlined,
                    onTap: onStockOut,
                  ),
                  _ToolbarToolBtn(
                    label: '恢复',
                    icon: Icons.restore,
                    onTap: onRestore,
                  ),
                  _ToolbarToolBtn(
                    label: '清空',
                    icon: Icons.clear_all,
                    onTap: onClear,
                  ),
                  const SizedBox(width: 2),
                  _ToolbarShareBtn(onTap: onExportImage),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 右侧大号合计
class _ToolbarTotalBadge extends StatelessWidget {
  const _ToolbarTotalBadge({
    required this.total,
    required this.isReturnMode,
  });

  final double total;
  final bool isReturnMode;

  @override
  Widget build(BuildContext context) {
    final amountColor = isReturnMode || total < 0
        ? const Color(0xFFFFAB40)
        : const Color(0xFFFFEB3B);

    return Container(
      constraints: const BoxConstraints(minWidth: 120),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            isReturnMode ? '退单合计' : '合计',
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text(
              '¥${Formatters.money(total)}',
              style: TextStyle(
                color: amountColor,
                fontSize: 32,
                fontWeight: FontWeight.w800,
                height: 1.05,
                letterSpacing: -0.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 主操作：打印 / 退单打印
class _ToolbarPrimaryBtn extends StatelessWidget {
  const _ToolbarPrimaryBtn({
    required this.label,
    required this.icon,
    required this.onTap,
    this.highlight = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: highlight ? Colors.orange.shade700 : Colors.white,
      borderRadius: BorderRadius.circular(10),
      elevation: highlight ? 0 : 1,
      shadowColor: Colors.black26,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 20,
                color: highlight ? Colors.white : AppColors.toolbarBlue,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: highlight ? Colors.white : AppColors.toolbarBlue,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 退包登记按钮：与「打印 / 退单打印」同色系但偏绿，提示是退回包裹的登记入口。
class _ToolbarReturnPackageBtn extends StatelessWidget {
  const _ToolbarReturnPackageBtn({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF2E7D32),
      borderRadius: BorderRadius.circular(10),
      elevation: 1,
      shadowColor: Colors.black26,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: const Padding(
          padding: EdgeInsets.symmetric(vertical: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.inventory_outlined, size: 18, color: Colors.white),
              SizedBox(width: 6),
              Text(
                '退包登记',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              SizedBox(width: 6),
              Text(
                '（代理代发退回包裹）',
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 次要工具：图标 + 短标签
class _ToolbarToolBtn extends StatelessWidget {
  const _ToolbarToolBtn({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: Colors.white, size: 22),
                const SizedBox(height: 3),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 分享（原导出图片），仅图标
class _ToolbarShareBtn extends StatelessWidget {
  const _ToolbarShareBtn({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '分享图片',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: const SizedBox(
            width: 44,
            height: 44,
            child: Icon(Icons.share_outlined, color: Colors.white, size: 24),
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
    required this.isReturnMode,
    required this.onChanged,
    required this.onSelectProduct,
    required this.onLookupProduct,
  });

  final int index;
  final SalesRowData row;
  final bool isReturnMode;
  final VoidCallback onChanged;
  final Future<void> Function(Product) onSelectProduct;
  final Future<void> Function() onLookupProduct;

  @override
  State<_SalesRowLine> createState() => _SalesRowLineState();
}

class _SalesRowLineState extends State<_SalesRowLine> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _unitCtrl;
  late final TextEditingController _qtyCtrl;
  late final TextEditingController _priceCtrl;
  late final FocusNode _qtyFocusNode;

  @override
  void initState() {
    super.initState();
    final r = widget.row;
    _nameCtrl = TextEditingController(text: r.productName);
    _unitCtrl = TextEditingController(text: r.unit);
    _qtyCtrl = TextEditingController(text: r.quantityText);
    _priceCtrl = TextEditingController(text: r.priceText);
    _qtyFocusNode = FocusNode();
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
    _qtyFocusNode.dispose();
    super.dispose();
  }

  void _syncControllersFromRow() {
    final r = widget.row;
    if (r.productName != _nameCtrl.text) _nameCtrl.text = r.productName;
    if (r.unit != _unitCtrl.text) _unitCtrl.text = r.unit;
    if (r.quantityText != _qtyCtrl.text) _qtyCtrl.text = r.quantityText;
    if (r.priceText != _priceCtrl.text) _priceCtrl.text = r.priceText;
  }

  void _focusQuantityField() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _qtyFocusNode.requestFocus();
      final text = _qtyCtrl.text;
      _qtyCtrl.selection = TextSelection(
        baseOffset: 0,
        extentOffset: text.length,
      );
    });
  }

  Future<void> _onProductPicked(Product p) async {
    await widget.onSelectProduct(p);
    if (!mounted) return;
    _syncControllersFromRow();
    _focusQuantityField();
  }

  Future<void> _onLookupDone() async {
    await widget.onLookupProduct();
    if (!mounted) return;
    _syncControllersFromRow();
    if (widget.row.productName.trim().isNotEmpty) {
      _focusQuantityField();
    }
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
              onProductSelected: (p) => unawaited(_onProductPicked(p)),
              onFocusLost: () => unawaited(_onLookupDone()),
              onSubmitted: () => unawaited(_onLookupDone()),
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
              focusNode: _qtyFocusNode,
              numeric: true,
              allowNegative: widget.isReturnMode,
              onChanged: (v) {
                final next = widget.isReturnMode
                    ? SalesRowData.normalizeReturnQtyText(v)
                    : v;
                if (next != v) {
                  _qtyCtrl.value = TextEditingValue(
                    text: next,
                    selection: TextSelection.collapsed(offset: next.length),
                  );
                }
                row.quantityText = next;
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
    final text = (q != null && p != null && q != 0)
        ? Formatters.money(row.subtotal)
        : '';

    return Center(
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: text.isEmpty
              ? Colors.transparent
              : (row.subtotal < 0
                  ? Colors.deepOrange
                  : const Color(0xFFE53935)),
        ),
      ),
    );
  }

  Widget _cell(
    TextEditingController controller, {
    required ValueChanged<String> onChanged,
    bool numeric = false,
    bool allowNegative = false,
    FocusNode? focusNode,
    ValueChanged<String>? onSubmitted,
  }) {
    return TextField(
      controller: controller,
      focusNode: focusNode,
      expands: true,
      maxLines: null,
      decoration: _notebookInputDecoration,
      style: const TextStyle(fontSize: 14, color: Color(0xFF333333)),
      textAlign: TextAlign.center,
      textAlignVertical: TextAlignVertical.center,
      keyboardType: numeric
          ? const TextInputType.numberWithOptions(decimal: true, signed: true)
          : TextInputType.text,
      inputFormatters: numeric
          ? [
              FilteringTextInputFormatter.allow(
                RegExp(allowNegative ? r'-?[0-9.]*' : r'[0-9.]*'),
              ),
            ]
          : null,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
    );
  }
}
