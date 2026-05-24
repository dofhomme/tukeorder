import 'package:flutter/material.dart';

import '../config/app_colors.dart';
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
  List<({Customer customer, String? subtitle})> _recent = [];
  bool _loading = true;
  String? _loadError;

  bool get _canManage =>
      widget.allowManage && PermissionService.canManageCustomers;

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
    final customersResult = await runDbLoad(
      CustomerService.instance.loadAll,
      fallback: <Customer>[],
    );
    final recentResult = await runDbLoad(
      () => CustomerService.instance.recentForPicker(limit: 12),
      fallback: <({Customer customer, String? subtitle})>[],
    );
    if (!mounted) return;
    setState(() {
      _all = customersResult.data;
      _recent = recentResult.data;
      _loadError = customersResult.error ?? recentResult.error;
      _loading = false;
    });
    _applyFilter();
  }

  void _applyFilter() {
    setState(() {
      _filtered = CustomerService.instance.filter(_all, _searchCtrl.text);
    });
  }

  Future<void> _selectCustomer(Customer c) async {
    await CustomerService.instance.markRecentUsed(c);
    if (!mounted) return;
    Navigator.pop(context, c);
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
    await CustomerService.instance.markRecentUsed(c);
    if (!mounted) return;
    Navigator.pop(context, c);
  }

  Future<void> _editCustomer(Customer c) async {
    final target = c.id.startsWith('recent:')
        ? await CustomerService.instance.ensureInLibrary(c)
        : c;
    final data = await _editForm(
      title: c.id.startsWith('recent:') ? '保存并修改客户' : '修改客户',
      initialName: target.name,
      initialPhone: target.phone ?? '',
    );
    if (data == null) return;
    final updated = await CustomerService.instance.update(
      id: target.id,
      name: data.name,
      phone: data.phone,
    );
    if (c.id.startsWith('recent:')) {
      await CustomerService.instance.hideFromRecentLists(
        name: c.name,
        phone: c.phone,
      );
    }
    await _load();
    if (!mounted || updated == null) return;
    if (widget.selected?.id == c.id || widget.selected?.id == target.id) {
      Navigator.pop(context, updated);
    }
  }

  Future<void> _saveRecentToLibrary(Customer c) async {
    final saved = await CustomerService.instance.ensureInLibrary(c);
    await CustomerService.instance.hideFromRecentLists(
      name: c.name,
      phone: c.phone,
    );
    await CustomerService.instance.markRecentUsed(saved);
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已保存客户「${saved.name}」')),
    );
  }

  Future<void> _deleteCustomer(Customer c) async {
    if (c.id.startsWith('recent:')) {
      final del = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('移除最近客户？'),
          content: Text(
            '「${c.name}」来自历史开单记录，尚未加入客户库。\n'
            '移除后不会再出现在最近列表（历史订单不受影响）。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('移除', style: TextStyle(color: Colors.red)),
            ),
          ],
        ),
      );
      if (del != true) return;
      await CustomerService.instance.hideFromRecentLists(
        name: c.name,
        phone: c.phone,
      );
      await _load();
      return;
    }

    final del = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除客户？'),
        content: const Text('确定删除该客户？将移入回收站，可在「我的 → 回收站」恢复或永久删除。'),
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
    final screenW = MediaQuery.sizeOf(context).width;
    final screenH = MediaQuery.sizeOf(context).height;
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      title: const Text('选择客户'),
      content: SizedBox(
        width: screenW > 480 ? 400 : screenW - 40,
        height: (screenH * 0.55).clamp(320.0, 440.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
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
                        onPressed: _searchCtrl.clear,
                      ),
                isDense: true,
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
    if (_loadError != null && _all.isEmpty && _recent.isEmpty) {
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

    final searching = _searchCtrl.text.trim().isNotEmpty;
    if (searching) {
      if (_filtered.isEmpty) {
        return const Center(child: Text('没有匹配的客户'));
      }
      return ListView.separated(
        itemCount: _filtered.length,
        separatorBuilder: (_, __) => const Divider(height: 1),
        itemBuilder: (_, i) => _buildCustomerTile(_filtered[i]),
      );
    }

    if (_recent.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _canManage ? '暂无客户，请搜索或新增' : '暂无客户，请搜索',
              style: TextStyle(color: Colors.grey.shade700),
            ),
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

    return ListView(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 6),
          child: Row(
            children: [
              Container(
                width: 3,
                height: 14,
                decoration: BoxDecoration(
                  color: AppColors.toolbarButtonBlue,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '最近客户',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Colors.grey.shade700,
                ),
              ),
            ],
          ),
        ),
        ..._recent.map((entry) {
          final c = entry.customer;
          return Column(
            key: ValueKey('recent_${c.id}_${c.name}_${c.phone}'),
            children: [
              _buildCustomerTile(
                c,
                subtitleSuffix: entry.subtitle,
              ),
              const Divider(height: 1),
            ],
          );
        }),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
          child: Text(
            '输入关键词搜索更多客户',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
          ),
        ),
      ],
    );
  }

  Widget _buildCustomerTile(
    Customer c, {
    String? subtitleSuffix,
  }) {
    final svc = CustomerService.instance;
    final selected = svc.isSameCustomer(widget.selected, c);
    final isRecent = c.id.startsWith('recent:');
    final canManage = _canManage;

    final phone = (c.phone != null && c.phone!.isNotEmpty) ? c.phone! : null;
    final metaParts = <String>[
      if (phone != null) phone,
      if (isRecent) '历史开单',
    ];

    return InkWell(
      onTap: () => _selectCustomer(c),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: AppColors.toolbarBlue.withValues(alpha: 0.12),
              child: Text(
                c.name.isNotEmpty ? c.name.substring(0, 1) : '?',
                style: const TextStyle(
                  color: AppColors.toolbarBlue,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    c.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (metaParts.isNotEmpty || subtitleSuffix != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Row(
                        children: [
                          if (metaParts.isNotEmpty)
                            Expanded(
                              child: Text(
                                metaParts.join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.grey.shade600,
                                ),
                              ),
                            ),
                          if (subtitleSuffix != null) ...[
                            if (metaParts.isNotEmpty) const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                subtitleSuffix,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.right,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: Colors.grey.shade500,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
              ),
            ),
            if (canManage)
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert, size: 20),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                onSelected: (action) {
                  switch (action) {
                    case 'save':
                      _saveRecentToLibrary(c);
                    case 'edit':
                      _editCustomer(c);
                    case 'delete':
                      _deleteCustomer(c);
                  }
                },
                itemBuilder: (ctx) => [
                  if (isRecent)
                    const PopupMenuItem(
                      value: 'save',
                      child: Text('保存到客户库'),
                    ),
                  PopupMenuItem(
                    value: 'edit',
                    child: Text(isRecent ? '保存并修改' : '修改'),
                  ),
                  const PopupMenuItem(
                    value: 'delete',
                    child: Text('删除', style: TextStyle(color: Colors.red)),
                  ),
                ],
              )
            else if (selected)
              const Icon(Icons.check, color: Colors.green, size: 22),
            if (canManage && selected)
              const Padding(
                padding: EdgeInsets.only(left: 2),
                child: Icon(Icons.check, color: Colors.green, size: 20),
              ),
          ],
        ),
      ),
    );
  }
}
