import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/app_colors.dart';
import '../providers/printer_provider.dart';
import '../models/order.dart';
import '../services/database_service.dart';
import '../services/permission_service.dart';
import '../services/printer/customer_statement_renderer.dart';
import '../services/printer/printer.dart';
import '../services/shop_settings_service.dart';
import '../utils/db_load_helper.dart';
import '../utils/formatters.dart';
import 'printer_device_screen.dart';

/// 订单统计：按时间 / 用户 / 货号分析，打印客户对账单
class OrderAnalyticsScreen extends StatefulWidget {
  const OrderAnalyticsScreen({super.key});

  @override
  State<OrderAnalyticsScreen> createState() => _OrderAnalyticsScreenState();
}

class _OrderAnalyticsScreenState extends State<OrderAnalyticsScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;
  DateTime _from = DateTime.now().subtract(const Duration(days: 29));
  DateTime _to = DateTime.now();
  bool _loading = true;
  String? _loadError;

  ({
    int orderCount,
    double totalAmount,
    int totalQty,
    int unpaidCount,
    double unpaidAmount,
  })? _summary;

  List<({String name, int count, double amount})> _byStaff = [];
  List<({String name, int count, double amount})> _byCustomer = [];
  List<({String code, double qty, double amount})> _byCode = [];
  List<({DateTime day, int count, double amount})> _byDay = [];

  String? _stmtCustomer;
  bool _stmtUnpaidOnly = true;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 4, vsync: this);
    _tabCtrl.addListener(() {
      if (!_tabCtrl.indexIsChanging) setState(() {});
    });
    _load();
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  int? get _creatorFilter => PermissionService.isTeamMember
      ? PermissionService.profile.userId
      : null;

  Future<void> _pickRange() async {
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
      initialDateRange: DateTimeRange(start: _from, end: _to),
    );
    if (range == null) return;
    setState(() {
      _from = DateTime(range.start.year, range.start.month, range.start.day);
      _to = DateTime(
        range.end.year,
        range.end.month,
        range.end.day,
        23,
        59,
        59,
        999,
      );
    });
    await _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    final from = _from;
    final to = _to;
    final creator = _creatorFilter;
    final result = await runDbLoad(() async {
      final db = DatabaseService.instance;
      return (
        summary: await db.orderSummary(from: from, to: to, creatorUserId: creator),
        staff: PermissionService.canViewAllOrders
            ? await db.salesByStaff(from: from, to: to, creatorUserId: creator)
            : <({String name, int count, double amount})>[],
        customers: await db.salesByCustomer(from: from, to: to, creatorUserId: creator),
        codes: await db.salesByProductCode(from: from, to: to, creatorUserId: creator),
        days: await db.salesByDay(from: from, to: to, creatorUserId: creator),
      );
    }, fallback: (
      summary: (
        orderCount: 0,
        totalAmount: 0.0,
        totalQty: 0,
        unpaidCount: 0,
        unpaidAmount: 0.0,
      ),
      staff: <({String name, int count, double amount})>[],
      customers: <({String name, int count, double amount})>[],
      codes: <({String code, double qty, double amount})>[],
      days: <({DateTime day, int count, double amount})>[],
    ));

    if (!mounted) return;
    final customers = result.data.customers;
    String? stmtCustomer = _stmtCustomer;
    if (stmtCustomer != null &&
        !customers.any((c) => c.name == stmtCustomer)) {
      stmtCustomer = null;
    }
    stmtCustomer ??= customers.isNotEmpty ? customers.first.name : null;

    setState(() {
      _summary = result.data.summary;
      _byStaff = result.data.staff;
      _byCustomer = customers;
      _byCode = result.data.codes;
      _byDay = result.data.days;
      _loadError = result.error;
      _loading = false;
      _stmtCustomer = stmtCustomer;
    });
  }

  Future<void> _printStatement() async {
    final customer = _stmtCustomer?.trim();
    if (customer == null || customer.isEmpty) {
      _toast('请选择客户');
      return;
    }
    List<Order> orders;
    try {
      orders = await DatabaseService.instance.ordersForCustomerStatement(
        customerName: customer,
        from: _from,
        to: _to,
        unpaidOnly: _stmtUnpaidOnly,
        creatorUserId: _creatorFilter,
      );
    } catch (e) {
      if (!mounted) return;
      _toast('加载对账数据失败');
      return;
    }
    if (orders.isEmpty) {
      _toast('该时段内无符合条件的订单');
      return;
    }

    final shop = await ShopSettingsService.instance.load();
    final text = CustomerStatementRenderer.render(
      shopName: shop.name,
      customerName: customer,
      from: _from,
      to: _to,
      unpaidOnly: _stmtUnpaidOnly,
      orders: orders,
    );

    if (!mounted) return;
    final printer = context.read<PrinterProvider>();
    if (!printer.isConnected) {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const PrinterDeviceScreen()),
      );
      if (!mounted || !context.read<PrinterProvider>().isConnected) return;
    }

    final ok = await Printer.instance.printRawText(text);
    if (!mounted) return;
    _toast(ok ? '对账单已发送打印' : '打印失败');
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  String get _rangeLabel =>
      '${Formatters.date(_from)} ~ ${Formatters.date(_to)}';

  String _dayLabel(DateTime day) {
    final m = day.month.toString().padLeft(2, '0');
    final d = day.day.toString().padLeft(2, '0');
    return '$m-$d';
  }

  @override
  Widget build(BuildContext context) {
    final rangeLabel = _rangeLabel;

    return Scaffold(
      backgroundColor: const Color(0xFFF5F6F8),
      appBar: AppBar(
        title: const Text('订单统计'),
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.date_range_outlined),
            tooltip: '选择时段',
            onPressed: _pickRange,
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _DateRangeBanner(
            label: rangeLabel,
            onPick: _pickRange,
          ),
          _AnalyticsSegmentTabs(
            controller: _tabCtrl,
            tabs: const [
              _AnalyticsTabItem(icon: Icons.dashboard_outlined, label: '概览'),
              _AnalyticsTabItem(icon: Icons.people_outline, label: '客户'),
              _AnalyticsTabItem(icon: Icons.qr_code_2_outlined, label: '货号'),
              _AnalyticsTabItem(icon: Icons.receipt_long_outlined, label: '对账'),
            ],
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _loadError != null
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.error_outline,
                                size: 48, color: Colors.grey.shade400),
                            const SizedBox(height: 12),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 24),
                              child: Text(
                                _loadError!,
                                textAlign: TextAlign.center,
                              ),
                            ),
                            const SizedBox(height: 12),
                            FilledButton(onPressed: _load, child: const Text('重试')),
                          ],
                        ),
                      )
                    : TabBarView(
                        controller: _tabCtrl,
                        children: [
                          _overviewTab(),
                          _rankList(_byCustomer, '客户'),
                          _codeList(),
                          _statementTab(),
                        ],
                      ),
          ),
        ],
      ),
    );
  }

  Widget _overviewTab() {
    final s = _summary;
    if (s == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
      children: [
        LayoutBuilder(
          builder: (context, c) {
            const spacing = 8.0;
            final cardW = (c.maxWidth - spacing * 2) / 3;
            return Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children: [
                _statCard('订单数', '${s.orderCount}', Colors.blue, cardW),
                _statCard('销售额', '¥${Formatters.money(s.totalAmount)}', Colors.red, cardW),
                _statCard('总件数', '${s.totalQty}', Colors.teal, cardW),
                _statCard('未付单', '${s.unpaidCount}', Colors.orange, cardW),
                _statCard(
                  '未付额',
                  '¥${Formatters.money(s.unpaidAmount)}',
                  Colors.deepOrange,
                  cardW,
                ),
              ],
            );
          },
        ),
        if (PermissionService.canViewAllOrders && _byStaff.isNotEmpty) ...[
          const SizedBox(height: 16),
          _sectionTitle('按开单员'),
          Card(
            margin: EdgeInsets.zero,
            child: Column(
              children: _byStaff.take(5).map((r) {
                return ListTile(
                  dense: true,
                  title: Text(r.name),
                  trailing: Text(
                    '${r.count}单 · ¥${Formatters.money(r.amount)}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                );
              }).toList(),
            ),
          ),
        ],
        const SizedBox(height: 16),
        _sectionTitle('按日趋势'),
        Card(
          margin: EdgeInsets.zero,
          child: _byDay.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(20),
                  child: Center(
                    child: Text('暂无数据', style: TextStyle(color: Colors.grey)),
                  ),
                )
              : Column(
                  children: _byDay.map((d) {
                    return ListTile(
                      dense: true,
                      leading: Container(
                        width: 44,
                        alignment: Alignment.center,
                        child: Text(
                          _dayLabel(d.day),
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      title: Text('${d.count} 单'),
                      trailing: Text(
                        '¥${Formatters.money(d.amount)}',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          color: Color(0xFFE53935),
                        ),
                      ),
                    );
                  }).toList(),
                ),
        ),
      ],
    );
  }

  Widget _sectionTitle(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.bold,
          color: Color(0xFF333333),
        ),
      ),
    );
  }

  Widget _statCard(String label, String value, Color color, double width) {
    return SizedBox(
      width: width,
      child: Card(
        margin: EdgeInsets.zero,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: Colors.grey.shade200),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
              ),
              const SizedBox(height: 6),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _rankList(
    List<({String name, int count, double amount})> list,
    String titleHint,
  ) {
    if (list.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.inbox_outlined, size: 48, color: Colors.grey.shade400),
            const SizedBox(height: 8),
            Text('暂无$titleHint数据', style: TextStyle(color: Colors.grey.shade600)),
          ],
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
      itemCount: list.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, i) {
        final r = list[i];
        return Card(
          margin: EdgeInsets.zero,
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: AppColors.toolbarBlue.withValues(alpha: 0.12),
              child: Text(
                '${i + 1}',
                style: const TextStyle(
                  color: AppColors.toolbarBlue,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            title: Text(r.name),
            subtitle: Text('${r.count} 单'),
            trailing: Text(
              '¥${Formatters.money(r.amount)}',
              style: const TextStyle(
                color: Color(0xFFE53935),
                fontWeight: FontWeight.bold,
                fontSize: 15,
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _codeList() {
    if (_byCode.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.inventory_2_outlined,
                size: 48, color: Colors.grey.shade400),
            const SizedBox(height: 8),
            Text('暂无货号销售数据',
                style: TextStyle(color: Colors.grey.shade600)),
          ],
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
      itemCount: _byCode.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, i) {
        final r = _byCode[i];
        return Card(
          margin: EdgeInsets.zero,
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: Colors.teal.withValues(alpha: 0.12),
              child: Text(
                '${i + 1}',
                style: TextStyle(
                  color: Colors.teal.shade700,
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
            ),
            title: Text(r.code, style: const TextStyle(fontFamily: 'monospace')),
            subtitle: Text('销量 ${Formatters.qty(r.qty)}'),
            trailing: Text(
              '¥${Formatters.money(r.amount)}',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
          ),
        );
      },
    );
  }

  Widget _statementTab() {
    final customerValue = _byCustomer.any((c) => c.name == _stmtCustomer)
        ? _stmtCustomer
        : null;

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
      children: [
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '打印客户对账单',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Text(
                  '可打印某客户在选定时段内的全部账单；勾选「仅未付款」可打印欠款汇总单。',
                  style: TextStyle(color: Colors.grey.shade600, height: 1.45),
                ),
                const SizedBox(height: 16),
                if (_byCustomer.isEmpty)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Text(
                        '当前时段内没有带客户名的订单',
                        style: TextStyle(color: Colors.grey.shade600),
                      ),
                    ),
                  )
                else
                  DropdownButtonFormField<String>(
                    key: ValueKey('stmt|$customerValue|${_byCustomer.length}'),
                    initialValue: customerValue,
                    decoration: const InputDecoration(
                      labelText: '选择客户',
                      border: OutlineInputBorder(),
                      filled: true,
                    ),
                    items: _byCustomer
                        .map((c) =>
                            DropdownMenuItem(value: c.name, child: Text(c.name)))
                        .toList(),
                    onChanged: (v) => setState(() => _stmtCustomer = v),
                  ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('仅未付款订单'),
                  subtitle: const Text('例如：打印客户欠款总账单'),
                  value: _stmtUnpaidOnly,
                  onChanged: (v) => setState(() => _stmtUnpaidOnly = v),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _byCustomer.isEmpty ? null : _printStatement,
                    icon: const Icon(Icons.print),
                    label: Text(
                      _stmtUnpaidOnly ? '打印未付款对账单' : '打印全部对账单',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _DateRangeBanner extends StatelessWidget {
  const _DateRangeBanner({
    required this.label,
    required this.onPick,
  });

  final String label;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: onPick,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.grey.shade200),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.toolbarBlue.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.calendar_month_outlined,
                    size: 20,
                    color: AppColors.toolbarBlue,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '统计时段',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey.shade600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        label,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: Colors.grey.shade400),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AnalyticsTabItem {
  const _AnalyticsTabItem({required this.icon, required this.label});

  final IconData icon;
  final String label;
}

class _AnalyticsSegmentTabs extends StatelessWidget {
  const _AnalyticsSegmentTabs({
    required this.controller,
    required this.tabs,
  });

  final TabController controller;
  final List<_AnalyticsTabItem> tabs;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.grey.shade200),
        ),
        child: Row(
          children: List.generate(tabs.length, (i) {
            final selected = controller.index == i;
            final t = tabs[i];
            return Expanded(
              child: GestureDetector(
                onTap: () => controller.animateTo(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOut,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    color: selected
                        ? AppColors.toolbarBlue
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(9),
                    boxShadow: selected
                        ? [
                            BoxShadow(
                              color: AppColors.toolbarBlue.withValues(alpha: 0.25),
                              blurRadius: 6,
                              offset: const Offset(0, 2),
                            ),
                          ]
                        : null,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        t.icon,
                        size: 20,
                        color: selected ? Colors.white : Colors.grey.shade600,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        t.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w500,
                          color: selected ? Colors.white : Colors.grey.shade700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
        ),
      ),
    );
  }
}
