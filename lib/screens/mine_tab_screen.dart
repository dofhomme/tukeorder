import 'package:flutter/material.dart';

import '../config/app_config.dart';
import '../services/auth_service.dart';
import 'about_screen.dart';
import 'admin_review_screen.dart';
import 'admin_users_screen.dart';
import 'order_history_screen.dart';
import 'printer_settings_screen.dart';
import 'settings_screen.dart';
import 'shop_settings_screen.dart';
import 'sync_settings_screen.dart';

/// 底部栏：我的（资料、数据、打印等）
class MineTabScreen extends StatefulWidget {
  const MineTabScreen({super.key});

  @override
  State<MineTabScreen> createState() => _MineTabScreenState();
}

class _MineTabScreenState extends State<MineTabScreen> {
  bool _isAdmin = false;

  @override
  void initState() {
    super.initState();
    _checkAdmin();
  }

  Future<void> _checkAdmin() async {
    final admin = await AuthService.instance.isAdmin;
    if (mounted) setState(() => _isAdmin = admin);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('我的')),
      body: ListView(
        children: [
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.store)),
            title: Text(AppConfig.appName),
            subtitle: Text(AppConfig.versionFullDisplay),
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.person_outline),
            title: const Text('店铺 / 个人资料'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _open(const ShopSettingsScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.cloud_download_outlined),
            title: const Text('获取数据'),
            subtitle: const Text('提交档口，审核通过后下载'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _open(const SyncSettingsScreen()),
          ),
          if (_isAdmin) ...[
            ListTile(
              leading: const Icon(Icons.admin_panel_settings, color: Colors.blue),
              title: const Text('审核数据'),
              subtitle: Text('管理员 ${AppConfig.adminPhone} · 采集并审核档口'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _open(const AdminReviewScreen()),
            ),
            ListTile(
              leading: const Icon(Icons.people_outline, color: Colors.blue),
              title: const Text('用户管理'),
              subtitle: const Text('查看 / 修改 / 删除注册用户'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _open(const AdminUsersScreen()),
            ),
          ],
          ListTile(
            leading: const Icon(Icons.print_outlined),
            title: const Text('打印设置'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _open(const PrinterSettingsScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.history),
            title: const Text('订单历史'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _open(const OrderHistoryScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.settings_outlined),
            title: const Text('全部设置'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _open(const SettingsScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: const Text('关于'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _open(const AboutScreen()),
          ),
        ],
      ),
    );
  }

  Future<void> _open(Widget page) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => page),
    );
    await _checkAdmin();
  }
}
