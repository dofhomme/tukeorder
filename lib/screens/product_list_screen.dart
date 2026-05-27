import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../config/app_colors.dart';
import '../widgets/app_page_ui.dart';
import '../models/product.dart';
import '../services/advanced_settings_service.dart';
import '../services/category_service.dart';
import '../services/cloud_settings_sync_service.dart';
import '../services/database_service.dart';
import '../services/product_password_service.dart';
import '../services/permission_service.dart';
import '../services/product_catalog_refresh.dart';
import '../services/stock_service.dart';
import '../utils/db_load_helper.dart';
import '../utils/formatters.dart';
import 'category_manage_screen.dart';
import 'product_edit_screen.dart';
import '../utils/app_toast.dart';

enum _ProductSort {
  codeAsc('货号 A→Z'),
  codeDesc('货号 Z→A'),
  priceAsc('价格从低到高'),
  priceDesc('价格从高到低'),
  stockDesc('库存从多到少');

  const _ProductSort(this.label);
  final String label;
}

class ProductListScreen extends StatefulWidget {
  final void Function(Product)? onPick;
  final bool embedded;

  const ProductListScreen({super.key, this.onPick, this.embedded = false});

  @override
  State<ProductListScreen> createState() => _ProductListScreenState();
}

class _ProductListScreenState extends State<ProductListScreen> {
  final _searchCtrl = TextEditingController();
  List<Product> _products = [];
  List<Product> _display = [];
  List<String> _categories = [];
  bool _loading = false;
  String? _loadError;
  bool _checkingPassword = true;
  bool _unlocked = false;
  bool _showCost = false;
  _ProductSort _sort = _ProductSort.codeAsc;
  String? _categoryFilter;
  StreamSubscription<void>? _catalogSub;

