import 'package:flutter/material.dart';

import '../models/order.dart';
import '../services/auth_service.dart';
import '../services/database_service.dart';
import '../services/permission_service.dart';
import '../services/printer/printer.dart';
import 'order_analytics_screen.dart';
import '../services/shop_settings_service.dart';
import '../widgets/order_fulfillment_editor.dart';
import '../utils/db_load_helper.dart';
import '../utils/formatters.dart';
import '../config/app_colors.dart';
import '../widgets/app_page_ui.dart';

class OrderHistoryScreen extends StatefulWidget {
  const OrderHistoryScreen({super.key});

  @override
  State<OrderHistoryScreen> createState() => _OrderHistoryScreenState();
}

class _OrderHistoryScreenState extends State<OrderHistoryScreen> {
  List<Order> _orders = [];
  bool _loading = true;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _loadError = null;
    });
    final userId = PermissionService.isTeamMember
        ? await AuthService.instance.userId
        : null;
    final result = await runDbLoad(
      () => DatabaseService.instance.recentOrders(
        limit: 200,
        creatorUserId: userId,
      ),
      fallback: <Order>[],
    );
    if (!mounted) return;
    setState(() {
      _orders = result.data;
      _loadError = result.error;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(PermissionService.orderListTitle),
        actions: [
          IconButton(
            icon: const Icon(Icons.analytics_outlined),
            tooltip: '订单统计',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const OrderAnalyticsScreen()),
              );
            },
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null
              ? _messagePane(
                  _loadError!,
                  onRetry: _load,
                )
              : _orders.isEmpty
                  ? _messagePane('暂无订单')
                  : AppListBody(
                  child: RefreshIndicator(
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
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${Formatters.dateTime(o.createdAt)}'
                              '${(o.customerName ?? '').isEmpty ? '' : '  /  ${o.customerName}'}'
                              '${(o.createdByName ?? '').isEmpty ? '' : '  /  ${o.createdByName}'}',
                            ),
                            const SizedBox(height: 4),
                            OrderStatusChips(order: o),
                          ],
                        ),
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              '¥${Formatters.money(o.totalAmount)}',
                              style: const TextStyle(
                                color: AppColors.accentRed,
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
            OrderFulfillmentEditor(
              order: full,
              onUpdated: () async {
                await _load();
                if (!mounted) return;
                Navigator.pop(context);
                _showDetail(await DatabaseService.instance.getOrderWithItems(full.id!) ?? full);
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
                        onPressed: PermissionService.canDeleteOrder(
                          createdByUserId: full.createdByUserId,
                        )
                            ? () async {
                          final ok = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('删除订单'),
                              content: const Text(
                                '确定删除此订单？将移入回收站，可在「我的 → 回收站」恢复或永久删除。',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx, false),
                                  child: const Text('取消'),
                                ),
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx, true),
                                  child: const Text(
                                    '删除',
                                    style: TextStyle(color: Colors.red),
                                  ),
                                ),
                              ],
                            ),
                          );
                          if (ok != true) return;
                          await DatabaseService.instance.deleteOrder(full.id!);
                          if (!mounted) return;
                          Navigator.pop(context);
                          _load();
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('已移入回收站')),
                          );
                        }
                            : null,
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
