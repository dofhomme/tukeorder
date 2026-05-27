import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/return_package.dart';
import '../services/return_package_service.dart';
import '../utils/app_toast.dart';
import '../utils/formatters.dart';

/// 退包登记 · 新建 / 编辑 / 详情
///
/// - 未处理：所有字段可编辑，底部「保存」+ 绿色「标记已处理 ✓」
/// - 已处理：顶部绿色横幅，所有字段只读，无标记按钮
class ReturnPackageEditScreen extends StatefulWidget {
  const ReturnPackageEditScreen({super.key, this.packageId});

  /// 为 null 时是新建
  final int? packageId;

  @override
  State<ReturnPackageEditScreen> createState() =>
      _ReturnPackageEditScreenState();
}

class _ReturnPackageEditScreenState extends State<ReturnPackageEditScreen> {
  final _service = ReturnPackageService.instance;
  final _formKey = GlobalKey<FormState>();

  final _trackingCtrl = TextEditingController();
  final _carrierCtrl = TextEditingController();
  final _packageCountCtrl = TextEditingController(text: '1');
  final _remarkCtrl = TextEditingController();
  final List<_ItemRow> _itemRows = [];

  ReturnPackage? _original;
  bool _loading = false;
  bool _saving = false;

  bool get _isEdit => widget.packageId != null;
  bool get _isHandled => _original?.isHandled == true;
  bool get _readOnly => _isHandled;

  @override
  void initState() {
    super.initState();
    if (_isEdit) {
      _load();
    } else {
      _itemRows.add(_ItemRow());
    }
  }

  @override
  void dispose() {
    _trackingCtrl.dispose();
    _carrierCtrl.dispose();
    _packageCountCtrl.dispose();
    _remarkCtrl.dispose();
    for (final r in _itemRows) {
      r.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final pkg = await _service.getById(widget.packageId!);
      if (!mounted) return;
      if (pkg == null) {
        AppToast.error(context, '记录不存在或已删除');
        Navigator.pop(context);
        return;
      }
      _original = pkg;
      _trackingCtrl.text = pkg.trackingNo;
      _carrierCtrl.text = pkg.carrier ?? '';
      _packageCountCtrl.text = pkg.packageCount.toString();
      _remarkCtrl.text = pkg.remark ?? '';
      _itemRows
        ..clear()
        ..addAll(pkg.items.map((it) => _ItemRow(
              code: it.productCode,
              qty: it.quantity,
              name: it.productName,
            )));
      if (_itemRows.isEmpty) _itemRows.add(_ItemRow());
      setState(() => _loading = false);
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      AppToast.error(context, '加载失败：$e');
    }
  }

  List<ReturnPackageItem> _collectItems() => _itemRows
      .map((r) => ReturnPackageItem(
            productCode: r.codeCtrl.text.trim(),
            quantity: int.tryParse(r.qtyCtrl.text.trim()) ?? 0,
            productName:
                r.nameCtrl.text.trim().isEmpty ? null : r.nameCtrl.text.trim(),
          ))
      .where((e) => e.productCode.isNotEmpty && e.quantity > 0)
      .toList();