  bool get _isPicking => widget.onPick != null;
  bool get _canManage => PermissionService.canManageProducts;

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(() => setState(() {}));
    _catalogSub = ProductCatalogRefresh.instance.changes.listen((_) {
      if ((_unlocked || _isPicking) && mounted) _search();
    });
    _initAccess();
  }

  @override
  void dispose() {
    _catalogSub?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _initAccess() async {
    await AdvancedSettingsService.instance.load();
    if (mounted) {
      _showCost = AdvancedSettingsService.instance.current.showCostOnInput;
    }
    if (_isPicking) {
      setState(() {
        _checkingPassword = false;
        _unlocked = true;
      });
      await _loadCategories();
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
      await _loadCategories();
      _search();
      return;
    }
    setState(() => _checkingPassword = false);
  }

  Future<void> _loadCategories() async {
    try {
      await CategoryService.instance.ensureImportedFromProducts();
      final names = await CategoryService.instance.listNames();
      if (mounted) setState(() => _categories = names);
    } catch (_) {}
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
      AppToast.info(context, '密码错误');
    }
    return valid;
  }

  Future<void> _unlockAndSearch() async {
    final ok = await _promptPassword();
    if (!ok || !mounted) return;
    ProductPasswordService.instance.unlockSession();
    setState(() => _unlocked = true);
    await _loadCategories();
    _search();
  }

  void _rebuildDisplay() {
    var list = List<Product>.from(_products);
    if (_categoryFilter != null && _categoryFilter!.isNotEmpty) {
      list = list.where((p) => p.category == _categoryFilter).toList();
    }
    switch (_sort) {
      case _ProductSort.codeAsc:
        list.sort((a, b) => a.code.compareTo(b.code));
      case _ProductSort.codeDesc:
        list.sort((a, b) => b.code.compareTo(a.code));
      case _ProductSort.priceAsc:
        list.sort((a, b) => a.price.compareTo(b.price));
      case _ProductSort.priceDesc:
        list.sort((a, b) => b.price.compareTo(a.price));
      case _ProductSort.stockDesc:
        list.sort((a, b) => (b.stock ?? -1).compareTo(a.stock ?? -1));
    }
    _display = list;
  }

  Future<void> _search() async {
    if (!_unlocked && !_isPicking) return;
    if (!mounted) return;
    setState(() {
      _loading = true;
      _loadError = null;
    });
    final result = await runDbLoad(
      () => DatabaseService.instance.searchProducts(
        _searchCtrl.text,
        limit: 20000,
      ),
      fallback: <Product>[],
    );
    if (!mounted) return;
    setState(() {
      _products = result.data;
      _loadError = result.error;
      _loading = false;
    });
    _rebuildDisplay();
    if (mounted) setState(() {});
  }

  int get _totalStock =>
      _display.fold(0, (sum, p) => sum + (p.stock ?? 0));

  double get _totalAmount => _display.fold(
        0.0,
        (sum, p) => sum + p.price * (p.stock ?? 0),
      );

  Future<void> _openAdd() async {
    if (!_canManage) {
      _snack('团队成员不能添加商品');
      return;
    }
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const ProductEditScreen()),
    );
    if (saved == true) {
      await _loadCategories();
      _search();
    }
  }

  Future<void> _openEdit(Product p) async {
    if (_isPicking) {
      widget.onPick!(p);
      Navigator.pop(context);
      return;
    }
    if (!_canManage) {
      _snack('团队成员不能修改商品');
      return;
    }
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => ProductEditScreen(product: p)),
    );
    if (saved == true) _search();
  }

  Future<void> _adjustStock(Product p, int delta) async {
    if (!_canManage || p.id == null) return;
    final res = delta > 0
        ? await StockService.instance.stockIn(p, delta, remark: '列表快捷入库')
        : await StockService.instance.stockOut(p, -delta, remark: '列表快捷出库');
    if (!mounted) return;
    if (!res.ok) {
      _snack(res.message ?? '库存调整失败');
      return;
    }
    _afterStockChanged();
  }

  void _afterStockChanged() {
    _search();
  }

  Future<void> _editStock(Product p) async {
    if (!_canManage || p.id == null) return;
    final ctrl = TextEditingController(
      text: p.stock == null ? '' : '${p.stock}',
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('修改库存 · ${p.code}'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          autofocus: true,
          decoration: InputDecoration(
            labelText: '库存数量',
            hintText: p.stock == null ? '留空表示不启用库存' : null,
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    final text = ctrl.text.trim();
    if (text.isEmpty) {
      await DatabaseService.instance.updateProduct(p.copyWith(stock: null));
      ProductCatalogRefresh.instance.notifyChanged();
      CloudSettingsSyncService.instance.pushCatalogInBackground();
      _afterStockChanged();
      return;
    }

    final newStock = int.tryParse(text);
    if (newStock == null) {
      _snack('请输入有效数量');
      return;
    }

    final res = await StockService.instance.setStock(
      p,
      newStock,
      remark: '列表手动改库存',
    );
    if (!mounted) return;
    if (!res.ok) {
      _snack(res.message ?? '保存失败');
      return;
    }
    _afterStockChanged();
  }

  Future<void> _pickSort() async {
    final picked = await showModalBottomSheet<_ProductSort>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: _ProductSort.values
              .map(
                (s) => ListTile(
                  title: Text(s.label),
                  trailing: _sort == s
                      ? const Icon(Icons.check, color: Colors.blue)
                      : null,
                  onTap: () => Navigator.pop(ctx, s),
                ),
              )
              .toList(),
        ),
      ),
    );
    if (picked == null) return;
    setState(() => _sort = picked);
    _rebuildDisplay();
    setState(() {});
  }

  Future<void> _openCategories() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const CategoryManageScreen()),
    );
    await _loadCategories();
    _search();
  }

  void _snack(String msg) {
    AppToast.info(context, msg);
  }

  @override
  Widget build(BuildContext context) {
    if (_checkingPassword) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    if (!_unlocked && !_isPicking) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.lock_outline, size: 48, color: Colors.grey),
                const SizedBox(height: 16),
                const Text('商品列表已加密', style: TextStyle(fontSize: 16)),
                const SizedBox(height: 8),
                const Text('请输入价格单密码后查看',
                    style: TextStyle(color: Colors.grey)),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: _unlockAndSearch,
                  child: const Text('输入密码'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.embedded) const AppTabHeader(title: '我的商品'),
        _topToolRow(),
        _filterRow(),
        _summaryRow(),
        _tableHeader(),
        Expanded(child: _tableBody()),
      ],
    );

    if (widget.embedded) {
      return Scaffold(body: body);
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(_isPicking ? '选择商品' : '商品库'),
      ),
      body: body,
    );
  }

  Widget _topToolRow() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
      child: Row(
        children: [
          if (!_isPicking && _canManage)
            TextButton.icon(
              onPressed: _openAdd,
              icon: const Icon(Icons.add_circle_outline,
                  color: AppColors.toolbarButtonBlue, size: 22),
              label: const Text('新增', style: TextStyle(color: Colors.black87)),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 4),
              ),
            )
          else
            const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: _searchCtrl,
              autofocus: _isPicking,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: '输入关键词搜索货号',
                hintStyle: TextStyle(fontSize: 13, color: Colors.grey.shade500),
                isDense: true,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                prefixIcon: const Icon(Icons.search, size: 20),
                suffixIcon: _searchCtrl.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.clear, size: 18),
                        onPressed: () {
                          _searchCtrl.clear();
                          _search();
                        },
                      ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(4),
                  borderSide: BorderSide(color: Colors.grey.shade300),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(4),
                  borderSide: BorderSide(color: Colors.grey.shade300),
                ),
              ),
              onChanged: (_) => _search(),
              onSubmitted: (_) => _search(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _filterRow() {
    final catLabel = _categoryFilter ?? '全部分类';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        children: [
          OutlinedButton.icon(
            onPressed: _pickSort,
            icon: const Icon(Icons.swap_vert, size: 18),
            label: const Text('排序'),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              visualDensity: VisualDensity.compact,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                border: Border.all(color: Colors.grey.shade300),
                borderRadius: BorderRadius.circular(4),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String?>(
                  isExpanded: true,
                  value: _categories.contains(_categoryFilter)
                      ? _categoryFilter
                      : null,
                  hint: Text(catLabel, overflow: TextOverflow.ellipsis),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('全部分类'),
                    ),
                    ..._categories.map(
                      (c) => DropdownMenuItem<String?>(
                        value: c,
                        child: Text(c, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                  ],
                  onChanged: (v) {
                    setState(() => _categoryFilter = v);
                    _rebuildDisplay();
                    setState(() {});
                  },
                ),
              ),
            ),
          ),
          if (_categoryFilter != null)
            IconButton(
              icon: const Icon(Icons.cleaning_services_outlined,
                  color: AppColors.toolbarButtonBlue, size: 20),
              tooltip: '清除分类筛选',
              onPressed: () {
                setState(() => _categoryFilter = null);
                _rebuildDisplay();
                setState(() {});
              },
            ),
          OutlinedButton.icon(
            onPressed: _canManage ? _openCategories : null,
            icon: const Icon(Icons.edit_outlined, size: 16),
            label: const Text('分类'),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              visualDensity: VisualDensity.compact,
            ),
          ),
        ],
      ),
    );
  }

  Widget _summaryRow() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F8FA),
        border: Border.all(color: AppColors.tableBorder),
      ),
      child: Row(
        children: [
          Text('库存总数: $_totalStock',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
          const SizedBox(width: 24),
          Text(
            '总金额: ${Formatters.money(_totalAmount)}',
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          ),
        ],
      ),
    );
  }

  Widget _tableHeader() {
    return Container(
      margin: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      decoration: const BoxDecoration(
        color: AppColors.tableHeaderBg,
        border: Border(
          top: BorderSide(color: AppColors.tableBorder),
          left: BorderSide(color: AppColors.tableBorder),
          right: BorderSide(color: AppColors.tableBorder),
        ),
      ),
      height: 40,
      child: Row(
        children: [
          _hCell('', flex: 1, icon: Icons.list),
          _hCell('货号(${_display.length})', flex: 4),
          _hCell('单位', flex: 2),
          _hCell('价格', flex: 2),
          _hCell('库存', flex: 2),
          if (_showCost) _hCell('成本', flex: 2),
        ],
      ),
    );
  }

  Widget _hCell(String text, {required int flex, IconData? icon}) {
    return Expanded(
      flex: flex,
      child: Container(
        decoration: const BoxDecoration(
          border: Border(right: BorderSide(color: AppColors.tableBorder)),
        ),
        child: Center(
          child: icon != null
              ? Icon(icon, size: 18, color: const Color(0xFF555555))
              : Text(
                  text,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF333333),
                  ),
                ),
        ),
      ),
    );
  }

  Widget _tableBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_loadError != null) {
      return _emptyPane(_loadError!, onRetry: _search);
    }
    if (_display.isEmpty) {
      return _emptyPane(
        _isPicking ? '没有匹配的商品' : '暂无商品\n可点「新增」添加，或在「设置 → 同步云端数据」拉取',
        showAdd: !_isPicking && _canManage,
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      itemCount: _display.length,
      itemBuilder: (_, i) => _productRow(_display[i], i + 1),
    );
  }

  Widget _productRow(Product p, int index) {
    final stockText = p.stock == null ? '-' : '${p.stock}';
    final costText =
        p.cost == null ? '-' : Formatters.money(p.cost!);

    return Material(
      color: Colors.white,
      child: Container(
        decoration: const BoxDecoration(
          border: Border(
            left: BorderSide(color: AppColors.tableBorder),
            right: BorderSide(color: AppColors.tableBorder),
            bottom: BorderSide(color: AppColors.tableBorder),
          ),
        ),
        height: 44,
        child: Row(
          children: [
            _cell(
              flex: 1,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text('$index', style: const TextStyle(fontSize: 13)),
                  if (!_isPicking && _canManage) ...[
                    const SizedBox(width: 2),
                    GestureDetector(
                      onTap: () => _openEdit(p),
                      child: const Icon(Icons.edit_outlined,
                          size: 14, color: Colors.grey),
                    ),
                  ],
                ],
              ),
            ),
            _cell(
              flex: 4,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (!_isPicking && _canManage)
                    _roundBtn(
                      icon: Icons.remove,
                      color: Colors.grey.shade400,
                      onTap: () => _adjustStock(p, -1),
                    ),
                  Expanded(
                    child: GestureDetector(
                      onTap: () => _openEdit(p),
                      behavior: HitTestBehavior.opaque,
                      child: Text(
                        p.code,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                  if (!_isPicking && _canManage)
                    _roundBtn(
                      icon: Icons.add,
                      color: Colors.green,
                      onTap: () => _adjustStock(p, 1),
                    ),
                ],
              ),
            ),
            _cell(
              flex: 2,
              child: Text(
                p.unit ?? '件',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13),
              ),
            ),
            _cell(
              flex: 2,
              child: Text(
                Formatters.money(p.price),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13,
                  color: Colors.redAccent,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            _cell(
              flex: 2,
              child: GestureDetector(
                onTap: _canManage && !_isPicking ? () => _editStock(p) : null,
                behavior: HitTestBehavior.opaque,
                child: Text(
                  stockText,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    color: _canManage && !_isPicking
                        ? AppColors.toolbarButtonBlue
                        : null,
                    decoration: _canManage && !_isPicking
                        ? TextDecoration.underline
                        : null,
                  ),
                ),
              ),
            ),
            if (_showCost)
              _cell(
                flex: 2,
                child: Text(
                  costText,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 13, color: Colors.grey),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _cell({required int flex, required Widget child}) {
    return Expanded(
      flex: flex,
      child: Container(
        height: double.infinity,
        decoration: const BoxDecoration(
          border: Border(right: BorderSide(color: AppColors.tableBorder)),
        ),
        child: Center(child: child),
      ),
    );
  }

  Widget _roundBtn({
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 22,
        height: 22,
        margin: const EdgeInsets.symmetric(horizontal: 2),
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        child: Icon(icon, size: 14, color: Colors.white),
      ),
    );
  }

  Widget _emptyPane(String text, {bool showAdd = false, VoidCallback? onRetry}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(text,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.grey, height: 1.4)),
            if (onRetry != null) ...[
              const SizedBox(height: 16),
              FilledButton(onPressed: onRetry, child: const Text('重试')),
            ],
            if (showAdd) ...[
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _openAdd,
                icon: const Icon(Icons.add),
                label: const Text('新增商品'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
