import 'package:flutter/material.dart';

import '../config/app_config.dart';
import '../services/app_version_service.dart';
import '../utils/platform_helper.dart';
import 'shop_settings_screen.dart';

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('关于')),
      body: ListView(
        children: [
          const SizedBox(height: 24),
          Center(
            child: CircleAvatar(
              radius: 40,
              backgroundColor: Theme.of(context).colorScheme.primary,
              child: const Icon(Icons.receipt_long,
                  color: Colors.white, size: 44),
            ),
          ),
          const SizedBox(height: 12),
          const Center(
            child: Text(
              AppConfig.appName,
              style: TextStyle(
                  fontSize: 22, fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(height: 4),
          Center(
            child: Text(
              AppVersionService.versionFullDisplay,
              style: const TextStyle(color: Colors.grey),
            ),
          ),
          const SizedBox(height: 24),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.store_outlined),
            title: const Text('店铺设置'),
            subtitle: const Text('店铺名 / 地址 / 电话 / Logo'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const ShopSettingsScreen(),
              ));
            },
          ),
          const Divider(height: 1),
          const ListTile(
            leading: Icon(Icons.copyright_outlined),
            title: Text('版权所有'),
            trailing: Text(AppConfig.author),
          ),
          ListTile(
            leading: const Icon(Icons.devices_outlined),
            title: const Text('运行平台'),
            trailing: Text(_platformLabel()),
          ),
          if (PlatformHelper.isDemoMode)
            const ListTile(
              leading: Icon(Icons.science_outlined, color: Colors.orange),
              title: Text('当前为演示模式',
                  style: TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text('打印动作仅弹出小票预览窗口，不会发到真实打印机'),
            ),
          const Divider(height: 24),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Text('技术栈',
                style: TextStyle(fontWeight: FontWeight.bold)),
          ),
          _depRow('Flutter', '3.22+'),
          _depRow('print_bluetooth_thermal', '^1.2.1', '蓝牙热敏打印（SPP）'),
          _depRow('gbk_codec', '^0.4.0', 'ESC/POS 中文 GBK 编码'),
          _depRow('sqflite + sqflite_common_ffi', '^2.3.3', '本地数据库'),
          _depRow('dio', '^5.7.0', '远程数据下载'),
          _depRow('provider', '^6.1.2', '状态管理'),
          _depRow('permission_handler', '^11.3.1', '蓝牙运行时权限'),
          _depRow('shared_preferences', '^2.3.2', '配置持久化'),
          const SizedBox(height: 24),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              '© ${DateTime.now().year} ${AppConfig.author} 版权所有',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.grey, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  String _platformLabel() {
    if (PlatformHelper.isWeb) return 'Web (预览)';
    if (PlatformHelper.isMobile) return 'Android / iOS';
    return '桌面 (预览)';
  }

  Widget _depRow(String name, String version, [String? desc]) {
    return ListTile(
      dense: true,
      title: Text(name),
      subtitle: desc == null ? null : Text(desc),
      trailing: Text(version,
          style:
              const TextStyle(fontFamily: 'monospace', color: Colors.grey)),
    );
  }
}
