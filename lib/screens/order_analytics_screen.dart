import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../providers/printer_provider.dart';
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
    setState(() {
      _summary = result.data.summary;
      _byStaff = result.data.staff;
      _byCustomer = result.data.customers;
      _byCode = result.data.codes;
      _byDay = result.data.days;
      _loadError = result.error;
      _loading = false;
      if (_stmtCustomer == null && _byCustomer.isNotEmpty) {
        _stmtCustomer = _byCustomer.first.name;
      }
    });
  }

  Future<void> _printStatement() async {
    final customer = _stmtCustomer?.trim();
    if (customer == null || customer.isEmpty) {
      _toast('请选择客户');
      return;
    }
    final orders = await DatabaseService.instance.ordersForCustomerStatement(
      customerName: customer,
      from: _from,
      to: _to,
      unpaidOnly: _stmtUnpaidOnly,
      creatorUserId: _creatorFilter,
    );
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

  @override
  Widget build(BuildContext context) {
    final rangeLabel =
        '${DateFormat('yyyy-MM-dd').format(_from)} ~ ${DateFormat('yyyy-MM-dd').format(_to)}';

    return Scaffold(
      appBar: AppBar(
        title: const Text('订单统计'),
        bottom: TabBar(
          controller: _tabCtrl,
          isScrollable: true,
          tabs: const [
            Tab(text: '概览'),
            Tab(text: '按用户'),
            Tab(text: '按货号'),
            Tab(text: '对账打印'),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.date_range),
            tooltip: '选择时段',
            onPressed: _pickRange,
          ),
        ],
      ),
      body: Column(
        children: [
          Material(
            color: Colors.blue.shade50,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  const Icon(Icons.schedule, size: 18),
                  const SizedBox(width: 6),
                  Expanded(child: Text('统计时段：$rangeLabel')),
                  TextButton(onPressed: _pickRange, child: const Text('修改')),
                ],
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _loadError != null
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_loadError!),
                            TextButton(onPressed: _load, child: const Text('重试')),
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
    final s = _summary!;
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _statCard('订单数', '${s.orderCount}', Colors.blue),
            _statCard('销售额', '¥${Formatters.money(s.totalAmount)}', Colors.red),
            _statCard('总件数', '${s.totalQty}', Colors.teal),
            _statCard('未付单', '${s.unpaidCount}', Colors.orange),
            _statCard(
              '未付额',
              '¥${Formatters.money(s.unpaidAmount)}',
              Colors.deepOrange,
            ),
          ],
        ),
        if (PermissionService.canViewAllOrders && _byStaff.isNotEmpty) ...[
          const Text('按开单员', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          ..._byStaff.take(5).map(
                (r) => ListTile(
                  dense: true,
                  title: Text(r.name),
                  trailing: Text('${r.count}单 ¥${Formatters.money(r.amount)}'),
                ),
              ),
          const SizedBox(height: 16),
        ],
        const SizedBox(height: 8),
        const Text('按日趋势', style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        if (_byDay.isEmpty)
          const Text('暂无数据', style: TextStyle(color: Colors.grey))
        else
          ..._byDay.map(
            (d) => ListTile(
              dense: true,
              title: Text(DateFormat('MM-dd E', 'zh_CN').format(d.day)),
              trailing: Text(
                '${d.count}单  ¥${Formatters.money(d.amount)}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ),
      ],
    );
  }

  Widget _statCard(String label, String value, Color color) {
    return SizedBox(
      width: 110,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
              const SizedBox(height: 4),
              Text(
                value,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: color,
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
      return Center(child: Text('暂无$titleHint数据'));
    }
    return ListView.separated(
      itemCount: list.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (_, i) {
        final r = list[i];
        return ListTile(
          leading: CircleAvatar(child: Text('${i + 1}')),
          title: Text(r.name),
          subtitle: Text('${r.count} 单'),
          trailing: Text(
            '¥${Formatters.money(r.amount)}',
            style: const TextStyle(
              color: Colors.redAccent,
              fontWeight: FontWeight.bold,
            ),
          ),
        );
      },
    );
  }

  Widget _codeList() {
    if (_byCode.isEmpty) {
      return const Center(child: Text('暂无货号销售数据'));
    }
    return ListView.separated(
      itemCount: _byCode.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (_, i) {
        final r = _byCode[i];
        return ListTile(
          title: Text(r.code, style: const TextStyle(fontFamily: 'monospace')),
          subtitle: Text('销量 ${Formatters.qty(r.qty)}'),
          trailing: Text(
            '¥${Formatters.money(r.amount)}',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        );
      },
    );
  }

  Widget _statementTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          '打印客户对账单',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        const Text(
          '可打印某客户在选定时段内的全部账单；勾选「仅未付款」可打印欠款汇总单。',
          style: TextStyle(color: Colors.grey, height: 1.4),
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          value: _byCustomer.any((c) => c.name == _stmtCustomer)
              ? _stmtCustomer
              : (_byCustomer.isNotEmpty ? _byCustomer.first.name : null),
          decoration: const InputDecoration(
            labelText: '选择客户',
            border: OutlineInputBorder(),
          ),
          items: _byCustomer
              .map((c) => DropdownMenuItem(value: c.name, child: Text(c.name)))
              .toList(),
          onChanged: (v) => setState(() => _stmtCustomer = v),
        ),
        const SizedBox(height: 12),
        SwitchListTile(
          title: const Text('仅未付款订单'),
          subtitle: const Text('例如：打印客户欠款总账单'),
          value: _stmtUnpaidOnly,
          onChanged: (v) => setState(() => _stmtUnpaidOnly = v),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _printStatement,
          icon: const Icon(Icons.print),
          label: Text(_stmtUnpaidOnly ? '打印未付款对账单' : '打印全部对账单'),
        ),
      ],
    );
  }
}
