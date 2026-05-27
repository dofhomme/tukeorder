import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/customer.dart';
import '../models/order.dart';
import '../models/product.dart';
import '../models/product_category.dart';
import '../models/return_package.dart';
import '../services/permission_service.dart';
import '../services/recycle_bin_service.dart';
import '../utils/db_load_helper.dart';
import '../utils/formatters.dart';
import '../utils/trash_key_helper.dart';
import '../utils/app_toast.dart';

/// 回收站：已删除的订单、商品、分类、客户可恢复或永久删除
class RecycleBinScreen extends StatefulWidget {
  const RecycleBinScreen({super.key});

  @override
  State<RecycleBinScreen> createState() => _RecycleBinScreenState();
}

class _RecycleBinScreenState extends State<RecycleBinScreen> {
  RecycleEntityType _tab = RecycleEntityType.order;
  bool _loading = true;
  String? _loadError;

  List<Order> _orders = [];
  List<Product> _products = [];
  List<ProductCategory> _categories = [];
  List<Customer> _customers = [];
  List<ReturnPackage> _returnPackages = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    final result = await runDbLoad(() async {
      final svc = RecycleBinService.instance;
      return (
        orders: await svc.listOrders(),
        products: PermissionService.canManageProducts
            ? await svc.listProducts()
            : <Product>[],
        categories: PermissionService.canManageProducts
            ? await svc.listCategories()
            : <ProductCategory>[],
        customers: PermissionService.canManageCustomers
            ? await svc.listCustomers()
            : <Customer>[],
        returnPackages: await svc.listReturnPackages(),
      );
    }, fallback: (
      orders: <Order>[],
      products: <Product>[],
      categories: <ProductCategory>[],
      customers: <Customer>[],
      returnPackages: <ReturnPackage>[],
    ));

