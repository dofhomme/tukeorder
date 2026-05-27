import 'package:flutter/material.dart';

import '../config/app_colors.dart';
import '../models/customer.dart';
import '../services/app_prefs_sync_service.dart';
import '../services/auth_service.dart';
import '../services/customer_service.dart';
import '../services/permission_service.dart';
import '../utils/app_toast.dart';
import '../utils/db_load_helper.dart';

/// 客户管理：新增、修改、删除（变更后自动同步云端）
class CustomerManageScreen extends StatefulWidget {
  const CustomerManageScreen({super.key});

  @override
  State<CustomerManageScreen> createState() => _CustomerManageScreenState();
}

class _CustomerManageScreenState extends State<CustomerManageScreen> {
  final _searchCtrl = TextEditingController();
  List<Customer> _all = [];
  List<Customer> _display = [];
  bool _loading = true;
  String? _loadError;
  String? _syncHint;

  bool get _canManage => PermissionService.canManageCustomers;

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

  Future<void> _load({bool pullCloud = true}) async {
    setState(() {
      _loading = true;
      _loadError = null;
      _syncHint = null;
    });
    if (pullCloud && await AuthService.instance.isLoggedIn) {
      final sync = await AppPrefsSyncService.instance.syncCustomersFromCloud();
      if (!mounted) return;
      if (!sync.ok) {
        setState(() {
          _syncHint = '云端同步失败：${sync.error ?? "请检查网络"}';
        });
      } else if (sync.count > 0) {
        setState(() {
          _syncHint = '已从云端同步 ${sync.count} 位客户';
        });
      }
    }
    var result = await runDbLoad(
      CustomerService.instance.loadAll,
      fallback: <Customer>[],
    );
    if (!mounted) return;

    var recovered = 0;
    if (result.data.isEmpty) {
      recovered = await CustomerService.instance.importUniqueFromOrders();
      if (recovered > 0) {
        result = await runDbLoad(
          CustomerService.instance.loadAll,
          fallback: <Customer>[],
        );
        if (!mounted) return;
        setState(() {
          _syncHint = '已从历史订单恢复 $recovered 位客户';
        });
      }
    }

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
      _display = CustomerService.instance.filter(_all, _searchCtrl.text);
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
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (ok != true || nameCtrl.text.trim().isEmpty) return null;
    return (name: nameCtrl.text, phone: phoneCtrl.text);
  }

  Future<void> _add() async {
    if (!_canManage) return;
    final data = await _editForm(title: '新增客户');
    if (data == null) return;
    await CustomerService.instance.add(name: data.name, phone: data.phone);
    if (!mounted) return;
    AppToast.info(context, '已添加，正在同步云端');
    await _load(pullCloud: false);
  }

  Future<void> _edit(Customer c) async {
    if (!_canManage) return;
    final data = await _editForm(
      title: '修改客户',
      initialName: c.name,
      initialPhone: c.phone ?? '',
    );
    if (data == null) return;
    await CustomerService.instance.update(
      id: c.id,
      name: data.name,
      phone: data.phone,
    );
    if (!mounted) return;
    AppToast.info(context, '已保存，正在同步云端');
    await _load(pullCloud: false);
  }

  Future<void> _delete(Customer c) async {
    if (!_canManage) return;
    final del = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除客户？'),
        content: Text('确定删除「${c.name}」？将移入回收站。'),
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
    if (!mounted) return;
    AppToast.info(context, '已删除，正在同步云端');
    await _load(pullCloud: false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('客户管理'),
        actions: [
          if (_canManage)
            IconButton(
              tooltip: '新增客户',
              onPressed: _add,
              icon: const Icon(Icons.person_add_outlined),
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: TextField(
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
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Row(
              children: [
                Text(
                  '共 ${_display.length} 位客户',
                  style: TextStyle(fontSize: 13, color: Colors.grey.shade700),
                ),
                const Spacer(),
                IconButton(
                  tooltip: '从云端刷新',
                  onPressed: _loading ? null : () => _load(),
                  icon: const Icon(Icons.cloud_download_outlined, size: 20),
                ),
                if (_canManage)
                  Text(
                    '变更后自动同步云端',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
                  ),
              ],
            ),
          ),
          if (_syncHint != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  _syncHint!,
                  style: TextStyle(
                    fontSize: 12,
                    color: _syncHint!.contains('失败')
                        ? Colors.orange.shade800
                        : Colors.green.shade700,
                  ),
                ),
              ),
            ),
          Expanded(child: _buildList()),
        ],
      ),
      floatingActionButton: _canManage
          ? FloatingActionButton(
              onPressed: _add,
              child: const Icon(Icons.add),
            )
          : null,
    );
  }

  Widget _buildList() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_loadError != null && _display.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_loadError!, style: const TextStyle(color: Colors.grey)),
            const SizedBox(height: 12),
            FilledButton(onPressed: _load, child: const Text('重试')),
          ],
        ),
      );
    }
    if (_display.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _canManage ? '暂无客户，点右下角添加' : '暂无客户',
              style: TextStyle(color: Colors.grey.shade700),
            ),
            if (_canManage) ...[
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _add,
                icon: const Icon(Icons.person_add),
                label: const Text('新增客户'),
              ),
            ],
          ],
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 80),
      itemCount: _display.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (_, i) {
        final c = _display[i];
        final phone =
            (c.phone != null && c.phone!.isNotEmpty) ? c.phone! : null;
        return ListTile(
          leading: CircleAvatar(
            backgroundColor: AppColors.toolbarBlue.withValues(alpha: 0.12),
            child: Text(
              c.name.isNotEmpty ? c.name.substring(0, 1) : '?',
              style: const TextStyle(
                color: AppColors.toolbarBlue,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          title: Text(c.name),
          subtitle: phone != null ? Text(phone) : null,
          trailing: _canManage
              ? PopupMenuButton<String>(
                  onSelected: (action) {
                    switch (action) {
                      case 'edit':
                        _edit(c);
                      case 'delete':
                        _delete(c);
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'edit', child: Text('修改')),
                    PopupMenuItem(
                      value: 'delete',
                      child: Text('删除', style: TextStyle(color: Colors.red)),
                    ),
                  ],
                )
              : null,
          onTap: _canManage ? () => _edit(c) : null,
        );
      },
    );
  }
}
