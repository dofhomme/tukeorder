import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/product.dart';
import '../services/auth_service.dart';
import '../services/category_service.dart';
import '../services/cloud_settings_sync_service.dart';
import '../services/data_change_notifier.dart';
import '../services/database_service.dart';
import '../services/permission_service.dart';
import '../services/product_password_service.dart';
import 'category_manage_screen.dart';
import '../utils/app_toast.dart';

/// 添加 / 编辑商品（参考价格信息表单）
class ProductEditScreen extends StatefulWidget {
  const ProductEditScreen({super.key, this.product});

  final Product? product;

  bool get isEdit => product != null;

  @override
  State<ProductEditScreen> createState() => _ProductEditScreenState();
}

class _ProductEditScreenState extends State<ProductEditScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _priceCtrl;
  late final TextEditingController _unitCtrl;
  late final TextEditingController _costCtrl;
  late final TextEditingController _stockCtrl;
  late final TextEditingController _barcodeCtrl;
  late final TextEditingController _passwordCtrl;

  String? _category;
  List<String> _categories = [];
  bool _obscurePassword = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final p = widget.product;
    _nameCtrl = TextEditingController(
      text: p != null ? (p.code.isNotEmpty ? p.code : p.name) : '',
    );
    _priceCtrl = TextEditingController(
      text: p != null ? _numStr(p.price) : '',
    );
    _unitCtrl = TextEditingController(text: p?.unit ?? '');
    _costCtrl = TextEditingController(
      text: p?.cost != null ? _numStr(p!.cost!) : '',
    );
    _stockCtrl = TextEditingController(
      text: p?.stock?.toString() ?? '',
    );
    _barcodeCtrl = TextEditingController(text: p?.barcode ?? '');
    _passwordCtrl = TextEditingController();
    _category = p?.category;
    _loadCategories().then((_) {
      if (p?.category != null &&
          p!.category!.isNotEmpty &&
          !_categories.contains(p.category)) {
        setState(() => _categories = [..._categories, p.category!]..sort());
      }
    });
  }

  String _numStr(double v) {
    if (v == v.roundToDouble()) return v.toInt().toString();
    return v.toString();
  }

  Future<void> _loadCategories() async {
    try {
      await CategoryService.instance.ensureImportedFromProducts();
      final list = await CategoryService.instance.listNames();
      if (!mounted) return;
      setState(() => _categories = list);
    } catch (_) {
      if (!mounted) return;
      setState(() => _categories = []);
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _priceCtrl.dispose();
    _unitCtrl.dispose();
    _costCtrl.dispose();
    _stockCtrl.dispose();
    _barcodeCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveProduct() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);

    try {
      final name = _nameCtrl.text.trim();
      final price = double.parse(_priceCtrl.text.trim());
      final unit = _unitCtrl.text.trim();
      final cost = _costCtrl.text.trim().isEmpty
          ? null
          : double.tryParse(_costCtrl.text.trim());
      final stock = _stockCtrl.text.trim().isEmpty
          ? null
          : int.tryParse(_stockCtrl.text.trim());
      final barcode = _barcodeCtrl.text.trim();
      final category = _category?.trim();

      final code = name;
      if (code.isEmpty) {
        _showSnack('请输入货号');
        return;
      }

      final product = Product(
        id: widget.product?.id,
        code: code,
        name: name,
        unit: unit.isEmpty ? null : unit,
        price: price,
        cost: cost,
        category: category?.isEmpty == true ? null : category,
        stock: stock,
        barcode: barcode.isEmpty ? null : barcode,
        updatedAt: DateTime.now(),
      );

      if (widget.isEdit) {
        await DatabaseService.instance.updateProduct(product);
      } else {
        await DatabaseService.instance.insertProduct(product);
      }

      String? cloudHint;
      if (await AuthService.instance.isLoggedIn) {
        final cloud = await CloudSettingsSyncService.instance.pushCatalog();
        if (!cloud.ok) {
          cloudHint = cloud.error ?? '上传失败';
        }
      }

      if (!mounted) return;
      if (cloudHint != null) {
        _showSnack('已保存到本机；云端：$cloudHint');
      } else {
        _showSnack(widget.isEdit ? '已保存' : '已添加商品');
      }
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      final msg = e.toString();
      if (msg.contains('databaseFactory not initialized')) {
        _showSnack('本地数据库未就绪，请重启预览或使用手机 APK');
      } else if (msg.contains('UNIQUE') || msg.contains('unique')) {
        _showSnack('该货号已存在，请修改后保存');
      } else {
        _showSnack('保存失败：$msg');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteProduct() async {
    final p = widget.product;
    if (p?.id == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除商品'),
        content: Text(
          '确定删除「${p!.code}」？将移入回收站，可在「我的 → 回收站」恢复或永久删除。',
        ),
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
    if (ok != true) return;
    setState(() => _saving = true);
    try {
      await DatabaseService.instance.softDeleteProduct(p!.id!);
      // 关键修复：软删后必须立刻把目录重推云端，否则下次 pull 时
      // 已删商品会被云端的旧数据「复活」回本地（云端没有软删，
      // 上传是全表 DELETE+INSERT 活跃商品）。
      final cloud = await CloudSettingsSyncService.instance.pushCatalog();
      DataChangeNotifier.instance.products.bump();
      if (!mounted) return;
      if (!cloud.ok) {
        _showSnack('已移入回收站；云端：${cloud.error ?? "同步失败"}');
      } else {
        _showSnack('已移入回收站');
      }
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      _showSnack('删除失败：$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showSnack(String msg) {
    AppToast.info(context, msg);
  }

  Future<void> _savePassword() async {
    await ProductPasswordService.instance
        .setPassword(_passwordCtrl.text.trim());
    if (!mounted) return;
    AppToast.info(context, 
          _passwordCtrl.text.trim().isEmpty ? '已清除价格单密码' : '价格单密码已保存',
        );
  }

  void _scanBarcodeHint() {
    AppToast.info(context, '请手动输入条码；手机扫码功能后续支持');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isEdit ? '编辑价格信息' : '添加商品'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Form(
                key: _formKey,
                child: Column(
                  children: [
                    _field(
                      label: '货号',
                      required: true,
                      controller: _nameCtrl,
                      hint: '输入货号',
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? '请输入货号' : null,
                    ),
                    _field(
                      label: '售价',
                      required: true,
                      controller: _priceCtrl,
                      hint: '请输入售价',
                      keyboard: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                      ],
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) return '请输入售价';
                        if (double.tryParse(v.trim()) == null) {
                          return '售价格式不正确';
                        }
                        return null;
                      },
                    ),
                    _categoryField(),
                    _field(
                      label: '单位',
                      controller: _unitCtrl,
                      hint: '请输入单位',
                    ),
                    _field(
                      label: '成本',
                      controller: _costCtrl,
                      hint: '请输入成本',
                      keyboard: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                      ],
                    ),
                    _field(
                      label: '库存',
                      controller: _stockCtrl,
                      hint: '请输入库存',
                      keyboard: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    ),
                    _field(
                      label: '条形码',
                      controller: _barcodeCtrl,
                      hint: '扫商品码快速录入',
                      suffix: IconButton(
                        icon: const Icon(Icons.qr_code_scanner),
                        onPressed: _scanBarcodeHint,
                      ),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: FilledButton(
                        onPressed: _saving ? null : _saveProduct,
                        child: _saving
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : Text(widget.isEdit ? '保存' : '添加'),
                      ),
                    ),
                    if (widget.isEdit &&
                        PermissionService.canManageProducts) ...[
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: OutlinedButton.icon(
                          onPressed: _saving ? null : _deleteProduct,
                          icon: const Icon(Icons.delete_outline, color: Colors.red),
                          label: const Text(
                            '删除商品',
                            style: TextStyle(color: Colors.red),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            '密码保护【查看所有商品都需要此密码】',
            style: TextStyle(fontSize: 13, color: Color(0xFF666666)),
          ),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  const SizedBox(
                    width: 72,
                    child: Text('价格单密码'),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _passwordCtrl,
                      obscureText: _obscurePassword,
                      decoration: const InputDecoration(
                        isDense: true,
                        hintText: '输入你设置的密码',
                        border: InputBorder.none,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: Icon(
                      _obscurePassword
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                    onPressed: () =>
                        setState(() => _obscurePassword = !_obscurePassword),
                  ),
                  FilledButton(
                    onPressed: _savePassword,
                    child: const Text('确定'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _categoryField() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          const SizedBox(width: 8),
          const SizedBox(
            width: 64,
            child: Text('分类', style: TextStyle(fontSize: 15)),
          ),
          Expanded(
            child: DropdownButtonFormField<String>(
              key: ValueKey(_category),
              initialValue: _category != null && _categories.contains(_category)
                  ? _category
                  : null,
              decoration: const InputDecoration(
                hintText: '请选择分类',
                isDense: true,
                border: UnderlineInputBorder(),
              ),
              items: [
                ..._categories.map(
                  (c) => DropdownMenuItem(value: c, child: Text(c)),
                ),
                const DropdownMenuItem(
                  value: '__custom__',
                  child: Text('自定义分类…'),
                ),
                const DropdownMenuItem(
                  value: '__manage__',
                  child: Text('管理分类…'),
                ),
              ],
              onChanged: (v) async {
                if (v == '__custom__') {
                  final custom = await _promptCustomCategory();
                  if (custom != null && custom.isNotEmpty) {
                    final r = await CategoryService.instance.add(custom);
                    if (!mounted) return;
                    if (!r.ok) {
                      AppToast.info(context, r.error ?? '添加失败');
                      return;
                    }
                    await _loadCategories();
                    if (mounted) setState(() => _category = custom);
                  }
                } else if (v == '__manage__') {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const CategoryManageScreen(),
                    ),
                  );
                  await _loadCategories();
                } else {
                  setState(() => _category = v);
                }
              },
            ),
          ),
          IconButton(
            icon: const Icon(Icons.tune),
            tooltip: '管理分类',
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const CategoryManageScreen(),
                ),
              );
              await _loadCategories();
            },
          ),
        ],
      ),
    );
  }

  Future<String?> _promptCustomCategory() async {
    final ctrl = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('自定义分类'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: '输入分类名称'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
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

  Widget _field({
    required String label,
    required TextEditingController controller,
    String? hint,
    bool required = false,
    String? Function(String?)? validator,
    TextInputType? keyboard,
    List<TextInputFormatter>? inputFormatters,
    Widget? suffix,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (required)
            const Text('*', style: TextStyle(color: Colors.red, fontSize: 16))
          else
            const SizedBox(width: 8),
          SizedBox(
            width: 64,
            child: Text(label, style: const TextStyle(fontSize: 15)),
          ),
          Expanded(
            child: TextFormField(
              controller: controller,
              decoration: InputDecoration(
                hintText: hint,
                isDense: true,
                border: const UnderlineInputBorder(),
                suffixIcon: suffix,
              ),
              keyboardType: keyboard,
              inputFormatters: inputFormatters,
              validator: validator,
            ),
          ),
        ],
      ),
    );
  }
}
