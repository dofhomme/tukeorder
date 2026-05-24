import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../config/app_config.dart';
import '../services/admin_service.dart';

/// 管理员：查看 / 修改 / 删除注册用户
class AdminUsersScreen extends StatefulWidget {
  const AdminUsersScreen({super.key});

  @override
  State<AdminUsersScreen> createState() => _AdminUsersScreenState();
}

class _AdminUsersScreenState extends State<AdminUsersScreen> {
  List<AdminUserRow> _users = [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _busy = true);
    final r = await AdminService.instance.listUsers();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _users = r.users;
    });
    if (r.error != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(r.error!)),
      );
    }
  }

  Future<void> _editUser(AdminUserRow user) async {
    final phoneCtrl = TextEditingController(text: user.phone);
    final pwdCtrl = TextEditingController();
    final nickCtrl = TextEditingController(text: user.nickname ?? '');
    final clientCtrl = TextEditingController(text: user.clientId);

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('编辑用户 #${user.id}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: '手机号'),
                enabled: !user.isAdmin,
              ),
              TextField(
                controller: pwdCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: '新密码（留空不改）',
                ),
              ),
              TextField(
                controller: nickCtrl,
                decoration: const InputDecoration(labelText: '昵称（可选）'),
              ),
              TextField(
                controller: clientCtrl,
                decoration: const InputDecoration(labelText: '本机编号 clientId'),
              ),
            ],
          ),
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

    phoneCtrl.dispose();
    pwdCtrl.dispose();
    nickCtrl.dispose();
    clientCtrl.dispose();

    if (ok != true || !mounted) return;

    final newPhone = phoneCtrl.text.trim();
    final newPwd = pwdCtrl.text;
    final newNick = nickCtrl.text.trim();
    final newClient = clientCtrl.text.trim();

    setState(() => _busy = true);
    final r = await AdminService.instance.updateUser(
      userId: user.id,
      phone: newPhone,
      password: newPwd.isEmpty ? null : newPwd,
      nickname: newNick,
      clientId: newClient,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(r.ok ? '已保存' : (r.error ?? '失败'))),
    );
    if (r.ok) await _load();
  }

  Future<void> _deleteUser(AdminUserRow user) async {
    if (user.isAdmin) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('不能删除管理员账号')),
      );
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除用户'),
        content: Text('确定删除 ${user.phone}？\n将同时删除其团队成员关联与商品数据。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _busy = true);
    final r = await AdminService.instance.deleteUser(user.id);
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(r.ok ? '已删除' : (r.error ?? '失败'))),
    );
    if (r.ok) await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('用户管理'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _busy ? null : _load,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              '共 ${_users.length} 个注册用户（管理员 ${AppConfig.adminPhone} 不可删）',
              style: const TextStyle(fontSize: 13, color: Colors.grey),
            ),
          ),
          if (_busy) const LinearProgressIndicator(),
          Expanded(
            child: _users.isEmpty
                ? const Center(child: Text('暂无用户'))
                : ListView.builder(
                    itemCount: _users.length,
                    itemBuilder: (_, i) {
                      final u = _users[i];
                      return Card(
                        margin: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        child: ListTile(
                          leading: CircleAvatar(
                            child: Text('${u.id}'),
                          ),
                          title: Row(
                            children: [
                              Text(u.phone,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold)),
                              if (u.isAdmin) ...[
                                const SizedBox(width: 6),
                                const Chip(
                                  label: Text('管理员',
                                      style: TextStyle(fontSize: 10)),
                                  padding: EdgeInsets.zero,
                                  visualDensity: VisualDensity.compact,
                                ),
                              ],
                            ],
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (u.nickname != null && u.nickname!.isNotEmpty)
                                Text('昵称：${u.nickname}'),
                              Text(
                                'clientId: ${u.clientId}',
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontFamily: 'monospace',
                                ),
                              ),
                              if (u.createdAt != null)
                                Text('注册：${u.createdAt}',
                                    style: const TextStyle(fontSize: 11)),
                            ],
                          ),
                          isThreeLine: true,
                          trailing: PopupMenuButton<String>(
                            onSelected: (v) {
                              if (v == 'edit') _editUser(u);
                              if (v == 'copy') {
                                Clipboard.setData(
                                    ClipboardData(text: u.clientId));
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('已复制 clientId')),
                                );
                              }
                              if (v == 'delete') _deleteUser(u);
                            },
                            itemBuilder: (_) => [
                              const PopupMenuItem(
                                value: 'edit',
                                child: Text('修改'),
                              ),
                              const PopupMenuItem(
                                value: 'copy',
                                child: Text('复制 clientId'),
                              ),
                              if (!u.isAdmin)
                                const PopupMenuItem(
                                  value: 'delete',
                                  child: Text('删除', style: TextStyle(color: Colors.red)),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
