import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../config/app_colors.dart';
import '../widgets/app_page_ui.dart';
import '../config/app_config.dart';
import '../providers/auth_provider.dart';
import '../providers/sales_sheet_provider.dart';
import '../services/app_update_service.dart';
import '../services/app_version_service.dart';
import '../services/auth_service.dart';
import '../widgets/app_update_dialog.dart';
import '../widgets/cloud_sync_action.dart';
import '../services/local_data_reset_service.dart';
import '../services/client_id_service.dart';
import '../services/permission_service.dart';
import '../services/shop_settings_service.dart';
import '../services/team_service.dart';
import '../widgets/logo_preview_stub.dart'
    if (dart.library.io) '../widgets/logo_preview_io.dart' as logo_preview;
import '../utils/platform_helper.dart';
import 'admin_users_screen.dart';
import 'order_history_screen.dart';
import 'printer_settings_screen.dart';
import 'recycle_bin_screen.dart';
import 'shop_settings_screen.dart';
import 'team_screen.dart';
import '../utils/app_toast.dart';

/// 底部栏：我的（资料、常用功能）
class MineTabScreen extends StatefulWidget {
  const MineTabScreen({super.key});

  @override
  State<MineTabScreen> createState() => _MineTabScreenState();
}

class _MineTabScreenState extends State<MineTabScreen> {
  bool _isAdmin = false;
  String? _displayName;
  String? _logoPath;
  String? _loggedInPhone;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final admin = await AuthService.instance.isAdmin;
    final phone = await AuthService.instance.loggedInPhone;
    if (await AuthService.instance.isLoggedIn) {
      await TeamService.instance.refreshTeamAndShopFromServer();
    }
    final profile = PermissionService.profile;
    final shop = await ShopSettingsService.instance.load();
    final clientId = await ClientIdService.instance.getOrCreate();
    final shortId = clientId.replaceAll('-', '').toUpperCase();
    final profileName = profile.displayName.trim();
    final name = profileName.isNotEmpty
        ? profileName
        : (shop.name.trim().isNotEmpty && shop.name != AppConfig.defaultShopName
            ? shop.name
            : (phone != null && phone.length >= 4
                ? phone.substring(phone.length - 4)
                : shortId.substring(shortId.length - 4)));
    if (mounted) {
      setState(() {
        _isAdmin = admin;
        _displayName = name;
        _logoPath = shop.logoPath;
        _loggedInPhone = phone;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      body: Column(
        children: [
          _profileHeader(context),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
              children: [
                _menuCard(context),
                if (_isAdmin) ...[
                  const SizedBox(height: 12),
                  _adminCard(context),
                ],
                const SizedBox(height: 20),
                _logoutButton(context),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _profileHeader(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(16, top + 8, 16, 28),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppColors.toolbarBlue, AppColors.toolbarBlueDark],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Center(
            child: Text(
              '我的',
              style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              GestureDetector(
                onTap: () => _open(const ShopSettingsScreen()),
                child: CircleAvatar(
                  radius: 28,
                  backgroundColor: Colors.white24,
                  child: ClipOval(
                    child: _logoPath != null && _logoPath!.isNotEmpty
                        ? SizedBox(
                            width: 56,
                            height: 56,
                            child: logo_preview.buildLogoPreview(
                              _logoPath!,
                              width: 56,
                              height: 56,
                            ),
                          )
                        : const Icon(Icons.person, color: Colors.white, size: 32),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: GestureDetector(
                  onTap: () => _open(const ShopSettingsScreen()),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _displayName ?? '…',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if (_loggedInPhone != null)
                        Text(
                          _loggedInPhone!,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              _teamButton(),
            ],
          ),
          const SizedBox(height: 14),
          GestureDetector(
            onTap: () => _toast('当前仅支持中文(简体)'),
            child: const Text(
              '语言: 中文(简体)  ⇌',
              style: TextStyle(color: Colors.white70, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  Widget _teamButton() {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _open(const TeamScreen()),
        borderRadius: BorderRadius.circular(20),
        child: Ink(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF7E57C2), Color(0xFF42A5F5)],
            ),
            borderRadius: BorderRadius.circular(20),
          ),
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.groups_2, color: Colors.white, size: 18),
                SizedBox(width: 4),
                Text(
                  '我的团队',
                  style: TextStyle(color: Colors.white, fontSize: 13),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _menuCard(BuildContext context) {
    return Transform.translate(
      offset: const Offset(0, -16),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        elevation: 1,
        shadowColor: Colors.black12,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  AppSectionTitle('常用功能'),
                ],
              ),
              const SizedBox(height: 4),
              _MenuTile(
                icon: Icons.cloud_sync_outlined,
                iconBg: const Color(0xFFE8EAF6),
                iconColor: const Color(0xFF5C6BC0),
                title: '同步云端数据',
                onTap: () => runCloudSync(context),
              ),
              _MenuTile(
                icon: Icons.receipt_long,
                iconBg: const Color(0xFFFFF3E0),
                iconColor: const Color(0xFFFF9800),
                title: PermissionService.orderListTitle,
                onTap: () => _open(const OrderHistoryScreen()),
              ),
              _MenuTile(
                icon: Icons.print,
                iconBg: const Color(0xFFE3F2FD),
                iconColor: AppColors.toolbarButtonBlue,
                title: '打印设置',
                onTap: () => _open(const PrinterSettingsScreen()),
              ),
              _MenuTile(
                icon: Icons.delete_outline,
                iconBg: const Color(0xFFE1F5FE),
                iconColor: const Color(0xFF03A9F4),
                title: '回收站',
                onTap: () => _open(const RecycleBinScreen()),
              ),
              if (AppUpdateService.instance.isSupported)
                _MenuTile(
                  icon: Icons.system_update_outlined,
                  iconBg: const Color(0xFFE8F5E9),
                  iconColor: const Color(0xFF4CAF50),
                  title: '检查更新',
                  trailing: Text(
                    AppVersionService.versionDisplay,
                    style: TextStyle(
                      color: Colors.grey.shade600,
                      fontSize: 13,
                    ),
                  ),
                  onTap: () => AppUpdateDialog.showIfNeeded(context, manual: true),
                ),
              _MenuTile(
                icon: Icons.headset_mic_outlined,
                iconBg: const Color(0xFFE3F2FD),
                iconColor: AppColors.toolbarButtonBlue,
                title: '联系客服',
                trailing: const Text(
                  'VX: ${AppConfig.customerServiceWechat}',
                  style: TextStyle(
                    color: AppColors.toolbarButtonBlue,
                    fontSize: 13,
                  ),
                ),
                onTap: () {
                  Clipboard.setData(
                    const ClipboardData(text: AppConfig.customerServiceWechat),
                  );
                  _toast('已复制客服微信');
                },
              ),
              _MenuTile(
                icon: Icons.cleaning_services_outlined,
                iconBg: const Color(0xFFE3F2FD),
                iconColor: AppColors.toolbarButtonBlue,
                title: '清除缓存(慎用)',
                onTap: _confirmClearCache,
              ),
              _aboutSection(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _aboutSection() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 16, 8, 8),
      child: Column(
        children: [
          const Divider(height: 1),
          const SizedBox(height: 16),
          CircleAvatar(
            radius: 28,
            backgroundColor: AppColors.toolbarButtonBlue.withValues(alpha: 0.12),
            child: const Icon(
              Icons.receipt_long,
              color: AppColors.toolbarButtonBlue,
              size: 32,
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            AppConfig.appName,
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            AppVersionService.versionFullDisplay,
            style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
          ),
          const SizedBox(height: 8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.store_outlined, size: 22),
            title: const Text('店铺设置', style: TextStyle(fontSize: 14)),
            subtitle: const Text('店铺名 / 地址 / 电话', style: TextStyle(fontSize: 12)),
            trailing: const Icon(Icons.chevron_right, size: 20),
            onTap: () => _open(const ShopSettingsScreen()),
          ),
          if (PlatformHelper.isDemoMode)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                '当前为演示模式，打印仅弹出预览',
                style: TextStyle(fontSize: 12, color: Colors.orange.shade800),
              ),
            ),
          Text(
            '© ${DateTime.now().year} ${AppConfig.author}',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
          ),
          const SizedBox(height: 4),
          Text(
            '${AppConfig.author} 版权所有',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
          ),
        ],
      ),
    );
  }

  Widget _adminCard(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      elevation: 1,
      shadowColor: Colors.black12,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '管理员',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
            ),
            _MenuTile(
              icon: Icons.people_outline,
              iconBg: const Color(0xFFE3F2FD),
              iconColor: AppColors.toolbarButtonBlue,
              title: '用户管理',
              onTap: () => _open(const AdminUsersScreen()),
            ),
          ],
        ),
      ),
    );
  }

  Widget _logoutButton(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 48,
      child: FilledButton(
        onPressed: _logout,
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.toolbarButtonBlue,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
        ),
        child: const Text('退出登录', style: TextStyle(fontSize: 16)),
      ),
    );
  }

  Future<void> _confirmClearCache() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清除缓存'),
        content: const Text(
          '将清除本机全部本地业务数据并恢复默认设置，包括：\n'
          '· 商品、订单、客户、出入库记录、个人价表\n'
          '· 打印模版、高级设置、店铺资料等\n\n'
          '不会退出登录。清除后会自动从云端同步商品、店铺与订单；'
          '也可在「店铺设置」保存后或「同步云端数据」手动同步。\n'
          '打印、高级等其它设置需您重新配置。\n\n'
          '此操作不可撤销，确定继续？',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.orange),
            child: const Text('清除并同步'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(
            children: [
              CircularProgressIndicator(),
              SizedBox(width: 20),
              Expanded(child: Text('正在清除并同步云端数据…')),
            ],
          ),
        ),
      ),
    );

    final result = await LocalDataResetService.instance.resetAndSyncFromCloud();

    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop();

    context.read<SalesSheetProvider>().clearAll(keepUndo: false);

    if (result.ok) {
      final msg = result.syncMessage ?? '本地已恢复默认';
      _toast('清除完成。$msg');
    } else {
      _toast(
        '本地已清除；云端同步失败：${result.error ?? "请检查网络后在「同步数据」重试"}',
      );
    }
  }

  Future<void> _logout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('退出登录'),
        content: const Text('确定退出当前账号？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('退出'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    if (!mounted) return;
    await context.read<AuthProvider>().logout();
  }

  Future<void> _open(Widget page) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => page),
    );
    await _reload();
  }

  void _toast(String msg) {
    AppToast.info(context, msg);
  }
}

class _MenuTile extends StatelessWidget {
  const _MenuTile({
    required this.icon,
    required this.iconBg,
    required this.iconColor,
    required this.title,
    required this.onTap,
    this.trailing,
  });

  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final String title;
  final Widget? trailing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: iconBg,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, color: iconColor, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 15,
                  color: Color(0xFF333333),
                ),
              ),
            ),
            trailing ??
                Icon(Icons.chevron_right, color: Colors.grey.shade400),
          ],
        ),
      ),
    );
  }
}
