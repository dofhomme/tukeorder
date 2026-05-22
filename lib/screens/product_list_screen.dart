import 'package:flutter/material.dart';

import '../models/product.dart';
import '../services/database_service.dart';
import '../utils/formatters.dart';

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

  @override
  void initState() {
    super.initState();
    _search();
  }

  Future<void> _search() async {
    setState(() => _loading = true);
    final list = await DatabaseService.instance
        .searchProducts(_searchCtrl.text, limit: 200);
    if (!mounted) return;
    setState(() {
      _products = list;
      _loading = false;
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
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
          if (_loading) const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: _products.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(32),
                      child: Text(
                        '没有商品数据\n请到"同步数据"页面拉取',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.grey),
                      ),
                    ),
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
                          '${p.unit != null ? '  /  单位: ${p.unit}' : ''}'
                          '${p.stock != null ? '  /  库存: ${p.stock}' : ''}',
                          style: const TextStyle(fontSize: 12),
                        ),
                        trailing: Text(
                          '¥${Formatters.money(p.price)}',
                          style: const TextStyle(
                              color: Colors.redAccent,
                              fontWeight: FontWeight.bold,
                              fontSize: 16),
                        ),
                        onTap: () {
                          if (widget.onPick != null) {
                            widget.onPick!(p);
                            Navigator.pop(context);
                          }
                        },
                      );
                    },
                  ),
          ),
        ],
    );

    if (widget.embedded) return list;
    return Scaffold(
      appBar: AppBar(
        title: Text(isPicking ? '选择商品' : '商品库'),
      ),
      body: list,
    );
  }
}
