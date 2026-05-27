import 'dart:async';

import 'package:flutter/material.dart';

import '../models/return_package.dart';
import '../services/auth_service.dart';
import '../services/data_change_notifier.dart';
import '../services/return_package_service.dart';
import '../services/return_package_sync_service.dart';
import '../utils/app_toast.dart';
import '../utils/chinese_date_picker.dart';
import '../utils/formatters.dart';
import 'return_package_edit_screen.dart';

/// 退包登记 · 列表页
///
/// - 顶部 chips 过滤：全部 / 待处理 / 已处理
/// - 搜索按 单号 / 货号 / 快递类型
/// - 多选删除 / 按时间段批量删除（移入回收站）
/// - 长按进入多选；点击进入详情
class ReturnPackageListScreen extends StatefulWidget {
  const ReturnPackageListScreen({super.key});

  @override
  State<ReturnPackageListScreen> createState() =>
      _ReturnPackageListScreenState();
}

class _ReturnPackageListScreenState extends State<ReturnPackageListScreen> {
  final _service = ReturnPackageService.instance;
  final _searchCtrl = TextEditingController();

  ReturnPackageFilter _filter = ReturnPackageFilter.all;
  bool _loading = true;
  List<ReturnPackage> _list = const [];
  Timer? _reloadDebounce;

  bool _selectMode = false;
  final Set<int> _selectedIds = {};

  @override
  void initState() {
    super.initState();
    _load();
    DataChangeNotifier.instance.returnPackages.addListener(_onChanged);
  }

  @override
  void dispose() {
    DataChangeNotifier.instance.returnPackages.removeListener(_onChanged);
    _reloadDebounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (!mounted) return;
    _reloadDebounce?.cancel();
    _reloadDebounce = Timer(const Duration(milliseconds: 300), () {
      if (mounted) _load();
    });
  }

  void _exitSelectMode() {
    setState(() {
      _selectMode = false;
      _selectedIds.clear();
    });
  }

