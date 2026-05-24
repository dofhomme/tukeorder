import 'package:flutter/material.dart';

import '../config/app_config.dart';
import '../widgets/cloud_sync_action.dart';
import 'about_screen.dart';
import 'advanced_settings_screen.dart';
import 'order_history_screen.dart';
import 'printer_settings_screen.dart';
import 'product_list_screen.dart';
import 'shop_settings_screen.dart';
import 'sync_settings_screen.dart';

/// 设置中心：店铺资料、云端同步、打印、订单历史等
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        children: [
          const _SectionTitle('店铺与个人'),
          _tile(
            context,
            icon: Icons.store_outlined,
            title: '店铺 / 个人资料',
            subtitle: '店名、地址、电话、Logo、小票底部文字（保存后同步云端）',
            page: const ShopSettingsScreen(),
          ),
          const _SectionTitle('云端数据'),
          ListTile(
            leading: Icon(
              Icons.cloud_sync_outlined,
              color: Theme.of(context).colorScheme.primary,
            ),
            title: const Text(
              '同步云端数据',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: const Text(
              '商品、分类、店铺、订单与本地双向同步',
              style: TextStyle(fontSize: 12),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => runCloudSync(context),
          ),
          const _SectionTitle('数据'),
          _tile(
            context,
            icon: Icons.cloud_download_outlined,
            title: '网商园档口数据',
            subtitle: '提交档口，管理员审核后下载商品（可选）',
            page: const SyncSettingsScreen(),
          ),
          _tile(
            context,
            icon: Icons.inventory_2_outlined,
            title: '本地商品库',
            subtitle: '查看已下载的商品',
            page: const ProductListScreen(),
          ),
          const _SectionTitle('打印'),
          _tile(
            context,
            icon: Icons.print_outlined,
            title: '打印设置',
            subtitle: '小票选项、连接打印机、模版',
            page: const PrinterSettingsScreen(),
          ),
          _tile(
            context,
            icon: Icons.tune,
            title: '高级设置',
            subtitle: '成本显示、币种、联想词',
            page: const AdvancedSettingsScreen(),
          ),
          const _SectionTitle('其他'),
          _tile(
            context,
            icon: Icons.history,
            title: '订单历史',
            subtitle: '查看历史订单、补打',
            page: const OrderHistoryScreen(),
          ),
          _tile(
            context,
            icon: Icons.info_outline,
            title: '关于',
            subtitle: AppConfig.versionFullDisplay,
            page: const AboutScreen(),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _tile(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required Widget page,
  }) {
    return ListTile(
      leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(subtitle, style: const TextStyle(fontSize: 12)),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => page),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.bold,
          color: Colors.grey.shade600,
        ),
      ),
    );
  }
}
