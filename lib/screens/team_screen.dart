import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../models/team_profile.dart';
import '../services/auth_service.dart';
import '../services/permission_service.dart';
import '../services/team_service.dart';
import 'sync_settings_screen.dart';

/// 我的团队：老板注册成员、上传/同步数据；成员同步老板数据、改显示名。
class TeamScreen extends StatefulWidget {
  const TeamScreen({super.key});

  @override
  State<TeamScreen> createState() => _TeamScreenState();
}

class _TeamScreenState extends State<TeamScreen> {
  bool _loading = true;
  bool _busy = false;
  String? _loggedInPhone;
  TeamProfile _profile = TeamProfile.none();
  List<TeamMemberInfo> _members = const [];

  final _memberPhoneCtrl = TextEditingController();
  final _memberPwdCtrl = TextEditingController();
  final _memberNameCtrl = TextEditingController();
  final _myNameCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _memberPhoneCtrl.dispose();
    _memberPwdCtrl.dispose();
    _memberNameCtrl.dispose();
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

  Future<void> _run(Future<({bool ok, String? error})> Function() task,
      {String? okMsg}) async {
    setState(() => _busy = true);
    final r = await task();
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(r.ok ? (okMsg ?? '完成') : (r.error ?? '失败'))),
    );
    if (r.ok) await _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('我的团队')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _loginCard(),
                if (_loggedInPhone != null) ...[
                  const SizedBox(height: 16),
                  _roleCard(),
                  const SizedBox(height: 16),
                  if (_profile.isMember) _memberPanel(),
                  if (_profile.isOwner) _ownerPanel(),
                ],
              ],
            ),
    );
  }

  Widget _loginCard() {
    if (_loggedInPhone != null) {
      return Card(
        child: ListTile(
          leading: const Icon(Icons.person, color: Colors.blue),
          title: Text('已登录: $_loggedInPhone'),
          subtitle: Text(
            _profile.isMember
                ? '团队成员 · 仅可开单'
                : '老板账号 · 可管理商品与团队',
          ),
          trailing: TextButton(
            onPressed: _busy
                ? null
                : () async {
                    await context.read<AuthProvider>().logout();
                  },
            child: const Text('退出'),
          ),
        ),
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              '请先登录平台账号',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Text(
              '老板注册主账号后可添加团队成员；成员使用老板分配的账号登录并同步数据。',
              style: TextStyle(color: Colors.grey, fontSize: 13),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () async {
                await Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const SyncSettingsScreen()),
                );
                await _reload();
              },
              child: const Text('去登录 / 注册'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _roleCard() {
    return Card(
      color: Colors.blue.shade50,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _profile.isMember ? '所属店铺' : '我的店铺',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            if (_profile.ownerShopName?.isNotEmpty == true)
              Text('店铺: ${_profile.ownerShopName}'),
            if (_profile.isMember)
              Text('老板手机: ${_profile.ownerPhone ?? ''}'),
            if (_profile.isOwner)
              Text('团队成员: ${_profile.memberCount} 人'),
          ],
        ),
      ),
    );
  }

  Widget _memberPanel() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('我的显示名', style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        TextField(
          controller: _myNameCtrl,
          decoration: const InputDecoration(
            hintText: '开单时显示的名称',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: _busy
              ? null
              : () => _run(
                    () => TeamService.instance
                        .updateMemberDisplayName(_myNameCtrl.text.trim()),
                    okMsg: '名称已更新',
                  ),
          child: const Text('保存名称'),
        ),
        const SizedBox(height: 20),
        const Text('数据同步', style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        const Text(
          '从云端下载老板的商品与店铺设置到本机（登录后会自动同步一次）。',
          style: TextStyle(fontSize: 13, color: Colors.grey),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: _busy
              ? null
              : () async {
                  setState(() => _busy = true);
                  final r = await TeamService.instance.syncFromBoss();
                  if (!mounted) return;
                  setState(() => _busy = false);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(r.ok ? '已同步老板数据' : (r.error ?? '同步失败')),
                    ),
                  );
                },
          icon: const Icon(Icons.cloud_download),
          label: const Text('同步老板数据'),
        ),
        const SizedBox(height: 16),
        const Text(
          '成员权限：仅开单、查看/删除自己的订单；不可改商品、客户、店铺设置。',
          style: TextStyle(fontSize: 12, color: Colors.orange),
        ),
      ],
    );
  }

  Widget _ownerPanel() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('添加团队成员', style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        TextField(
          controller: _memberPhoneCtrl,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(
            labelText: '成员手机号',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _memberPwdCtrl,
          obscureText: true,
          decoration: const InputDecoration(
            labelText: '初始密码（至少6位）',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _memberNameCtrl,
          decoration: const InputDecoration(
            labelText: '成员显示名',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: _busy
              ? null
              : () => _run(
                    () => TeamService.instance.registerMember(
                      phone: _memberPhoneCtrl.text.trim(),
                      password: _memberPwdCtrl.text,
                      displayName: _memberNameCtrl.text.trim(),
                    ),
                    okMsg: '成员账号已创建',
                  ),
          child: const Text('注册团队成员'),
        ),
        const SizedBox(height: 20),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('成员列表', style: TextStyle(fontWeight: FontWeight.bold)),
            Text('${_members.length} 人'),
          ],
        ),
        const SizedBox(height: 8),
        if (_members.isEmpty)
          const Text('暂无成员', style: TextStyle(color: Colors.grey))
        else
          ..._members.map(
            (m) => Card(
              child: ListTile(
                title: Text(m.displayName),
                subtitle: Text(m.phone),
                trailing: IconButton(
                  icon: const Icon(Icons.person_remove, color: Colors.red),
                  onPressed: _busy
                      ? null
                      : () => _run(
                            () => TeamService.instance.removeMember(m.id),
                            okMsg: '已移除',
                          ),
                ),
              ),
            ),
          ),
        const SizedBox(height: 20),
        const Text('上传到云端', style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        const Text(
          '将本机商品与店铺设置上传到服务器，成员登录后会自动下载。',
          style: TextStyle(fontSize: 13, color: Colors.grey),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: _busy
                  ? null
                  : () async {
                      setState(() => _busy = true);
                      final r = await TeamService.instance.uploadCatalogFromLocal();
                      if (!mounted) return;
                      setState(() => _busy = false);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            r.ok ? '已上传 ${r.count} 个商品' : (r.error ?? '失败'),
                          ),
                        ),
                      );
                    },
              icon: const Icon(Icons.upload),
              label: const Text('上传商品'),
            ),
            OutlinedButton.icon(
              onPressed: _busy
                  ? null
                  : () => _run(
                        TeamService.instance.uploadShopFromLocal,
                        okMsg: '店铺设置已上传',
                      ),
              icon: const Icon(Icons.store),
              label: const Text('上传店铺设置'),
            ),
          ],
        ),
      ],
    );
  }
}
