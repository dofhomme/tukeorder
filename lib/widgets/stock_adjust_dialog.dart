import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/product.dart';
import '../services/database_service.dart';
import '../services/stock_service.dart';
import '../utils/db_load_helper.dart';

/// 入库 / 出库对话框
class StockAdjustDialog extends StatefulWidget {
  const StockAdjustDialog({
    super.key,
    required this.stockIn,
    this.initialKeyword,
  });

  final bool stockIn;
  final String? initialKeyword;

  static Future<bool> show(
    BuildContext context, {
    required bool stockIn,
    String? initialKeyword,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StockAdjustDialog(
        stockIn: stockIn,
        initialKeyword: initialKeyword,
      ),
    );
    return ok == true;
  }

  @override
  State<StockAdjustDialog> createState() => _StockAdjustDialogState();
}

class _StockAdjustDialogState extends State<StockAdjustDialog> {
  final _searchCtrl = TextEditingController();
  final _qtyCtrl = TextEditingController(text: '1');
  final _remarkCtrl = TextEditingController();

  List<Product> _products = [];
  Product? _selected;
  bool _loading = true;
  bool _submitting = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    if (widget.initialKeyword != null &&
        widget.initialKeyword!.trim().isNotEmpty) {
      _searchCtrl.text = widget.initialKeyword!.trim();
    }
    _search();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _qtyCtrl.dispose();
    _remarkCtrl.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    final result = await runDbLoad(
      () => DatabaseService.instance.searchProducts(
        _searchCtrl.text,
        limit: 80,
      ),
      fallback: <Product>[],
    );
    if (!mounted) return;
    setState(() {
      _products = result.data;
      _loadError = result.error;
      _loading = false;
      if (_selected != null &&
          !_products.any((p) => p.id == _selected!.id)) {
        _selected = null;
      }
    });
  }

  Future<void> _submit() async {
    if (_selected == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先选择商品')),
      );
      return;
    }
    final qty = int.tryParse(_qtyCtrl.text.trim());
    if (qty == null || qty <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请输入有效数量')),
      );
      return;
    }

    setState(() => _submitting = true);
    final remark = _remarkCtrl.text.trim();
    final res = widget.stockIn
        ? await StockService.instance.stockIn(
            _selected!,
            qty,
            remark: remark.isEmpty ? null : remark,
          )
        : await StockService.instance.stockOut(
            _selected!,
            qty,
            remark: remark.isEmpty ? null : remark,
          );
    if (!mounted) return;
    setState(() => _submitting = false);

    if (!res.ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(res.message ?? '操作失败')),
      );
      return;
    }

    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.stockIn ? '商品入库' : '商品出库';
    final color = widget.stockIn ? Colors.green : Colors.orange;

    return AlertDialog(
      title: Row(
        children: [
          Icon(
            widget.stockIn ? Icons.move_to_inbox : Icons.outbox,
            color: color,
          ),
          const SizedBox(width: 8),
          Text(title),
        ],
      ),
      content: SizedBox(
        width: 400,
        height: 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _searchCtrl,
              decoration: InputDecoration(
                hintText: '搜索货号 / 品名',
                prefixIcon: const Icon(Icons.search, size: 22),
                isDense: true,
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.search),
                  onPressed: _search,
                ),
              ),
              onSubmitted: (_) => _search(),
            ),
            const SizedBox(height: 8),
            Expanded(child: _buildProductList()),
            if (_selected != null) ...[
              const Divider(height: 16),
              Text(
                '已选：${_selected!.name}（${_selected!.code}）'
                '${_selected!.stock != null ? '  库存 ${_selected!.stock}' : '  库存未设'}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _qtyCtrl,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: widget.stockIn ? '入库数量' : '出库数量',
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _remarkCtrl,
                decoration: const InputDecoration(
                  labelText: '备注（可选）',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _submitting || _selected == null ? null : _submit,
          child: _submitting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(widget.stockIn ? '确认入库' : '确认出库'),
        ),
      ],
    );
  }

  Widget _buildProductList() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_loadError != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_loadError!, style: const TextStyle(color: Colors.grey)),
            TextButton(onPressed: _search, child: const Text('重试')),
          ],
        ),
      );
    }
    if (_products.isEmpty) {
      return const Center(child: Text('未找到商品，请先在「我的商品」中添加'));
    }
    return ListView.separated(
      itemCount: _products.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (_, i) {
        final p = _products[i];
        final selected = _selected?.id == p.id;
        return ListTile(
          dense: true,
          selected: selected,
          title: Text(p.name),
          subtitle: Text(
            '${p.code}'
            '${p.unit != null && p.unit!.isNotEmpty ? ' · ${p.unit}' : ''}'
            '${p.stock != null ? ' · 库存 ${p.stock}' : ''}',
          ),
          trailing: selected
              ? const Icon(Icons.check_circle, color: Colors.green, size: 22)
              : null,
          onTap: () => setState(() => _selected = p),
        );
      },
    );
  }
}
