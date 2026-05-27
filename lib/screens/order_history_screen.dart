import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/app_colors.dart';
import '../models/order.dart';
import '../providers/main_shell_provider.dart';
import '../providers/sales_sheet_provider.dart';
import '../services/auth_service.dart';
import '../services/cloud_sync_queue_service.dart';
import '../services/data_change_notifier.dart';
import '../services/database_service.dart';
import '../services/printer/printer.dart';
import '../services/shop_settings_service.dart';
import '../services/permission_service.dart';
import '../services/team_service.dart';
import '../utils/chinese_date_picker.dart';
import '../utils/db_load_helper.dart';
import '../utils/formatters.dart';
import '../widgets/order_fulfillment_editor.dart';
import '../utils/app_toast.dart';
import '../utils/printer_connect_helper.dart';

/// 按日汇总
class _DayGroup {
  _DayGroup({required this.date, required this.orders});

  final DateTime date;
  final List<Order> orders;

  int get count => orders.length;

  double get totalAmount =>
      orders.fold(0.0, (sum, o) => sum + o.totalAmount);
}

enum _PaidFilter { all, paid, unpaid }

enum _ShipFilter { all, shipped, unshipped }

enum _DatePreset { all, today, week, month }

/// 全部订单：按日期汇总列表（参考截图布局）
class OrderHistoryScreen extends StatefulWidget {
  const OrderHistoryScreen({super.key});

  @override
  State<OrderHistoryScreen> createState() => _OrderHistoryScreenState();
}

class _OrderHistoryScreenState extends State<OrderHistoryScreen> {
  static const _rowBg = Color(0xFFE8F4FC);

  final _searchCtrl = TextEditingController();

  List<_DayGroup> _groups = [];
  bool _loading = true;
  String? _loadError;
  final Set<String> _expandedDays = {};

  late DateTime _rangeFrom;
  late DateTime _rangeTo;
  _PaidFilter _paidFilter = _PaidFilter.all;
  _ShipFilter _shipFilter = _ShipFilter.all;
  _DatePreset _datePreset = _DatePreset.all;

