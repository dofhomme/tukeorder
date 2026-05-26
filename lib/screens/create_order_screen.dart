import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/order.dart';
import '../models/order_item.dart';
import '../providers/cart_provider.dart';
import '../providers/printer_provider.dart';
import '../services/advanced_settings_service.dart';
import '../services/database_service.dart';
import '../services/printer/printer.dart';
import '../services/shop_settings_service.dart';
import '../services/stock_service.dart';
import '../services/team_service.dart';
import '../services/user_price_memory_service.dart';
import '../utils/formatters.dart';
import 'printer_device_screen.dart';
import 'product_list_screen.dart';
import '../utils/app_toast.dart';
import '../utils/printer_connect_helper.dart';

class CreateOrderScreen extends StatefulWidget {
  const CreateOrderScreen({super.key});

  @override
  State<CreateOrderScreen> createState() => _CreateOrderScreenState();
}

class _CreateOrderScreenState extends State<CreateOrderScreen> {
  final _customerCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _remarkCtrl = TextEditingController();

  @override
  void dispose() {
    _customerCtrl.dispose();
    _phoneCtrl.dispose();
    _remarkCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickProduct() async {
    final cart = context.read<CartProvider>();
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ProductListScreen(
        onPick: (p) async => cart.addProduct(p),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('开单'),
        actions: [
          IconButton(
            icon: const Icon(Icons.delete_sweep_outlined),
            tooltip: '清空',
            onPressed: () {
              showDialog<void>(
                context: context,
                builder: (_) => AlertDialog(
                  title: const Text('清空购物车？'),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('取消'),
                    ),
                    TextButton(
                      onPressed: () {
                        context.read<CartProvider>().clear();
                        _customerCtrl.clear();
                        _phoneCtrl.clear();
                        _remarkCtrl.clear();
                        Navigator.pop(context);
                      },
                      child: const Text('清空'),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(child: _itemList()),
          const Divider(height: 1),
          _customerSection(),
          _summaryAndAction(),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: const Text('添加商品'),
        onPressed: _pickProduct,
      ),
    );
  }

  // ---------- 购物车列表 ----------
  Widget _itemList() {
    return Consumer<CartProvider>(
      builder: (_, cart, __) {
        if (cart.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.shopping_cart_outlined,
                      size: 64, color: Colors.grey),
                  const SizedBox(height: 12),
                  const Text('购物车为空',
                      style: TextStyle(color: Colors.grey, fontSize: 16)),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.add),
                    label: const Text('选择商品'),
                    onPressed: _pickProduct,
                  ),
                ],
              ),
            ),
          );
        }
        return ListView.separated(
          itemCount: cart.items.length,
          separatorBuilder: (_, __) => const Divider(height: 1),
          itemBuilder: (_, i) => _cartItem(cart, i, cart.items[i]),
        );
      },
    );
  }

  Widget _cartItem(CartProvider cart, int index, OrderItem item) {
    return Dismissible(
      key: ValueKey('${item.productCode}_$index'),
      direction: DismissDirection.endToStart,
      background: Container(
        color: Colors.red,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: const Icon(Icons.delete, color: Colors.white),
      ),
      onDismissed: (_) => cart.removeAt(index),
      child: ListTile(
        title: Text(
          (item.spec ?? '').isEmpty
              ? item.productName
              : '${item.productName}  ${item.spec}',
          style: const TextStyle(fontWeight: FontWeight.w500),
        ),
        subtitle: Text(
            '货号: ${item.productCode}  /  单价: ¥${Formatters.money(item.price)}'),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: const Icon(Icons.remove_circle_outline),
              onPressed: () =>
                  cart.updateQuantity(index, item.quantity - 1),
            ),
            GestureDetector(
              onTap: () => _editQuantity(cart, index, item),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey.shade300),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(Formatters.qty(item.quantity)),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.add_circle_outline),
              onPressed: () =>
                  cart.updateQuantity(index, item.quantity + 1),
            ),
            const SizedBox(width: 4),
            Text('¥${Formatters.money(item.subtotal)}',
                style: const TextStyle(
                    color: Colors.redAccent, fontWeight: FontWeight.bold)),
          ],
        ),
      ),
    );
  }

  Future<void> _editQuantity(
      CartProvider cart, int index, OrderItem item) async {
    final ctrl = TextEditingController(text: item.quantity.toString());
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('修改数量'),
        content: TextField(
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
          ],
          autofocus: true,
          decoration: const InputDecoration(hintText: '请输入数量'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    if (ok == true) {
      final q = double.tryParse(ctrl.text) ?? 0;
      cart.updateQuantity(index, q);
    }
  }

  // ---------- 客户信息 ----------
  Widget _customerSection() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _customerCtrl,
                  decoration: const InputDecoration(
                    labelText: '客户名（可选）',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: '电话（可选）',
                    isDense: true,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _remarkCtrl,
            decoration: const InputDecoration(
              labelText: '备注（可选）',
              isDense: true,
            ),
          ),
        ],
      ),
    );
  }

  // ---------- 底部汇总与下单按钮 ----------
  Widget _summaryAndAction() {
    return Consumer2<CartProvider, PrinterProvider>(
      builder: (_, cart, printer, __) => SafeArea(
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            boxShadow: [
              BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  blurRadius: 6,
                  offset: const Offset(0, -2)),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Text('共 ${cart.itemCount} 种商品',
                      style: const TextStyle(fontSize: 14)),
                  const Spacer(),
                  const Text('合计: '),
                  Text(
                    '¥${Formatters.money(cart.totalAmount)}',
                    style: const TextStyle(
                      color: Colors.redAccent,
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.save_outlined),
                      label: const Text('保存订单'),
                      onPressed: cart.isEmpty ? null : () => _saveOrder(false),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton.icon(
                      icon: const Icon(Icons.print),
                      label: Text(printer.isConnected ? '保存并打印' : '连接打印机'),
                      onPressed: cart.isEmpty
                          ? null
                          : () {
                              if (!printer.isConnected) {
                                Navigator.of(context)
                                    .push(
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        const PrinterDeviceScreen(),
                                  ),
                                )
                                    .then((_) {
                                  if (!context.mounted) return;
                                  if (context
                                      .read<PrinterProvider>()
                                      .isConnected) {
                                    _saveOrder(true);
                                  }
                                });
                              } else {
                                _saveOrder(true);
                              }
                            },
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

  Future<void> _saveOrder(bool alsoPrint) async {
    final cart = context.read<CartProvider>();
    cart.customerName = _customerCtrl.text.trim().isEmpty
        ? null
        : _customerCtrl.text.trim();
    cart.customerPhone =
        _phoneCtrl.text.trim().isEmpty ? null : _phoneCtrl.text.trim();
    cart.remark =
        _remarkCtrl.text.trim().isEmpty ? null : _remarkCtrl.text.trim();

    final order = cart.buildOrder();

    if (alsoPrint) {
      if (!await ensurePrinterConnectedBeforePrint(context)) return;
      if (!mounted) return;
    }

    await UserPriceMemoryService.instance.saveFromOrder(order);
    await DatabaseService.instance.saveOrder(order);
    await _maybeAutoStockOut(order);
    final cloud = await TeamService.instance.uploadOrder(order);
    if (!mounted) return;

    if (!alsoPrint) {
      _toast(
        cloud.ok
            ? '订单已保存（单号 ${order.orderNo}）'
            : '已保存到本机（${order.orderNo}）；云端：${cloud.error ?? "上传失败"}',
      );
      cart.clear();
      _customerCtrl.clear();
      _phoneCtrl.clear();
      _remarkCtrl.clear();
      return;
    }

    _toast('已保存，正在打印...');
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
    _toast(ok ? '打印成功（单号 ${order.orderNo}）' : '打印失败，请检查打印机');
    if (ok) {
      cart.clear();
      _customerCtrl.clear();
      _phoneCtrl.clear();
      _remarkCtrl.clear();
    }
  }

  Future<void> _maybeAutoStockOut(Order order) async {
    await AdvancedSettingsService.instance.load();
    if (!AdvancedSettingsService.instance.current.autoStockOutOnSave) {
      return;
    }
    final res = await StockService.instance.stockOutForOrder(order);
    if (!mounted || !res.hasWarnings) return;
    final tip = res.warnings.length == 1
        ? res.warnings.first
        : '${res.warnings.first} 等 ${res.warnings.length} 项';
    _toast('库存提示：$tip');
  }

  void _toast(String msg) {
    if (!mounted) return;
    AppToast.info(context, msg);
  }
}
