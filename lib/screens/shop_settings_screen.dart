import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../services/auth_service.dart';
import '../services/permission_service.dart';
import '../services/shop_logo_storage.dart';
import '../services/shop_settings_service.dart';
import '../services/team_service.dart';
import '../widgets/app_page_ui.dart';
import '../widgets/logo_preview_stub.dart'
    if (dart.library.io) '../widgets/logo_preview_io.dart' as logo_preview;

class ShopSettingsScreen extends StatefulWidget {
  const ShopSettingsScreen({super.key});

  @override
  State<ShopSettingsScreen> createState() => _ShopSettingsScreenState();
}

class _ShopSettingsScreenState extends State<ShopSettingsScreen> {
  final _nameCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _footerCtrl = TextEditingController();

  String? _logoPath;
  bool _loading = true;
  bool _loggedIn = false;
  String? _syncHint;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _syncHint = null;
    });
    _loggedIn = await AuthService.instance.isLoggedIn;
    if (_loggedIn) {
      final cloud = await TeamService.instance.pullShopToLocal();
      if (!mounted) return;
      if (!cloud.ok) {
        _syncHint = '云端同步失败：${cloud.error ?? "未知错误"}，已显示本地数据';
      }
    }
    final s = await ShopSettingsService.instance.load();
    if (!mounted) return;
    setState(() {
      _nameCtrl.text = s.name;
      _addressCtrl.text = s.address ?? '';
      _phoneCtrl.text = s.phone ?? '';
      _footerCtrl.text = s.footer;
      _logoPath = s.logoPath;
      _loading = false;
    });
  }

  Future<void> _refreshFromCloud() async {
    if (!await AuthService.instance.isLoggedIn) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先登录后再同步')),
      );
      return;
    }
    setState(() => _loading = true);
    final cloud = await TeamService.instance.pullShopToLocal();
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          cloud.ok ? '已从云端刷新店铺资料' : '同步失败：${cloud.error ?? "未知错误"}',
        ),
      ),
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _addressCtrl.dispose();
    _phoneCtrl.dispose();
    _footerCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickLogo() async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 800,
        maxHeight: 800,
        imageQuality: 90,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      final persisted =
          await ShopLogoStorage.instance.persistFromBytes(bytes);
      if (!mounted) return;
      if (persisted == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Logo 保存失败，请重试')),
        );
        return;
      }
      setState(() => _logoPath = persisted);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('选图失败: $e')),
      );
    }
  }

  Future<void> _save() async {
    if (!PermissionService.canEditShopSettings) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('团队成员不能修改店铺设置')),
      );
      return;
    }
    if (_nameCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('店铺名不能为空')),
      );
      return;
    }
    await ShopSettingsService.instance.save(ShopSettings(
      name: _nameCtrl.text.trim(),
      address: _addressCtrl.text.trim(),
      phone: _phoneCtrl.text.trim(),
      footer: _footerCtrl.text.trim(),
      logoPath: _logoPath,
    ));
    if (PermissionService.profile.isOwner) {
      final cloud = await TeamService.instance.uploadShopFromLocal();
      if (!mounted) return;
      if (!cloud.ok) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已保存本地，云端同步失败：${cloud.error ?? "未知错误"}')),
        );
        Navigator.pop(context, true);
        return;
      }
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          PermissionService.profile.isOwner ? '已保存并同步到云端' : '已保存',
        ),
      ),
    );
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
          body: Center(child: CircularProgressIndicator()));
    }
    final readOnly = !PermissionService.canEditShopSettings;
    return Scaffold(
      appBar: AppBar(
        title: Text(readOnly ? '店铺资料（只读）' : '店铺 / 个人资料'),
        actions: [
          if (_loggedIn)
            IconButton(
              icon: const Icon(Icons.cloud_download_outlined),
              tooltip: '从云端刷新',
              onPressed: _loading ? null : _refreshFromCloud,
            ),
          if (!readOnly)
            TextButton(
              onPressed: _save,
              child: const Text('保存',
                  style: TextStyle(color: Colors.white, fontSize: 16)),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          AppSurfaceCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
          if (_syncHint != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text(
                _syncHint!,
                style: const TextStyle(color: Colors.orange, fontSize: 13),
              ),
            ),
          if (readOnly)
            const Padding(
              padding: EdgeInsets.only(bottom: 16),
              child: Text(
                '团队成员不能修改店铺设置。显示名请在「我的团队」中修改。',
                style: TextStyle(color: Colors.orange, fontSize: 13),
              ),
            ),
          const AppSectionTitle('店铺 Logo'),
          const SizedBox(height: 4),
          const Text('可选，打印在小票顶部',
              style: TextStyle(fontSize: 13, color: Colors.grey)),
          const SizedBox(height: 8),
          Center(
            child: Stack(
              children: [
                Container(
                  width: 140,
                  height: 140,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade100,
                    border: Border.all(color: Colors.grey.shade300),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  alignment: Alignment.center,
                  child: _logoPath == null
                      ? const Icon(Icons.add_photo_alternate_outlined,
                          size: 48, color: Colors.grey)
                      : ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: logo_preview.buildLogoPreview(
                            _logoPath!,
                            width: 140,
                            height: 140,
                          ),
                        ),
                ),
                if (_logoPath != null)
                  Positioned(
                    top: 0,
                    right: 0,
                    child: IconButton(
                      icon: const Icon(Icons.close,
                          color: Colors.red, size: 20),
                      onPressed: () => setState(() => _logoPath = null),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Center(
            child: TextButton.icon(
              icon: const Icon(Icons.image_outlined),
              label: Text(_logoPath == null ? '选择图片' : '更换图片'),
              onPressed: readOnly ? null : _pickLogo,
            ),
          ),
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text(
              '建议黑白纯色 LOGO，分辨率 384×384 以内，正方形最佳。',
              style: TextStyle(fontSize: 12, color: Colors.grey),
              textAlign: TextAlign.center,
            ),
          ),
          const Divider(height: 32),

          const AppSectionTitle('店铺信息'),
          const SizedBox(height: 8),
          TextField(
            controller: _nameCtrl,
            readOnly: readOnly,
            decoration: const InputDecoration(
              labelText: '店铺名（必填，打印在 Logo 下方）',
              prefixIcon: Icon(Icons.store_outlined),
              hintText: '例如：图可便利店',
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _addressCtrl,
            readOnly: readOnly,
            decoration: const InputDecoration(
              labelText: '地址（可选）',
              prefixIcon: Icon(Icons.location_on_outlined),
              hintText: '例如：广州市天河区某某路 88 号',
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _phoneCtrl,
            readOnly: readOnly,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(
              labelText: '联系电话（可选）',
              prefixIcon: Icon(Icons.phone_outlined),
              hintText: '例如：020-12345678',
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _footerCtrl,
            readOnly: readOnly,
            decoration: const InputDecoration(
              labelText: '小票底部口号',
              prefixIcon: Icon(Icons.notes_outlined),
              hintText: '例如：谢谢惠顾  欢迎再次光临',
            ),
          ),
          const SizedBox(height: 24),
          if (!readOnly)
            FilledButton.icon(
              icon: const Icon(Icons.save),
              label: const Text('保存设置'),
              onPressed: _save,
            ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