  Timer? _reloadDebounce;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _rangeTo = DateTime(now.year, now.month, now.day);
    _rangeFrom = _rangeTo.subtract(const Duration(days: 182));
    _loadWithCloudSync();
    // 任意路径写订单（保存、编辑、履约、回收站操作、云端 pull 完成等）
    // 都会触发 DataChangeNotifier.orders.bump()，此处订阅后自动刷新列表。
    DataChangeNotifier.instance.orders.addListener(_onOrdersChanged);
  }

  @override
  void dispose() {
    DataChangeNotifier.instance.orders.removeListener(_onOrdersChanged);
    _reloadDebounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  /// 监听器：连发的写操作做 300ms 节流，避免短时间内多次重查 DB。
  void _onOrdersChanged() {
    if (!mounted) return;
    _reloadDebounce?.cancel();
    _reloadDebounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      _load();
    });
  }

  DateTime _endOfDay(DateTime d) =>
      DateTime(d.year, d.month, d.day, 23, 59, 59, 999);

  (DateTime from, DateTime to) _effectiveRange() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    switch (_datePreset) {
      case _DatePreset.today:
        return (today, _endOfDay(today));
      case _DatePreset.week:
        return (today.subtract(const Duration(days: 6)), _endOfDay(today));
      case _DatePreset.month:
        return (today.subtract(const Duration(days: 29)), _endOfDay(today));
      case _DatePreset.all:
        return (
          DateTime(_rangeFrom.year, _rangeFrom.month, _rangeFrom.day),
          _endOfDay(_rangeTo),
        );
    }
  }

  /// 先从云端拉订单再读本地：保证电脑/手机打开「查看订单」看到的是同一份数据。
  Future<void> _loadWithCloudSync() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _loadError = null;
    });
    if (await AuthService.instance.isLoggedIn) {
      try {
        await CloudSyncQueueService.instance.flushPendingOrders();
        final pull = await TeamService.instance.pullOrdersToLocal();
        if (!pull.ok && pull.error != null && mounted) {
          setState(() => _loadError = '云端同步：${pull.error}');
        }
      } catch (e) {
        if (mounted) {
          setState(() => _loadError = '云端同步失败，已显示本地缓存');
        }
      }
    }
    await _load(showLoading: false);
  }

  Future<void> _load({bool showLoading = true}) async {
    if (!mounted) return;
    if (showLoading) {
      setState(() {
        _loading = true;
        _loadError = null;
      });
    }

    final range = _effectiveRange();
    final keyword = _searchCtrl.text.trim();

    final result = await runDbLoad(
      () => DatabaseService.instance.queryOrders(
        from: range.$1,
        to: range.$2,
        isPaid: switch (_paidFilter) {
          _PaidFilter.all => null,
          _PaidFilter.paid => true,
          _PaidFilter.unpaid => false,
        },
        isShipped: switch (_shipFilter) {
          _ShipFilter.all => null,
          _ShipFilter.shipped => true,
          _ShipFilter.unshipped => false,
        },
        searchKeyword: keyword.isEmpty ? null : keyword,
      ),
      fallback: <Order>[],
    );

    if (!mounted) return;

    final groups = <String, _DayGroup>{};
    for (final o in result.data) {
      final d = DateTime(o.createdAt.year, o.createdAt.month, o.createdAt.day);
      final key = '${d.year}-${d.month}-${d.day}';
      groups.putIfAbsent(
        key,
        () => _DayGroup(date: d, orders: []),
      );
      groups[key]!.orders.add(o);
    }

    final sorted = groups.values.toList()
      ..sort((a, b) => b.date.compareTo(a.date));

    setState(() {
      _groups = sorted;
      _loadError = result.error;
      _loading = false;
    });
  }

  Future<void> _pickDateRange() async {
    final from = await showChineseDatePicker(
      context,
      helpText: '选择开始日期',
      initialDate: _rangeFrom,
      lastDate: _rangeTo,
    );
    if (from == null || !mounted) return;
    final to = await showChineseDatePicker(
      context,
      helpText: '选择结束日期',
      initialDate: _rangeTo.isBefore(from) ? from : _rangeTo,
      firstDate: from,
    );
    if (to == null || !mounted) return;
    setState(() {
      _rangeFrom = from;
      _rangeTo = to;
      _datePreset = _DatePreset.all;
    });
    await _load();
  }

  String _dayKey(DateTime d) => '${d.year}-${d.month}-${d.day}';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: Text(PermissionService.orderListTitle),
        centerTitle: true,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _dateRangeBar(),
          _searchBar(),
          _filterBar(),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  Widget _dateRangeBar() {
    final fromStr = Formatters.date(_rangeFrom);
    final toStr = Formatters.date(_rangeTo);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '$fromStr / $toStr',
              style: const TextStyle(fontSize: 15, color: Color(0xFF333333)),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.edit_outlined, size: 20),
            tooltip: '修改日期范围',
            onPressed: _pickDateRange,
          ),
        ],
      ),
    );
  }

  Widget _searchBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: TextField(
        controller: _searchCtrl,
        decoration: InputDecoration(
          hintText: '客户/产品名称',
          prefixIcon: const Icon(Icons.search, size: 20),
          filled: true,
          fillColor: const Color(0xFFF5F5F5),
          contentPadding: const EdgeInsets.symmetric(vertical: 0),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(24),
            borderSide: BorderSide.none,
          ),
          suffixIcon: _searchCtrl.text.isEmpty
              ? null
              : IconButton(
                  icon: const Icon(Icons.clear, size: 18),
                  onPressed: () {
                    _searchCtrl.clear();
                    setState(() {});
                    _load();
                  },
                ),
        ),
        onSubmitted: (_) => _load(),
        onChanged: (_) => setState(() {}),
      ),
    );
  }

  Widget _filterBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: Row(
        children: [
          Expanded(child: _filterChip('收款状态', _paidLabel(), _pickPaidFilter)),
          Expanded(child: _filterChip('发货状态', _shipLabel(), _pickShipFilter)),
          Expanded(child: _filterChip('全部日期', _datePresetLabel(), _pickDatePreset)),
        ],
      ),
    );
  }

  Widget _filterChip(String title, String value, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                value == title ? title : value,
                style: const TextStyle(fontSize: 13),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const Icon(Icons.keyboard_arrow_down, size: 18),
          ],
        ),
      ),
    );
  }

  String _paidLabel() => switch (_paidFilter) {
        _PaidFilter.all => '收款状态',
        _PaidFilter.paid => '已收款',
        _PaidFilter.unpaid => '未收款',
      };

  String _shipLabel() => switch (_shipFilter) {
        _ShipFilter.all => '发货状态',
        _ShipFilter.shipped => '已发货',
        _ShipFilter.unshipped => '未发货',
      };

  String _datePresetLabel() => switch (_datePreset) {
        _DatePreset.all => '全部日期',
        _DatePreset.today => '今天',
        _DatePreset.week => '近7天',
        _DatePreset.month => '近30天',
      };

  Future<void> _pickPaidFilter() async {
    final v = await _showFilterSheet(
      title: '收款状态',
      options: const {
        _PaidFilter.all: '全部',
        _PaidFilter.paid: '已收款',
        _PaidFilter.unpaid: '未收款',
      },
      current: _paidFilter,
    );
    if (v != null) {
      setState(() => _paidFilter = v);
      await _load();
    }
  }

  Future<void> _pickShipFilter() async {
    final v = await _showFilterSheet(
      title: '发货状态',
      options: const {
        _ShipFilter.all: '全部',
        _ShipFilter.shipped: '已发货',
        _ShipFilter.unshipped: '未发货',
      },
      current: _shipFilter,
    );
    if (v != null) {
      setState(() => _shipFilter = v);
      await _load();
    }
  }

  Future<void> _pickDatePreset() async {
    final v = await _showFilterSheet(
      title: '日期',
      options: const {
        _DatePreset.all: '全部日期',
        _DatePreset.today: '今天',
        _DatePreset.week: '近7天',
        _DatePreset.month: '近30天',
      },
      current: _datePreset,
    );
    if (v != null) {
      setState(() => _datePreset = v);
      await _load();
    }
  }

  Future<T?> _showFilterSheet<T>({
    required String title,
    required Map<T, String> options,
    required T current,
  }) {
    return showModalBottomSheet<T>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
            ...options.entries.map(
              (e) => ListTile(
                title: Text(e.value),
                trailing: e.key == current
                    ? const Icon(Icons.check, color: AppColors.toolbarButtonBlue)
                    : null,
                onTap: () => Navigator.pop(ctx, e.key),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_loadError != null) {
      return _messagePane(_loadError!, onRetry: _loadWithCloudSync);
    }
    if (_groups.isEmpty) {
      return _messagePane('暂无订单');
    }
    return RefreshIndicator(
      onRefresh: _loadWithCloudSync,
      child: ListView.builder(
        padding: const EdgeInsets.only(bottom: 16),
        itemCount: _groups.length,
        itemBuilder: (_, i) => _dayTile(_groups[i]),
      ),
    );
  }

  Widget _dayTile(_DayGroup g) {
    final key = _dayKey(g.date);
    final expanded = _expandedDays.contains(key);
    final amountStr = _formatAmount(g.totalAmount);

    return Column(
      children: [
        Material(
          color: _rowBg,
          child: InkWell(
            onTap: () {
              setState(() {
                if (expanded) {
                  _expandedDays.remove(key);
                } else {
                  _expandedDays.add(key);
                }
              });
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  SizedBox(
                    width: 100,
                    child: Text(
                      Formatters.date(g.date),
                      style: const TextStyle(fontSize: 15),
                    ),
                  ),
                  Text(
                    '${g.count} 单',
                    style: const TextStyle(fontSize: 15),
                  ),
                  const Spacer(),
                  Text(
                    amountStr,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: g.totalAmount < 0
                          ? Colors.orange.shade800
                          : const Color(0xFF4CAF50),
                    ),
                  ),
                  Icon(
                    expanded
                        ? Icons.keyboard_arrow_up
                        : Icons.keyboard_arrow_down,
                    color: Colors.grey.shade600,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (expanded)
          ...g.orders.map(
            (o) => ListTile(
              dense: true,
              title: Text(
                o.customerName?.trim().isNotEmpty == true
                    ? o.customerName!
                    : '散客',
                style: const TextStyle(fontSize: 14),
              ),
              subtitle: Text(
                _orderSubtitle(o),
                style: const TextStyle(fontSize: 12),
              ),
              trailing: Text(
                '¥ ${Formatters.money(o.totalAmount)}',
                style: const TextStyle(
                  color: AppColors.accentRed,
                  fontWeight: FontWeight.bold,
                ),
              ),
              onTap: () => _showDetail(o),
            ),
          ),
      ],
    );
  }

  String _orderSubtitle(Order o) {
    final parts = <String>[
      Formatters.dateTime(o.createdAt),
      o.shipStatusLabel,
    ];
    if (PermissionService.isTeamMember) {
      final who = (o.createdByName?.trim().isNotEmpty == true)
          ? o.createdByName!.trim()
          : (o.createdByPhone?.trim().isNotEmpty == true
              ? o.createdByPhone!.trim()
              : null);
      if (who != null) parts.add('开单：$who');
    }
    return parts.join('  ·  ');
  }

  String _formatAmount(double amount) {
    final prefix = amount < 0 ? '¥ -' : '¥ ';
    return '$prefix${Formatters.money(amount.abs())}';
  }

  Future<void> _printOrder(Order full) async {
    if (!mounted) return;
    if (!await ensurePrinterConnectedBeforePrint(context)) return;
    final shop = await ShopSettingsService.instance.load();
    if (!mounted) return;
    final ok = await Printer.instance.printOrder(
      full,
      logoPath: shop.logoPath,
      address: shop.address,
      phone: shop.phone,
    );
    if (!mounted) return;
    AppToast.info(context, ok ? '打印完成（不扣库存）' : '打印失败');
  }

  Future<void> _showDetail(Order o) async {
    final full = await DatabaseService.instance.getOrderWithItems(o.id!);
    if (full == null || !mounted) return;
    final canEdit = PermissionService.canEditOrder(
      createdByUserId: full.createdByUserId,
    );
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        maxChildSize: 0.95,
        builder: (_, controller) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          full.orderNo,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                        Text(
                          Formatters.dateTime(full.createdAt),
                          style: const TextStyle(
                            color: Colors.grey,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '¥${Formatters.money(full.totalAmount)}',
                    style: const TextStyle(
                      color: Colors.redAccent,
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            OrderFulfillmentEditor(
              order: full,
              onUpdated: () async {
                await _load();
                if (!mounted) return;
                Navigator.pop(context);
                final updated =
                    await DatabaseService.instance.getOrderWithItems(full.id!);
                if (updated != null && mounted) _showDetail(updated);
              },
            ),
            Expanded(
              child: ListView.separated(
                controller: controller,
                itemCount: full.items.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final it = full.items[i];
                  return ListTile(
                    title: Text(
                      (it.spec ?? '').isEmpty
                          ? it.productName
                          : '${it.productName} ${it.spec}',
                    ),
                    subtitle: Text(
                      '货号 ${it.productCode}  /  ¥${Formatters.money(it.price)} × ${Formatters.qty(it.quantity)}',
                    ),
                    trailing: Text('¥${Formatters.money(it.subtotal)}'),
                  );
                },
              ),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        icon: const Icon(Icons.print),
                        label: const Text('打印'),
                        onPressed: () => _printOrder(full),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.delete_outline),
                        label: const Text('删除'),
                        onPressed: canEdit
                            ? () async {
                                final ok = await showDialog<bool>(
                                  context: context,
                                  builder: (ctx) => AlertDialog(
                                    title: const Text('删除订单'),
                                    content: const Text(
                                      '确定删除此订单？将移入回收站。',
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(ctx, false),
                                        child: const Text('取消'),
                                      ),
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(ctx, true),
                                        child: const Text(
                                          '删除',
                                          style: TextStyle(color: Colors.red),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                                if (ok != true) return;
                                final del = await DatabaseService.instance
                                    .deleteOrder(full.id!);
                                if (del.orderNoForCloud != null) {
                                  final cloud = await TeamService.instance
                                      .deleteOrderFromCloud(
                                          del.orderNoForCloud!);
                                  if (!mounted) return;
                                  if (!cloud.ok) {
                                    AppToast.info(
                                      context,
                                      '已移入回收站；云端：${cloud.error ?? "删除失败"}',
                                    );
                                  }
                                }
                                if (!mounted) return;
                                Navigator.pop(context);
                                DataChangeNotifier.instance.orders.bump();
                              }
                            : null,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton.icon(
                        icon: const Icon(Icons.edit_outlined),
                        label: const Text('修改'),
                        onPressed: canEdit
                            ? () async {
                                final salesSheet =
                                    context.read<SalesSheetProvider>();
                                final mainShell =
                                    context.read<MainShellProvider>();
                                Navigator.pop(context);
                                await salesSheet.loadFromOrder(full);
                                if (!mounted) return;
                                mainShell.goHome();
                                AppToast.showGlobal(
                                  '已在首页加载，修改后点「保存」将覆盖原订单',
                                );
                              }
                            : null,
                      ),
                    ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _messagePane(String text, {VoidCallback? onRetry}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              text,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.grey, height: 1.4),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 16),
              FilledButton(onPressed: onRetry, child: const Text('重试')),
            ],
          ],
        ),
      ),
    );
  }
}