  void _toggleSelect(int id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
      } else {
        _selectedIds.add(id);
      }
      if (_selectedIds.isEmpty) _selectMode = false;
    });
  }

  void _selectAllVisible() {
    setState(() {
      _selectedIds
        ..clear()
        ..addAll(_list.map((p) => p.id).whereType<int>());
    });
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      if (await AuthService.instance.isLoggedIn) {
        try {
          await ReturnPackageSyncService.instance.runFullSync();
        } catch (_) {
          // 同步失败仍展示本地缓存
        }
      }
      final list = await _service.list(
        filter: _filter,
        keyword: _searchCtrl.text,
      );
      if (!mounted) return;
      setState(() {
        _list = list;
        _loading = false;
        _selectedIds.removeWhere(
          (id) => !list.any((p) => p.id == id),
        );
        if (_selectedIds.isEmpty) _selectMode = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      AppToast.error(context, '加载失败：$e');
    }
  }

  Future<void> _create() async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const ReturnPackageEditScreen()),
    );
    if (saved == true) _load();
  }

  Future<void> _openDetail(ReturnPackage pkg) async {
    if (_selectMode) {
      if (pkg.id != null) _toggleSelect(pkg.id!);
      return;
    }
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ReturnPackageEditScreen(packageId: pkg.id),
      ),
    );
    if (changed == true) _load();
  }

  Future<void> _confirmDeleteOne(ReturnPackage pkg) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除退包登记？'),
        content: Text(
          '删除后将进入回收站，可在「我的 → 回收站」中恢复或永久删除。\n\n'
          '单号：${pkg.trackingNo}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true || pkg.id == null) return;
    final done = await _service.softDelete(pkg.id!);
    if (!mounted) return;
    if (done) {
      AppToast.success(context, '已移入回收站');
      _load();
    } else {
      AppToast.error(context, '删除失败');
    }
  }

  Future<void> _confirmDeleteSelected() async {
    if (_selectedIds.isEmpty) return;
    final n = _selectedIds.length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除所选退包？'),
        content: Text(
          '将 $n 条退包登记移入回收站，可在「我的 → 回收站」中恢复或永久删除。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final count = await _service.softDeleteMany(_selectedIds.toList());
    if (!mounted) return;
    if (count > 0) {
      AppToast.success(context, '已移入回收站 $count 条');
      _exitSelectMode();
      _load();
    } else {
      AppToast.error(context, '删除失败');
    }
  }

  Future<void> _deleteByDateRange() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final from = await showChineseDatePicker(
      context,
      helpText: '选择开始日期',
      initialDate: today.subtract(const Duration(days: 29)),
      lastDate: today,
    );
    if (from == null || !mounted) return;
    final to = await showChineseDatePicker(
      context,
      helpText: '选择结束日期',
      initialDate: today,
      firstDate: from,
      lastDate: today,
    );
    if (to == null || !mounted) return;

    final filterLabel = switch (_filter) {
      ReturnPackageFilter.pending => '（仅待处理）',
      ReturnPackageFilter.handled => '（仅已处理）',
      ReturnPackageFilter.all => '',
    };
    final count = await _service.countInDateRange(
      from: from,
      to: to,
      filter: _filter,
    );
    if (!mounted) return;
    if (count == 0) {
      AppToast.info(context, '该时间段内没有可删除的退包登记');
      return;
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('按时间删除退包？'),
        content: Text(
          '${Formatters.date(from)} 至 ${Formatters.date(to)}$filterLabel\n\n'
          '共 $count 条将移入回收站，可在「我的 → 回收站」中恢复或永久删除。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final deleted = await _service.softDeleteByDateRange(
      from: from,
      to: to,
      filter: _filter,
    );
    if (!mounted) return;
    if (deleted > 0) {
      AppToast.success(context, '已移入回收站 $deleted 条');
      _exitSelectMode();
      _load();
    } else {
      AppToast.error(context, '删除失败');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_selectMode ? '已选 ${_selectedIds.length} 条' : '退包登记'),
        leading: _selectMode
            ? IconButton(
                icon: const Icon(Icons.close),
                tooltip: '取消选择',
                onPressed: _exitSelectMode,
              )
            : null,
        actions: [
          if (_selectMode) ...[
            if (_list.isNotEmpty)
              TextButton(
                onPressed: _selectedIds.length == _list.length
                    ? _exitSelectMode
                    : _selectAllVisible,
                child: Text(
                  _selectedIds.length == _list.length ? '取消全选' : '全选',
                ),
              ),
            IconButton(
              tooltip: '删除所选',
              icon: const Icon(Icons.delete_outline),
              onPressed:
                  _selectedIds.isEmpty ? null : _confirmDeleteSelected,
            ),
          ] else ...[
            IconButton(
              tooltip: '多选删除',
              icon: const Icon(Icons.checklist),
              onPressed: _list.isEmpty
                  ? null
                  : () => setState(() => _selectMode = true),
            ),
            PopupMenuButton<String>(
              tooltip: '更多',
              onSelected: (v) {
                if (v == 'select') {
                  setState(() => _selectMode = true);
                } else if (v == 'by_date') {
                  _deleteByDateRange();
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'select',
                  child: ListTile(
                    leading: Icon(Icons.checklist),
                    title: Text('选择删除'),
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                  ),
                ),
                const PopupMenuItem(
                  value: 'by_date',
                  child: ListTile(
                    leading: Icon(Icons.date_range_outlined),
                    title: Text('按时间删除'),
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                  ),
                ),
              ],
            ),
            IconButton(
              tooltip: '新建退包登记',
              icon: const Icon(Icons.add),
              onPressed: _create,
            ),
          ],
        ],
      ),
      floatingActionButton: _selectMode
          ? null
          : FloatingActionButton.extended(
              onPressed: _create,
              icon: const Icon(Icons.add_box_outlined),
              label: const Text('新增登记'),
            ),
      body: Column(
        children: [
          _buildFilterBar(),
          const Divider(height: 1),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _list.isEmpty
                    ? _buildEmpty()
                    : RefreshIndicator(
                        onRefresh: _load,
                        child: ListView.separated(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          itemCount: _list.length,
                          separatorBuilder: (_, __) =>
                              const Divider(height: 1, indent: 16, endIndent: 16),
                          itemBuilder: (_, i) => _buildItem(_list[i]),
                        ),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      child: Column(
        children: [
          TextField(
            controller: _searchCtrl,
            decoration: InputDecoration(
              isDense: true,
              prefixIcon: const Icon(Icons.search, size: 20),
              hintText: '搜索快递单号 / 货号 / 快递类型',
              suffixIcon: _searchCtrl.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () {
                        _searchCtrl.clear();
                        _load();
                      },
                    ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onSubmitted: (_) => _load(),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _filterChip('全部', ReturnPackageFilter.all),
              const SizedBox(width: 8),
              _filterChip('待处理', ReturnPackageFilter.pending),
              const SizedBox(width: 8),
              _filterChip('已处理', ReturnPackageFilter.handled),
              const Spacer(),
              TextButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('刷新'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _filterChip(String label, ReturnPackageFilter v) {
    final active = _filter == v;
    return ChoiceChip(
      label: Text(label),
      selected: active,
      onSelected: (_) {
        setState(() => _filter = v);
        _load();
      },
    );
  }

  Widget _buildItem(ReturnPackage pkg) {
    final handled = pkg.isHandled;
    final id = pkg.id;
    final selected = id != null && _selectedIds.contains(id);
    final preview = pkg.items.isEmpty
        ? '（无明细）'
        : pkg.items
            .take(3)
            .map((e) => '${e.productCode}×${e.quantity}')
            .join('  ');
    final more = pkg.items.length > 3 ? ' …+${pkg.items.length - 3}' : '';

    return InkWell(
      onTap: () => _openDetail(pkg),
      onLongPress: () {
        if (id == null) return;
        if (!_selectMode) {
          setState(() {
            _selectMode = true;
            _selectedIds.add(id);
          });
        } else {
          _toggleSelect(id);
        }
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_selectMode && id != null)
              Checkbox(
                value: selected,
                onChanged: (_) => _toggleSelect(id),
              ),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(
                  left: _selectMode ? 0 : 8,
                  right: 8,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.local_shipping_outlined,
                          size: 18,
                          color: Colors.blue.shade700,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            pkg.carrier?.isNotEmpty == true
                                ? '${pkg.carrier}  ${pkg.trackingNo}'
                                : pkg.trackingNo,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 15,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$preview$more   ·  共 ${pkg.totalQuantity} 件 / ${pkg.packageCount} 包',
                      style: TextStyle(
                        color: Colors.grey.shade700,
                        fontSize: 13,
                      ),
                    ),
                    if (pkg.remark?.isNotEmpty == true) ...[
                      const SizedBox(height: 4),
                      Text(
                        '备注：${pkg.remark}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.grey.shade600,
                          fontSize: 12,
                        ),
                      ),
                    ],
                    const SizedBox(height: 6),
                    Text(
                      '${Formatters.dateTime(pkg.createdAt)}  ·  '
                      '${pkg.createdByName?.isNotEmpty == true ? pkg.createdByName : (pkg.createdByPhone ?? '我')}',
                      style: TextStyle(
                        color: Colors.grey.shade500,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (!_selectMode)
              PopupMenuButton<String>(
                icon: Icon(Icons.more_vert, color: Colors.grey.shade600),
                onSelected: (v) {
                  if (v == 'delete') _confirmDeleteOne(pkg);
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    value: 'delete',
                    child: ListTile(
                      leading: Icon(Icons.delete_outline, color: Colors.red),
                      title: Text('删除', style: TextStyle(color: Colors.red)),
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                    ),
                  ),
                ],
              ),
            if (!_selectMode) _StatusBadge(handled: handled),
          ],
        ),
      ),
    );
  }

  Widget _buildEmpty() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.inbox_outlined, size: 64, color: Colors.grey.shade300),
          const SizedBox(height: 12),
          Text(
            _filter == ReturnPackageFilter.handled
                ? '尚无已处理的退包记录'
                : (_filter == ReturnPackageFilter.pending
                    ? '没有待处理的退包'
                    : '还没有退包登记'),
            style: TextStyle(color: Colors.grey.shade600),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: _create,
            icon: const Icon(Icons.add),
            label: const Text('新建第一条登记'),
          ),
        ],
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.handled});
  final bool handled;

  @override
  Widget build(BuildContext context) {
    if (handled) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: const Color(0xFFE8F5E9),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFF66BB6A)),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.check_circle, size: 16, color: Color(0xFF2E7D32)),
            SizedBox(width: 4),
            Text(
              '已处理',
              style: TextStyle(
                color: Color(0xFF2E7D32),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF3E0),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFFFA726)),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.pending_outlined, size: 16, color: Color(0xFFE65100)),
          SizedBox(width: 4),
          Text(
            '待处理',
            style: TextStyle(
              color: Color(0xFFE65100),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
