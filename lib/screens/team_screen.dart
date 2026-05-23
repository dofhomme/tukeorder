import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/team_profile.dart';
import '../services/auth_service.dart';
import '../services/permission_service.dart';
import '../services/category_service.dart';
import '../services/team_service.dart';

/// 我的团队（参考小程序布局：头像+角色、成员卡片、底部邀请）
class TeamScreen extends StatefulWidget {
  const TeamScreen({super.key});

  @override
  State<TeamScreen> createState() => _TeamScreenState();
}

class _TeamScreenState extends State<TeamScreen> {
  static const _pageBg = Color(0xFFF3F4F6);
  static const _primaryBlue = Color(0xFF2F6FED);
  static const _roleBadgeBg = Color(0xFF5C5C5C);
  static const _removeRed = Color(0xFFE53935);

  bool _loading = true;
  bool _busy = false;
  String? _loggedInPhone;
  TeamProfile _profile = TeamProfile.none();
  List<TeamMemberInfo> _members = const [];

  final _myNameCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _myNameCtrl.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    setState(() => _loading = true);
    _loggedInPhone = await AuthService.instance.loggedInPhone;
    if (_loggedInPhone != null) {
      await TeamService.instance.refreshProfile();
    }
    _profile = PermissionService.profile;
    _myNameCtrl.text = _profile.displayName;
    if (_profile.isOwner && _loggedInPhone != null) {
      final r = await TeamService.instance.listMembers();
      if (r.ok) _members = r.list;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _uploadProductsFromMenu() async {
    setState(() => _busy = true);
    final r = await TeamService.instance.uploadCatalogFromLocal();
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(r.ok ? '已上传 ${r.count} 个商品' : (r.error ?? '失败')),
      ),
    );
  }

  Future<void> _uploadCategoriesFromMenu() async {
    setState(() => _busy = true);
    final r = await CategoryService.instance.uploadToCloud();
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(r.ok ? '已上传 ${r.count} 个分类' : (r.error ?? '失败')),
      ),
    );
  }

  Future<void> _run(
    Future<({bool ok, String? error})> Function() task, {
    String? okMsg,
  }) async {
    setState(() => _busy = true);
    final r = await task();
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(r.ok ? (okMsg ?? '完成') : (r.error ?? '失败'))),
    );
    if (r.ok) await _reload();
  }

  String get _displayLabel {
    final n = _profile.displayName.trim();
    if (n.isNotEmpty) return n;
    final p = _loggedInPhone ?? '';
    if (p.length >= 4) return p.substring(p.length - 4);
    return p.isNotEmpty ? p : '我';
  }

  String _formatJoined(String? raw) {
    if (raw == null || raw.isEmpty) return '—';
    final dt = DateTime.tryParse(raw);
    if (dt != null) {
      return DateFormat('yyyy-MM-dd HH:mm').format(dt.toLocal());
    }
    return raw;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _pageBg,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        elevation: 0,
        centerTitle: true,
        title: const Text(
          '我的团队',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
        actions: [
          if (_profile.isOwner && !_loading)
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_horiz, color: Colors.black54),
              onSelected: (v) async {
                if (v == 'upload_products') {
                  await _uploadProductsFromMenu();
                } else if (v == 'upload_shop') {
                  await _run(
                    TeamService.instance.uploadShopFromLocal,
                    okMsg: '店铺设置已上传',
                  );
                } else if (v == 'upload_categories') {
                  await _uploadCategoriesFromMenu();
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'upload_products',
                  child: Text('上传商品到云端'),
                ),
                PopupMenuItem(
                  value: 'upload_shop',
                  child: Text('上传店铺设置'),
                ),
                PopupMenuItem(
                  value: 'upload_categories',
                  child: Text('上传商品分类'),
                ),
              ],
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loggedInPhone == null
              ? _buildNotLoggedIn()
              : Stack(
                  children: [
                    ListView(
                      padding: EdgeInsets.fromLTRB(
                        16,
                        12,
                        16,
                        _profile.isOwner ? 100 : 24,
                      ),
                      children: [
                        _buildProfileHeader(),
                        const SizedBox(height: 20),
                        if (_profile.isOwner) ...[
                          _sectionTitle('我的团队'),
                          const SizedBox(height: 12),
                          if (_members.isEmpty)
                            _emptyMembersHint()
                          else
                            ..._members.map(_buildMemberCard),
                          const SizedBox(height: 16),
                          _buildHelpText(),
                        ] else
                          _buildMemberPanel(),
                      ],
                    ),
                    if (_profile.isOwner) _buildInviteButton(),
                    if (_busy)
                      const ModalBarrier(dismissible: false, color: Colors.black12),
                    if (_busy)
                      const Center(child: CircularProgressIndicator()),
                  ],
                ),
    );
  }

  Widget _buildNotLoggedIn() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          '请先登录账号',
          style: TextStyle(color: Colors.grey.shade600, fontSize: 15),
        ),
      ),
    );
  }

  Widget _buildProfileHeader() {
    final roleLabel = _profile.isAdminOwner
        ? '老板·管理员'
        : (_profile.isOwner ? '老板' : '成员');
    return Row(
      children: [
        CircleAvatar(
          radius: 32,
          backgroundColor: Colors.grey.shade300,
          backgroundImage: null,
          child: Text(
            _displayLabel.isNotEmpty ? _displayLabel[0] : '?',
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _displayLabel,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: Colors.black87,
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: _roleBadgeBg,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  roleLabel,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _sectionTitle(String text) {
    return Row(
      children: [
        Container(
          width: 4,
          height: 18,
          decoration: BoxDecoration(
            color: _primaryBlue,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          text,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.bold,
            color: Colors.black87,
          ),
        ),
      ],
    );
  }

  Widget _emptyMembersHint() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 28),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        '暂无团队成员',
        textAlign: TextAlign.center,
        style: TextStyle(color: Colors.grey.shade500, fontSize: 14),
      ),
    );
  }

  Widget _buildMemberCard(TeamMemberInfo m) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        m.displayName,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: Colors.black87,
                        ),
                      ),
                    ),
                    IconButton(
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      icon: Icon(Icons.settings_outlined,
                          size: 20, color: Colors.grey.shade500),
                      onPressed: _busy ? null : () => _showMemberSettings(m),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '加入时间：${_formatJoined(m.joinedAt)}',
                  style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: _busy ? null : () => _confirmRemoveMember(m),
            style: TextButton.styleFrom(
              foregroundColor: _removeRed,
              backgroundColor: _removeRed.withValues(alpha: 0.08),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
                side: BorderSide(color: _removeRed.withValues(alpha: 0.5)),
              ),
            ),
            child: const Text(
              '移出团队',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHelpText() {
    return Text(
      '团队成员账号只能由老板在此创建（手机号+初始密码），成员不能自助注册。'
      '一个店铺仅有一个老板，可有多个成员；成员登录后同步老板的商品与设置。',
      style: TextStyle(
        fontSize: 13,
        height: 1.55,
        color: Colors.grey.shade600,
      ),
    );
  }

  Widget _buildInviteButton() {
    return Positioned(
      left: 16,
      right: 16,
      bottom: 16 + MediaQuery.paddingOf(context).bottom,
      child: Material(
        elevation: 2,
        borderRadius: BorderRadius.circular(28),
        color: _primaryBlue,
        child: InkWell(
          onTap: _busy ? null : _showInviteSheet,
          borderRadius: BorderRadius.circular(28),
          child: const SizedBox(
            height: 52,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.group_add, color: Colors.white, size: 22),
                SizedBox(width: 8),
                Text(
                  '邀请其他人加入',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMemberPanel() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('团队信息'),
        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_profile.ownerShopName?.isNotEmpty == true)
                Text('店铺：${_profile.ownerShopName}'),
              if (_profile.ownerPhone?.isNotEmpty == true)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('老板手机：${_profile.ownerPhone}'),
                ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        _sectionTitle('我的显示名'),
        const SizedBox(height: 12),
        TextField(
          controller: _myNameCtrl,
          decoration: InputDecoration(
            hintText: '开单时显示的名称',
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          height: 48,
          child: FilledButton(
            onPressed: _busy
                ? null
                : () => _run(
                      () => TeamService.instance
                          .updateMemberDisplayName(_myNameCtrl.text.trim()),
                      okMsg: '名称已更新',
                    ),
            child: const Text('保存名称'),
          ),
        ),
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          height: 48,
          child: OutlinedButton.icon(
            onPressed: _busy
                ? null
                : () async {
                    setState(() => _busy = true);
                    final r = await TeamService.instance.syncFromBoss();
                    if (!mounted) return;
                    setState(() => _busy = false);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content:
                            Text(r.ok ? '已同步老板数据' : (r.error ?? '同步失败')),
                      ),
                    );
                  },
            icon: const Icon(Icons.cloud_download),
            label: const Text('同步老板数据'),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          '成员权限：仅开单、查看/删除自己的订单；不可改商品、客户与店铺设置。',
          style: TextStyle(fontSize: 13, color: Colors.grey.shade600, height: 1.5),
        ),
      ],
    );
  }

  void _showMemberSettings(TeamMemberInfo m) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                m.displayName,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              Text('手机号：${m.phone}', style: const TextStyle(fontSize: 15)),
              const SizedBox(height: 8),
              Text(
                '加入时间：${_formatJoined(m.joinedAt)}',
                style: TextStyle(fontSize: 14, color: Colors.grey.shade600),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _confirmRemoveMember(m);
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _removeRed,
                    side: const BorderSide(color: _removeRed),
                  ),
                  child: const Text('移出团队'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmRemoveMember(TeamMemberInfo m) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('移出团队'),
        content: Text('确定将「${m.displayName}」移出团队吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: _removeRed),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await _run(
        () => TeamService.instance.removeMember(m.id),
        okMsg: '已移出团队',
      );
    }
  }

  void _showInviteSheet() {
    final phoneCtrl = TextEditingController();
    final pwdCtrl = TextEditingController();
    final nameCtrl = TextEditingController();

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) {
        return Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            16,
            20,
            20 + MediaQuery.viewInsetsOf(ctx).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                '创建团队成员',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                '成员不能自助注册。由老板创建手机号与密码，成员使用该账号登录后即可同步您的数据。',
                style: TextStyle(fontSize: 13, color: Colors.grey.shade600, height: 1.4),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: '成员手机号',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: pwdCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: '初始密码（至少6位）',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: '成员显示名',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: () async {
                  final phone = phoneCtrl.text.trim();
                  final pwd = pwdCtrl.text;
                  final name = nameCtrl.text.trim();
                  Navigator.pop(ctx);
                  await _run(
                    () => TeamService.instance.registerMember(
                      phone: phone,
                      password: pwd,
                      displayName: name,
                    ),
                    okMsg: '成员已加入团队',
                  );
                },
                style: FilledButton.styleFrom(
                  backgroundColor: _primaryBlue,
                  minimumSize: const Size.fromHeight(48),
                ),
                child: const Text('创建成员账号'),
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    ).whenComplete(() {
      phoneCtrl.dispose();
      pwdCtrl.dispose();
      nameCtrl.dispose();
    });
  }
}
