import 'package:flutter/material.dart';

import '../models/customer.dart';
import '../services/customer_service.dart';

/// 选择客户 / 新增客户
class CustomerPickerDialog extends StatefulWidget {
  const CustomerPickerDialog({super.key, this.selected, this.allowAdd = true});

  final Customer? selected;
  final bool allowAdd;

  static Future<Customer?> show(
    BuildContext context, {
    Customer? selected,
    bool allowAdd = true,
  }) {
    return showDialog<Customer>(
      context: context,
      builder: (_) => CustomerPickerDialog(selected: selected, allowAdd: allowAdd),
    );
  }

  @override
  State<CustomerPickerDialog> createState() => _CustomerPickerDialogState();
}

class _CustomerPickerDialogState extends State<CustomerPickerDialog> {
  List<Customer> _list = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await CustomerService.instance.loadAll();
    if (!mounted) return;
    setState(() {
      _list = list;
      _loading = false;
    });
  }

  Future<void> _addNew() async {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('新增客户'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: '客户名称 *'),
              autofocus: true,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: '电话（可选）'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (ok != true || nameCtrl.text.trim().isEmpty) return;
    final c = await CustomerService.instance.add(
      name: nameCtrl.text,
      phone: phoneCtrl.text,
    );
    await _load();
    if (!mounted) return;
    Navigator.pop(context, c);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('选择客户'),
      content: SizedBox(
        width: 360,
        height: 320,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _list.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(widget.allowAdd ? '暂无客户，请新增' : '暂无客户'),
                        if (widget.allowAdd) ...[
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            onPressed: _addNew,
                            icon: const Icon(Icons.person_add),
                            label: const Text('新增客户'),
                          ),
                        ],
                      ],
                    ),
                  )
                : ListView.separated(
                    itemCount: _list.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final c = _list[i];
                      final selected = widget.selected?.id == c.id;
                      return ListTile(
                        dense: true,
                        title: Text(c.name),
                        subtitle: c.phone != null ? Text(c.phone!) : null,
                        trailing: selected
                            ? const Icon(Icons.check, color: Colors.green)
                            : null,
                        onTap: () => Navigator.pop(context, c),
                        onLongPress: widget.allowAdd
                            ? () async {
                          final del = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('删除客户？'),
                              content: Text(c.name),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx, false),
                                  child: const Text('取消'),
                                ),
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx, true),
                                  child: const Text('删除'),
                                ),
                              ],
                            ),
                          );
                          if (del == true) {
                            await CustomerService.instance.remove(c.id);
                            await _load();
                          }
                        }
                            : null,
                      );
                    },
                  ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('不选客户'),
        ),
        if (widget.allowAdd)
          TextButton.icon(
            onPressed: _addNew,
            icon: const Icon(Icons.person_add, size: 18),
            label: const Text('新增'),
          ),
      ],
    );
  }
}
