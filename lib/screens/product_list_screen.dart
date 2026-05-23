import 'package:flutter/material.dart';

import '../models/product.dart';
import '../services/database_service.dart';
import '../services/product_password_service.dart';
import '../services/permission_service.dart';
import '../utils/db_load_helper.dart';
import '../utils/formatters.dart';
import 'category_manage_screen.dart';
import 'product_edit_screen.dart';

class ProductListScreen extends StatefulWidget {
  /// 如果传入 onPick，则点击商品时回调（用于"开单选商品"）
  final void Function(Product)? onPick;

  /// 嵌入底部导航时不显示独立 AppBar
  final bool embedded;

  const ProductListScreen({super.key, this.onPick, this.embedded = false});

  @override
  State<ProductListScreen> createState() => _ProductListScreenState();
}

class _ProductListScreenState extends State<ProductListScreen> {
  final _searchCtrl = TextEditingController();
  List<Product> _products = [];
  bool _loading = false;
  String? _loadError;
  bool _checkingPassword = true;
  bool _unlocked = false;

  @override
  void initState() {
    super.initState();
    _initAccess();
  }

  Future<void> _initAccess() async {
    if (widget.onPick != null) {
      setState(() {
        _checkingPassword = false;
        _unlocked = true;
      });
      _search();
      return;
    }
    final need = await ProductPasswordService.instance.needsUnlock();
    if (!mounted) return;
    if (!need) {
      ProductPasswordService.instance.unlockSession();
      setState(() {
        _checkingPassword = false;
        _unlocked = true;
      });
      _search();
      return;
    }
    setState(() => _checkingPassword = false);
  }

  Future<bool> _promptPassword() async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('输入价格单密码'),
        content: TextField(
          controller: ctrl,
          obscureText: true,
          autofocus: true,
          decoration: const InputDecoration(hintText: '查看商品需要密码'),
          onSubmitted: (_) => Navigator.pop(ctx, true),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    if (ok != true) return false;
    final valid = await ProductPasswordService.instance.verify(ctrl.text);
    if (!valid && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('密码错误')),
      );
    }
    return valid;
  }

  Future<void> _unlockAndSearch() async {
    final ok = await _promptPassword();
    if (!ok || !mounted) return;
    ProductPasswordService.instance.unlockSession();
    setState(() => _unlocked = true);
    _search();
  }

  Future<void> _search() async {
    if (!_unlocked && widget.onPick == null) return;
    if (!mounted) return;
    setState(() {
      _loading = true;
      _loadError = null;
    });
    final result = await runDbLoad(
      () => DatabaseService.instance.searchProducts(
        _searchCtrl.text,
        limit: 200,
      ),
      fallback: <Product>[],
    );
    if (!mounted) return;
    setState(() {
      _products = result.data;
      _loadError = result.error;
      _loading = false;
    });
  }

  Future<void> _openAdd() async {
    if (!PermissionService.canManageProducts) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('团队成员不能添加商品')),
      );
      return;
    }
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const ProductEditScreen()),
    );
    if (saved == true) _search();
  }

  Future<void> _openEdit(Product p) async {
    if (!PermissionService.canManageProducts) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('团队成员不能修改商品')),
      );
      return;
    }
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => ProductEditScreen(product: p)),
    );
    if (saved == true) _search();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_checkingPassword) {
      return const Center(child: CircularProgressIndicator());
    }

    if (!_unlocked && widget.onPick == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.lock_outline, size: 48, color: Colors.grey),
              const SizedBox(height: 16),
              const Text('商品列表已加密', style: TextStyle(fontSize: 16)),
              const SizedBox(height: 8),
              const Text(
                '请输入价格单密码后查看',
                style: TextStyle(color: Colors.grey),
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _unlockAndSearch,
                child: const Text('输入密码'),
              ),
            ],
          ),
        ),
      );
    }

    final isPicking = widget.onPick != null;
    final list = Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: TextField(
            controller: _searchCtrl,
            autofocus: isPicking,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: '搜索货号、品名、条码、规格',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _searchCtrl.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        _searchCtrl.clear();
                        _search();
                      },
                    ),
            ),
            onChanged: (_) => _search(),
            onSubmitted: (_) => _search(),
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _loadError != null
                  ? _emptyPane(
                      _loadError!,
                      onRetry: _search,
                    )
                  : _products.isEmpty
                      ? _emptyPane(
                          isPicking
                              ? '没有匹配的商品'
                              : '暂无商品\n可点右下角添加，或到「获取数据」同步',
                          showAdd: !isPicking &&
                              PermissionService.canManageProducts,
                        )
                      : ListView.separated(
                  itemCount: _products.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final p = _products[i];
                    return ListTile(
                      title: Text(
                        (p.spec ?? '').isEmpty
                            ? p.name
                            : '${p.name}  ${p.spec}',
                        style: const TextStyle(fontWeight: FontWeight.w500),
                      ),
                      subtitle: Text(
                        '货号: ${p.code}'
                        '${p.category != null ? '  /  分类: ${p.category}' : ''}'
                        '${p.unit != null ? '  /  单位: ${p.unit}' : ''}'
                        '${p.stock != null ? '  /  库存: ${p.stock}' : ''}'
                        '${p.cost != null ? '  /  成本: ${Formatters.money(p.cost!)}' : ''}',
                        style: const TextStyle(fontSize: 12),
                      ),
                      trailing: Text(
                        '¥${Formatters.money(p.price)}',
                        style: const TextStyle(
                          color: Colors.redAccent,
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                      onTap: () {
                        if (widget.onPick != null) {
                          widget.onPick!(p);
                          Navigator.pop(context);
                        } else {
                          _openEdit(p);
                        }
                      },
                    );
                  },
                ),
        ),
      ],
    );

    if (widget.embedded) {
      return Scaffold(
        body: list,
        floatingActionButton: isPicking || !PermissionService.canManageProducts
            ? null
            : FloatingActionButton.extended(
                onPressed: _openAdd,
                icon: const Icon(Icons.add),
                label: const Text('添加商品'),
              ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(isPicking ? '选择商品' : '商品库'),
        actions: [
          if (!isPicking && PermissionService.canManageProducts) ...[
            IconButton(
              icon: const Icon(Icons.category_outlined),
              tooltip: '分类管理',
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const CategoryManageScreen(),
                  ),
                );
              },
            ),
            IconButton(
              icon: const Icon(Icons.add),
              tooltip: '添加商品',
              onPressed: _openAdd,
            ),
          ],
        ],
      ),
      body: list,
    );
  }

  Widget _emptyPane(
    String text, {
    bool showAdd = false,
    VoidCallback? onRetry,
  }) {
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
            if (showAdd) ...[
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _openAdd,
                icon: const Icon(Icons.add),
                label: const Text('添加商品'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
