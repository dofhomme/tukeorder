import 'package:flutter/material.dart';

import '../models/order.dart';
import '../services/database_service.dart';
import '../services/printer/printer.dart';
import '../services/shop_settings_service.dart';
import '../utils/formatters.dart';

class OrderHistoryScreen extends StatefulWidget {
  const OrderHistoryScreen({super.key});

  @override
  State<OrderHistoryScreen> createState() => _OrderHistoryScreenState();
}

class _OrderHistoryScreenState extends State<OrderHistoryScreen> {
  List<Order> _orders = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final list = await DatabaseService.instance.recentOrders(limit: 200);
    if (!mounted) return;
    setState(() {
      _orders = list;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('订单历史')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _orders.isEmpty
              ? const Center(
                  child: Text('暂无订单', style: TextStyle(color: Colors.grey)),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView.separated(
                    itemCount: _orders.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final o = _orders[i];
                      return ListTile(
                        title: Text(o.orderNo,
                            style: const TextStyle(
                                fontFamily: 'monospace',
                                fontWeight: FontWeight.bold)),
                        subtitle: Text(
                            '${Formatters.dateTime(o.createdAt)}'
                            '${(o.customerName ?? '').isEmpty ? '' : '  /  ${o.customerName}'}'),
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              '¥${Formatters.money(o.totalAmount)}',
                              style: const TextStyle(
                                color: Colors.redAccent,
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                            Text('共 ${o.totalQuantity} 件',
                                style: const TextStyle(fontSize: 12)),
                          ],
                        ),
                        onTap: () => _showDetail(o),
                      );
                    },
                  ),
                ),
    );
  }

  Future<void> _showDetail(Order o) async {
    final full = await DatabaseService.instance.getOrderWithItems(o.id!);
    if (full == null || !mounted) return;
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
                        Text(full.orderNo,
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 16)),
                        Text(Formatters.dateTime(full.createdAt),
                            style: const TextStyle(
                                color: Colors.grey, fontSize: 12)),
                      ],
                    ),
                  ),
                  Text('¥${Formatters.money(full.totalAmount)}',
                      style: const TextStyle(
                          color: Colors.redAccent,
                          fontSize: 20,
                          fontWeight: FontWeight.bold)),
                ],
              ),
            ),
            const Divider(height: 1),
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
                        '货号 ${it.productCode}  /  ¥${Formatters.money(it.price)} × ${Formatters.qty(it.quantity)}'),
                    trailing: Text('¥${Formatters.money(it.subtotal)}'),
                  );
                },
              ),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.delete_outline),
                        label: const Text('删除'),
                        onPressed: () async {
                          await DatabaseService.instance.deleteOrder(full.id!);
                          if (!mounted) return;
                          Navigator.pop(context);
                          _load();
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton.icon(
                        icon: const Icon(Icons.print),
                        label: const Text('重新打印'),
                        onPressed: () async {
                          final shop =
                              await ShopSettingsService.instance.load();
                          final ok = await Printer.instance.printOrder(
                            full,
                            shopName: shop.name,
                            footer: shop.footer,
                            logoPath: shop.logoPath,
                            address: shop.address,
                            phone: shop.phone,
                          );
                          if (!mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                                content: Text(ok ? '已发送至打印机' : '打印失败，请检查连接')),
                          );
                        },
                      ),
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
}