    if (!mounted) return;
    setState(() {
      _orders = result.data.orders;
      _products = result.data.products;
      _categories = result.data.categories;
      _customers = result.data.customers;
      _returnPackages = result.data.returnPackages;
      _loadError = result.error;
      _loading = false;
    });
  }

  int _countFor(RecycleEntityType type) {
    switch (type) {
      case RecycleEntityType.order:
        return _orders.length;
      case RecycleEntityType.product:
        return _products.length;
      case RecycleEntityType.category:
        return _categories.length;
      case RecycleEntityType.customer:
        return _customers.length;
      case RecycleEntityType.returnPackage:
        return _returnPackages.length;
    }
  }

  bool _tabVisible(RecycleEntityType type) {
    switch (type) {
      case RecycleEntityType.order:
        return true;
      case RecycleEntityType.product:
      case RecycleEntityType.category:
        return PermissionService.canManageProducts;
      case RecycleEntityType.customer:
        return PermissionService.canManageCustomers;
      case RecycleEntityType.returnPackage:
        // 所有用户都可见自己的退包登记回收站
        return true;
    }
  }

  Future<void> _confirmRestore({
    required String title,
    required String message,
    required Future<bool> Function() onConfirm,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('恢复'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final success = await onConfirm();
    if (!mounted) return;
    if (success) {
      _toast('已恢复');
      await _load();
    } else {
      _toast('恢复失败或无权限');
    }
  }

  Future<void> _confirmPurge({
    required String title,
    required String message,
    required Future<({bool ok, String? cloudError})> Function() onConfirm,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('永久删除', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final result = await onConfirm();
    if (!mounted) return;
    if (result.ok) {
      _toast('已永久删除');
      await _load();
    } else {
      _toast('删除失败或无权限');
    }
  }

  Future<void> _emptyTrash() async {
    final total = _orders.length +
        _products.length +
        _categories.length +
        _customers.length +
        _returnPackages.length;
    if (total == 0) {
      _toast('回收站为空');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清空回收站'),
        content: Text('将永久删除回收站中的 $total 项，且无法恢复。确定继续？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('清空', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await RecycleBinService.instance.emptyAll();
    if (!mounted) return;
    _toast('回收站已清空');
    await _load();
  }

  void _toast(String msg) {
    AppToast.info(context, msg);
  }

  @override
  Widget build(BuildContext context) {
    final tabs = RecycleEntityType.values.where(_tabVisible).toList();
    if (!tabs.contains(_tab) && tabs.isNotEmpty) {
      _tab = tabs.first;
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('回收站'),
        actions: [
          TextButton(
            onPressed: _emptyTrash,
            child: const Text('清空'),
          ),
        ],
      ),
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: Row(
              children: tabs.map((t) {
                final selected = _tab == t;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: Text('${_label(t)} (${_countFor(t)})'),
                    selected: selected,
                    onSelected: (_) => setState(() => _tab = t),
                  ),
                );
              }).toList(),
            ),
          ),
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }

  String _label(RecycleEntityType type) {
    switch (type) {
      case RecycleEntityType.order:
        return '订单';
      case RecycleEntityType.product:
        return '商品';
      case RecycleEntityType.category:
        return '分类';
      case RecycleEntityType.customer:
        return '客户';
      case RecycleEntityType.returnPackage:
        return '退包登记';
    }
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_loadError != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_loadError!, style: const TextStyle(color: Colors.red)),
            const SizedBox(height: 12),
            ElevatedButton(onPressed: _load, child: const Text('重试')),
          ],
        ),
      );
    }

    switch (_tab) {
      case RecycleEntityType.order:
        return _orderList();
      case RecycleEntityType.product:
        return _productList();
      case RecycleEntityType.category:
        return _categoryList();
      case RecycleEntityType.customer:
        return _customerList();
      case RecycleEntityType.returnPackage:
        return _returnPackageList();
    }
  }

  Widget _emptyHint(String text) {
    return Center(
      child: Text(text, style: TextStyle(color: Colors.grey.shade600)),
    );
  }

  Widget _orderList() {
    if (_orders.isEmpty) return _emptyHint('暂无已删除订单');
    return ListView.separated(
      itemCount: _orders.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (_, i) {
        final o = _orders[i];
        final no = TrashKeyHelper.display(o.orderNo);
        return ListTile(
          title: Text('单号 $no'),
          subtitle: Text(
            '${o.customerName ?? '散客'} · ¥${Formatters.money(o.totalAmount)} · '
            '${DateFormat('yyyy-MM-dd HH:mm').format(o.createdAt)}',
          ),
          trailing: _actionButtons(
            onRestore: () => _confirmRestore(
              title: '恢复订单',
              message: '确定恢复订单「$no」？',
              onConfirm: () => RecycleBinService.instance.restoreOrder(o),
            ),
            onPurge: () => _confirmPurge(
              title: '永久删除订单',
              message: '确定永久删除订单「$no」？删除后无法恢复。',
              onConfirm: () async {
                final r = await RecycleBinService.instance.purgeOrder(o);
                if (!mounted) return (ok: false, cloudError: null);
                if (r.cloudError != null && r.cloudError!.isNotEmpty) {
                  AppToast.info(
                    context,
                    '本地已删除；云端：${r.cloudError}',
                  );
                }
                return r;
              },
            ),
          ),
        );
      },
    );
  }

  Widget _productList() {
    if (_products.isEmpty) return _emptyHint('暂无已删除商品');
    return ListView.separated(
      itemCount: _products.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (_, i) {
        final p = _products[i];
        final code = TrashKeyHelper.display(p.code);
        return ListTile(
          title: Text(p.name),
          subtitle: Text('货号 $code · ¥${Formatters.money(p.price)}'),
          trailing: _actionButtons(
            onRestore: () => _confirmRestore(
              title: '恢复商品',
              message: '确定恢复商品「$code」？',
              onConfirm: () => RecycleBinService.instance.restoreProduct(p),
            ),
            onPurge: () => _confirmPurge(
              title: '永久删除商品',
              message: '确定永久删除商品「$code」？',
              onConfirm: () async {
                final ok = await RecycleBinService.instance.purgeProduct(p);
                return (ok: ok, cloudError: null);
              },
            ),
          ),
        );
      },
    );
  }

  Widget _categoryList() {
    if (_categories.isEmpty) return _emptyHint('暂无已删除分类');
    return ListView.separated(
      itemCount: _categories.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (_, i) {
        final c = _categories[i];
        final name = TrashKeyHelper.display(c.name);
        return ListTile(
          title: Text(name),
          trailing: _actionButtons(
            onRestore: () => _confirmRestore(
              title: '恢复分类',
              message: '确定恢复分类「$name」？',
              onConfirm: () => RecycleBinService.instance.restoreCategory(c),
            ),
            onPurge: () => _confirmPurge(
              title: '永久删除分类',
              message: '确定永久删除分类「$name」？关联商品将变为无分类。',
              onConfirm: () async {
                final ok = await RecycleBinService.instance.purgeCategory(c);
                return (ok: ok, cloudError: null);
              },
            ),
          ),
        );
      },
    );
  }

  Widget _customerList() {
    if (_customers.isEmpty) return _emptyHint('暂无已删除客户');
    return ListView.separated(
      itemCount: _customers.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (_, i) {
        final c = _customers[i];
        return ListTile(
          title: Text(c.name),
          subtitle: Text(c.phone ?? '无电话'),
          trailing: _actionButtons(
            onRestore: () => _confirmRestore(
              title: '恢复客户',
              message: '确定恢复客户「${c.name}」？',
              onConfirm: () => RecycleBinService.instance.restoreCustomer(c),
            ),
            onPurge: () => _confirmPurge(
              title: '永久删除客户',
              message: '确定永久删除客户「${c.name}」？',
              onConfirm: () async {
                final ok = await RecycleBinService.instance.purgeCustomer(c);
                return (ok: ok, cloudError: null);
              },
            ),
          ),
        );
      },
    );
  }

  Widget _returnPackageList() {
    if (_returnPackages.isEmpty) return _emptyHint('暂无已删除的退包登记');
    return ListView.separated(
      itemCount: _returnPackages.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (_, i) {
        final p = _returnPackages[i];
        final title = p.carrier?.isNotEmpty == true
            ? '${p.carrier}  ${p.trackingNo}'
            : p.trackingNo;
        final subtitle =
            '${p.totalQuantity} 件 / ${p.packageCount} 包 · ${Formatters.dateTime(p.createdAt)}'
            '${p.isHandled ? ' · 已处理' : ''}';
        return ListTile(
          title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis),
          trailing: _actionButtons(
            onRestore: () => _confirmRestore(
              title: '恢复退包登记',
              message: '确定恢复单号「${p.trackingNo}」的退包登记？',
              onConfirm: () =>
                  RecycleBinService.instance.restoreReturnPackage(p),
            ),
            onPurge: () => _confirmPurge(
              title: '永久删除退包登记',
              message: '确定永久删除单号「${p.trackingNo}」的退包登记？删除后无法恢复。',
              onConfirm: () async {
                final ok = await RecycleBinService.instance.purgeReturnPackage(p);
                return (ok: ok, cloudError: null);
              },
            ),
          ),
        );
      },
    );
  }

  Widget _actionButtons({
    required VoidCallback onRestore,
    required VoidCallback onPurge,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: '恢复',
          icon: const Icon(Icons.restore, color: Colors.green),
          onPressed: onRestore,
        ),
        IconButton(
          tooltip: '永久删除',
          icon: const Icon(Icons.delete_forever, color: Colors.red),
          onPressed: onPurge,
        ),
      ],
    );
  }
}