  Future<void> _save({bool markHandled = false}) async {
    if (_readOnly) {
      AppToast.warn(context, '已处理的记录不能再修改');
      return;
    }
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final items = _collectItems();
    if (items.isEmpty) {
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('未填写任何货号'),
          content: const Text('当前没有有效的「货号+件数」明细，是否仍要保存？'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('继续填写'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('仍要保存'),
            ),
          ],
        ),
      );
      if (go != true) return;
    }

    setState(() => _saving = true);
    try {
      final tracking = _trackingCtrl.text.trim();
      final carrier = _carrierCtrl.text.trim();
      final pkgCount = int.tryParse(_packageCountCtrl.text.trim()) ?? 1;
      final remark = _remarkCtrl.text.trim();

      int? id = _original?.id;
      if (id == null) {
        id = await _service.create(
          trackingNo: tracking,
          carrier: carrier,
          packageCount: pkgCount,
          items: items,
          remark: remark,
        );
      } else {
        final next = _original!.copyWith(
          trackingNo: tracking,
          carrier: carrier.isEmpty ? null : carrier,
          packageCount: pkgCount,
          items: items,
          remark: remark.isEmpty ? null : remark,
        );
        final ok = await _service.update(next);
        if (!ok) {
          if (!mounted) return;
          setState(() => _saving = false);
          AppToast.error(context, '更新失败：已处理或不存在');
          return;
        }
      }

      if (markHandled && id > 0) {
        await _service.markHandled(id);
      }

      if (!mounted) return;
      AppToast.success(
        context,
        markHandled ? '已保存并标记为「已处理」' : '已保存',
      );
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      AppToast.error(context, '保存失败：$e');
    }
  }

  Future<void> _markHandledOnly() async {
    if (!_isEdit || _original == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('标记为已处理？'),
        content: const Text(
          '标记后该记录将变为只读，不能再修改字段，但仍可删除入回收站。\n确认现在标记吗？',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF2E7D32),
            ),
            child: const Text('确认已处理'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    // 先保存当前修改，再打勾
    await _save(markHandled: true);
  }

  Future<void> _confirmDelete() async {
    if (_original?.id == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除退包登记？'),
        content: const Text('删除后将进入回收站，可在「我的 → 回收站」中恢复或永久删除。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final done = await _service.softDelete(_original!.id!);
    if (!mounted) return;
    if (done) {
      AppToast.success(context, '已移入回收站');
      Navigator.pop(context, true);
    } else {
      AppToast.error(context, '删除失败');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit ? '退包登记详情' : '新建退包登记'),
        actions: [
          if (_isEdit)
            IconButton(
              tooltip: '删除（入回收站）',
              icon: const Icon(Icons.delete_outline),
              onPressed: _saving ? null : _confirmDelete,
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                if (_isHandled) _buildHandledBanner(),
                Expanded(
                  child: Form(
                    key: _formKey,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
                      children: [
                        _buildTrackingField(),
                        const SizedBox(height: 12),
                        _buildCarrierField(),
                        const SizedBox(height: 12),
                        _buildPackageCountField(),
                        const SizedBox(height: 16),
                        _buildItemsSection(),
                        const SizedBox(height: 16),
                        _buildRemarkField(),
                        if (_isEdit && _original != null) ...[
                          const SizedBox(height: 16),
                          _buildMetaInfo(),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
      bottomNavigationBar: _buildBottomBar(),
    );
  }

  Widget _buildHandledBanner() {
    final at = _original?.handledAt;
    return Container(
      width: double.infinity,
      color: const Color(0xFFE8F5E9),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          const Icon(Icons.check_circle, color: Color(0xFF2E7D32), size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              at != null
                  ? '已处理 · ${Formatters.dateTime(at)}（记录已锁定不可修改）'
                  : '已处理（记录已锁定不可修改）',
              style: const TextStyle(
                color: Color(0xFF2E7D32),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTrackingField() {
    return TextFormField(
      controller: _trackingCtrl,
      enabled: !_readOnly,
      decoration: const InputDecoration(
        labelText: '快递单号 *',
        hintText: '请输入或粘贴运单号',
        prefixIcon: Icon(Icons.confirmation_number_outlined),
        border: OutlineInputBorder(),
      ),
      validator: (v) =>
          (v == null || v.trim().isEmpty) ? '请输入快递单号' : null,
    );
  }

  Widget _buildCarrierField() {
    return Autocomplete<String>(
      initialValue: TextEditingValue(text: _carrierCtrl.text),
      optionsBuilder: (TextEditingValue value) {
        if (_readOnly) return const Iterable<String>.empty();
        final input = value.text.trim();
        if (input.isEmpty) return ReturnPackageService.carrierOptions;
        return ReturnPackageService.carrierOptions
            .where((e) => e.contains(input));
      },
      fieldViewBuilder: (ctx, controller, focusNode, onSubmitted) {
        // 同步 controller -> _carrierCtrl
        controller.addListener(() {
          _carrierCtrl.text = controller.text;
        });
        controller.text = _carrierCtrl.text;
        return TextFormField(
          controller: controller,
          focusNode: focusNode,
          enabled: !_readOnly,
          decoration: const InputDecoration(
            labelText: '快递类型',
            hintText: '选择或自定义快递公司',
            prefixIcon: Icon(Icons.local_shipping_outlined),
            border: OutlineInputBorder(),
          ),
        );
      },
      onSelected: (v) => _carrierCtrl.text = v,
    );
  }

  Widget _buildPackageCountField() {
    return TextFormField(
      controller: _packageCountCtrl,
      enabled: !_readOnly,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      decoration: const InputDecoration(
        labelText: '包裹数量',
        prefixIcon: Icon(Icons.inventory_2_outlined),
        border: OutlineInputBorder(),
      ),
      validator: (v) {
        final n = int.tryParse((v ?? '').trim());
        if (n == null || n <= 0) return '请填写有效的包裹数';
        return null;
      },
    );
  }

  Widget _buildItemsSection() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.shopping_bag_outlined, size: 18),
              const SizedBox(width: 6),
              const Text(
                '货号 + 件数明细',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const Spacer(),
              if (!_readOnly)
                TextButton.icon(
                  onPressed: () {
                    setState(() => _itemRows.add(_ItemRow()));
                  },
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('添加一行'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          ..._itemRows.asMap().entries.map((entry) {
            final i = entry.key;
            final r = entry.value;
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    flex: 5,
                    child: TextField(
                      controller: r.codeCtrl,
                      enabled: !_readOnly,
                      decoration: const InputDecoration(
                        labelText: '货号',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    flex: 5,
                    child: TextField(
                      controller: r.nameCtrl,
                      enabled: !_readOnly,
                      decoration: const InputDecoration(
                        labelText: '品名（可选）',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: r.qtyCtrl,
                      enabled: !_readOnly,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: '件数',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  if (!_readOnly)
                    IconButton(
                      icon: Icon(
                        Icons.remove_circle_outline,
                        color: Colors.red.shade400,
                      ),
                      tooltip: '删除此行',
                      onPressed: () {
                        setState(() {
                          r.dispose();
                          _itemRows.removeAt(i);
                          if (_itemRows.isEmpty) _itemRows.add(_ItemRow());
                        });
                      },
                    )
                  else
                    const SizedBox(width: 8),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildRemarkField() {
    return TextFormField(
      controller: _remarkCtrl,
      enabled: !_readOnly,
      maxLines: 3,
      decoration: const InputDecoration(
        labelText: '备注',
        hintText: '例如：包裹完好 / 件数缺失 / 已通知客户重发等',
        border: OutlineInputBorder(),
        alignLabelWithHint: true,
      ),
    );
  }

  Widget _buildMetaInfo() {
    final p = _original!;
    final by = p.createdByName?.isNotEmpty == true
        ? p.createdByName!
        : (p.createdByPhone ?? '我');
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.grey.shade100,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '登记时间：${Formatters.dateTime(p.createdAt)}',
            style: const TextStyle(fontSize: 12),
          ),
          const SizedBox(height: 4),
          Text(
            '登记人：$by',
            style: const TextStyle(fontSize: 12),
          ),
          if (p.handledAt != null) ...[
            const SizedBox(height: 4),
            Text(
              '处理时间：${Formatters.dateTime(p.handledAt!)}',
              style: const TextStyle(
                fontSize: 12,
                color: Color(0xFF2E7D32),
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBottomBar() {
    if (_readOnly) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _saving ? null : () => Navigator.pop(context),
                  icon: const Icon(Icons.arrow_back),
                  label: const Text('返回'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _saving ? null : _confirmDelete,
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('删除'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.red,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _saving ? null : () => _save(),
                icon: const Icon(Icons.save_outlined),
                label: Text(_saving ? '保存中…' : '保存'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.icon(
                onPressed: _saving ? null : _markHandledOnly,
                icon: const Icon(Icons.check_circle),
                label: const Text('标记已处理'),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF2E7D32),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ItemRow {
  _ItemRow({String? code, int? qty, String? name})
      : codeCtrl = TextEditingController(text: code ?? ''),
        qtyCtrl = TextEditingController(text: qty == null ? '' : '$qty'),
        nameCtrl = TextEditingController(text: name ?? '');

  final TextEditingController codeCtrl;
  final TextEditingController qtyCtrl;
  final TextEditingController nameCtrl;

  void dispose() {
    codeCtrl.dispose();
    qtyCtrl.dispose();
    nameCtrl.dispose();
  }
}
