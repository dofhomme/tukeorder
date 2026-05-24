import 'package:flutter/material.dart';

import '../models/product_category.dart';
import '../services/category_service.dart';
import '../services/database_service.dart';
import '../services/permission_service.dart';
import '../utils/db_load_helper.dart';

/// 管理商品分类：增删改，自动同步云端（老板）
class CategoryManageScreen extends StatefulWidget {
  const CategoryManageScreen({super.key});

  @override
  State<CategoryManageScreen> createState() => _CategoryManageScreenState();
}

class _CategoryManageScreenState extends State<CategoryManageScreen> {
  bool _loading = true;
  bool _busy = false;
  String? _loadError;
  List<ProductCategory> _list = [];

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _loadError = null;
    });
    final result = await runDbLoad(
      () async {
        await CategoryService.instance.ensureImportedFromProducts();
        return CategoryService.instance.listLocal();
      },
      fallback: <ProductCategory>[],
    );
    if (!mounted) return;
    setState(() {
      _list = result.data;
      _loadError = result.error;
      _loading = false;
    });
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _add() async {
    final name = await _promptName(title: '添加分类');
    if (name == null || name.isEmpty) return;
    setState(() => _busy = true);
    final r = await CategoryService.instance.add(name);
    if (!mounted) return;
    setState(() => _busy = false);
    _toast(r.ok ? '已添加${PermissionService.profile.isOwner ? '并同步' : ''}' : (r.error ?? '失败'));
    if (r.ok) await _reload();
  }

  Future<void> _edit(ProductCategory cat) async {
    final name = await _promptName(title: '修改分类', initial: cat.name);
    if (name == null || name.isEmpty || name == cat.name) return;
    setState(() => _busy = true);
    final r = await CategoryService.instance.update(cat, name);
    if (!mounted) return;
    setState(() => _busy = false);
    _toast(r.ok ? '已修改' : (r.error ?? '失败'));
    if (r.ok) await _reload();
  }

  Future<void> _delete(ProductCategory cat) async {
    final productCount =
        await DatabaseService.instance.countProductsInCategory(cat.name);

    if (!mounted) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除分类'),
        content: Text(
          productCount == 0
              ? '确定删除分类「${cat.name}」？将移入回收站，可在「我的 → 回收站」恢复。'
              : '有 $productCount 个商品使用此分类。\n\n确定删除「${cat.name}」？将移入回收站。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    setState(() => _busy = true);
    final r = await CategoryService.instance.delete(cat);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (r.ok) {
        _list = _list.where((c) => c.id != cat.id).toList();
      }
    });
    _toast(r.ok ? '已移入回收站' : (r.error ?? '失败'));
    if (r.ok) await _reload();
  }

  Future<String?> _promptName({required String title, String? initial}) async {
    final ctrl = TextEditingController(text: initial ?? '');
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: '输入分类名称'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    return result;
  }

  Future<void> _syncPull() async {
    setState(() => _busy = true);
    final r = await CategoryService.instance.pullFromCloud();
    if (!mounted) return;
    setState(() => _busy = false);
    _toast(r.ok ? '已同步 ${r.count} 个分类' : (r.error ?? '失败'));
    if (r.ok) await _reload();
  }

  Future<void> _syncUpload() async {
    setState(() => _busy = true);
    final r = await CategoryService.instance.uploadToCloud();
    if (!mounted) return;
    setState(() => _busy = false);
    _toast(r.ok ? '已上传 ${r.count} 个分类' : (r.error ?? '失败'));
    if (r.ok) await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final isOwner = PermissionService.profile.isOwner;
    return Scaffold(
      appBar: AppBar(
        title: const Text('分类管理'),
        actions: [
          if (isOwner)
            IconButton(
              icon: const Icon(Icons.cloud_upload_outlined),
              tooltip: '上传到云端',
              onPressed: _busy ? null : _syncUpload,
            ),
          IconButton(
            icon: const Icon(Icons.cloud_download_outlined),
            tooltip: '从云端拉取',
            onPressed: _busy ? null : _syncPull,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Stack(
              children: [
                _loadError != null
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _loadError!,
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.grey.shade600),
                            ),
                            const SizedBox(height: 16),
                            FilledButton(
                              onPressed: _reload,
                              child: const Text('重试'),
                            ),
                          ],
                        ),
                      )
                    : _list.isEmpty
                        ? Center(
                            child: Text(
                              '暂无分类\n点击右下角添加',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.grey.shade600),
                            ),
                          )
                        : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 88),
                        itemCount: _list.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (_, i) {
                          final c = _list[i];
                          return ListTile(
                            title: Text(c.name),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.edit_outlined),
                                  onPressed: _busy ? null : () => _edit(c),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline,
                                      color: Colors.red),
                                  onPressed: _busy ? null : () => _delete(c),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                if (_busy)
                  const ModalBarrier(dismissible: false, color: Colors.black12),
                if (_busy)
                  const Center(child: CircularProgressIndicator()),
              ],
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _busy ? null : _add,
        icon: const Icon(Icons.add),
        label: const Text('添加分类'),
      ),
    );
  }
}
