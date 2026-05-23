import 'package:flutter/material.dart';

import '../models/customer.dart';
import '../services/customer_service.dart';
import '../services/permission_service.dart';
import '../utils/db_load_helper.dart';

/// 选择客户 / 搜索 / 新增（老板可改删）
class CustomerPickerDialog extends StatefulWidget {
  const CustomerPickerDialog({
    super.key,
    this.selected,
    this.allowManage = true,
  });

  final Customer? selected;

  /// 老板可新增、修改、删除；团队成员仅可选择
  final bool allowManage;

  static Future<Customer?> show(
    BuildContext context, {
    Customer? selected,
    bool allowManage = true,
  }) {
    return showDialog<Customer>(
      context: context,
      builder: (_) => CustomerPickerDialog(
        selected: selected,
        allowManage: allowManage,
      ),
    );
  }

  @override
  State<CustomerPickerDialog> createState() => _CustomerPickerDialogState();
}

class _CustomerPickerDialogState extends State<CustomerPickerDialog> {
  final _searchCtrl = TextEditingController();
  List<Customer> _all = [];
  List<Customer> _filtered = [];
  bool _loading = true;
  String? _loadError;

  bool get _canManage =>
      widget.allowManage && PermissionService.profile.isOwner;

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(_applyFilter);
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _loadError = null;
    });
    final result = await runDbLoad(
      CustomerService.instance.loadAll,
      fallback: <Customer>[],
    );
    if (!mounted) return;
    setState(() {
      _all = result.data;
      _loadError = result.error;
      _loading = false;
    });
    _applyFilter();
  }

  void _applyFilter() {
    setState(() {
      _filtered = CustomerService.instance.filter(_all, _searchCtrl.text);
    });
  }

  Future<({String name, String? phone})?> _editForm({
    required String title,
    String initialName = '',
    String initialPhone = '',
  }) async {
    final nameCtrl = TextEditingController(text: initialName);
    final phoneCtrl = TextEditingController(text: initialPhone);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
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
    if (ok != true || nameCtrl.text.trim().isEmpty) return null;
    return (name: nameCtrl.text, phone: phoneCtrl.text);
  }

  Future<void> _addNew() async {
    final data = await _editForm(title: '新增客户');
    if (data == null) return;
    final c = await CustomerService.instance.add(
      name: data.name,
      phone: data.phone,
    );
    await _load();
    if (!mounted) return;
    Navigator.pop(context, c);
  }

  Future<void> _editCustomer(Customer c) async {
    final data = await _editForm(
      title: '修改客户',
      initialName: c.name,
      initialPhone: c.phone ?? '',
    );
    if (data == null) return;
    final updated = await CustomerService.instance.update(
      id: c.id,
      name: data.name,
      phone: data.phone,
    );
    await _load();
    if (!mounted || updated == null) return;
    if (widget.selected?.id == c.id) {
      Navigator.pop(context, updated);
    }
  }

  Future<void> _deleteCustomer(Customer c) async {
    final del = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除客户？'),
        content: Text('确定删除「${c.name}」？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (del != true) return;
    await CustomerService.instance.remove(c.id);
    await _load();
    if (!mounted) return;
    if (widget.selected?.id == c.id) {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('选择客户'),
      content: SizedBox(
        width: 400,
        height: 400,
        child: Column(
          children: [
            TextField(
              controller: _searchCtrl,
              decoration: InputDecoration(
                hintText: '搜索客户名称或电话',
                prefixIcon: const Icon(Icons.search, size: 22),
                suffixIcon: _searchCtrl.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.clear, size: 20),
                        onPressed: () {
                          _searchCtrl.clear();
                        },
                      ),
                isDense: true,
                border: const OutlineInputBorder(),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(child: _buildList()),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('不选客户'),
        ),
        if (_canManage)
          TextButton.icon(
            onPressed: _addNew,
            icon: const Icon(Icons.person_add, size: 18),
            label: const Text('新增'),
          ),
      ],
    );
  }

  Widget _buildList() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_loadError != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_loadError!, style: const TextStyle(color: Colors.grey)),
            const SizedBox(height: 12),
            TextButton(onPressed: _load, child: const Text('重试')),
          ],
        ),
      );
    }
    if (_all.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_canManage ? '暂无客户，请新增' : '暂无客户'),
            if (_canManage) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _addNew,
                icon: const Icon(Icons.person_add),
                label: const Text('新增客户'),
              ),
            ],
          ],
        ),
      );
    }
    if (_filtered.isEmpty) {
      return const Center(child: Text('没有匹配的客户'));
    }
    return ListView.separated(
      itemCount: _filtered.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (_, i) {
        final c = _filtered[i];
        final selected = widget.selected?.id == c.id;
        return ListTile(
          dense: true,
          title: Text(c.name),
          subtitle: c.phone != null && c.phone!.isNotEmpty
              ? Text(c.phone!)
              : null,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_canManage) ...[
                IconButton(
                  icon: const Icon(Icons.edit_outlined, size: 20),
                  tooltip: '修改',
                  onPressed: () => _editCustomer(c),
                ),
                IconButton(
                  icon: const Icon(
                    Icons.delete_outline,
                    size: 20,
                    color: Colors.red,
                  ),
                  tooltip: '删除',
                  onPressed: () => _deleteCustomer(c),
                ),
              ],
              if (selected)
                const Padding(
                  padding: EdgeInsets.only(left: 4),
                  child: Icon(Icons.check, color: Colors.green, size: 22),
                ),
            ],
          ),
          onTap: () => Navigator.pop(context, c),
        );
      },
    );
  }
}
