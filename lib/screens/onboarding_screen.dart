import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import '../services/demo_data_service.dart';
import '../services/shop_settings_service.dart';
import '../utils/permission_helper.dart';
import '../utils/platform_helper.dart';

/// 首次启动引导页：店铺信息 → 蓝牙权限 → 加载演示数据
class OnboardingScreen extends StatefulWidget {
  /// 完成后回调
  final VoidCallback onFinished;

  const OnboardingScreen({super.key, required this.onFinished});

  static const String _kFinished = 'onboarding.finished';

  /// 检查是否已完成过引导
  static Future<bool> isFinished() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_kFinished) ?? false;
  }

  static Future<void> markFinished() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kFinished, true);
  }

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _pageCtrl = PageController();
  int _step = 0;

  // step 0：店铺信息
  final _shopNameCtrl = TextEditingController(text: AppConfig.defaultShopName);
  final _shopPhoneCtrl = TextEditingController();

  // step 2 状态
  bool _grantedPermission = false;
  bool _seededDemo = false;

  @override
  void dispose() {
    _pageCtrl.dispose();
    _shopNameCtrl.dispose();
    _shopPhoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _next() async {
    if (_step == 0) {
      // 保存店铺名
      await ShopSettingsService.instance.save(ShopSettings(
        name: _shopNameCtrl.text.trim().isEmpty
            ? AppConfig.defaultShopName
            : _shopNameCtrl.text.trim(),
        phone: _shopPhoneCtrl.text.trim().isEmpty
            ? null
            : _shopPhoneCtrl.text.trim(),
        footer: AppConfig.defaultFooter,
      ));
    }
    if (_step == 1 && PlatformHelper.isMobile && !_grantedPermission) {
      // 请求蓝牙权限
      final ok = await PermissionHelper.requestBluetoothPermissions();
      if (mounted) setState(() => _grantedPermission = ok);
      if (!ok) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('未授予权限，蓝牙打印将不可用。你也可以稍后在系统设置里手动授予。'),
          ),
        );
      }
    }
    if (_step >= 2) {
      await OnboardingScreen.markFinished();
      widget.onFinished();
      return;
    }
    setState(() => _step++);
    _pageCtrl.animateToPage(_step,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeInOut);
  }

  void _skip() async {
    await OnboardingScreen.markFinished();
    widget.onFinished();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Row(
                children: [
                  const Text(AppConfig.appName,
                      style: TextStyle(
                          fontSize: 18, fontWeight: FontWeight.bold)),
                  const Spacer(),
                  TextButton(
                    onPressed: _skip,
                    child: const Text('跳过'),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: List.generate(
                  3,
                  (i) => Expanded(
                    child: Container(
                      margin:
                          const EdgeInsets.symmetric(horizontal: 2, vertical: 12),
                      height: 4,
                      decoration: BoxDecoration(
                        color: i <= _step
                            ? Theme.of(context).colorScheme.primary
                            : Colors.grey.shade300,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: PageView(
                controller: _pageCtrl,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  _stepShop(),
                  _stepPermission(),
                  _stepData(),
                ],
              ),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: ElevatedButton.icon(
                  icon: const Icon(Icons.arrow_forward),
                  label: Text(_step >= 2 ? '开始使用' : '下一步'),
                  onPressed: _next,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------- Step 0: 店铺信息 ----------
  Widget _stepShop() {
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const Icon(Icons.store, size: 64, color: Colors.blue),
        const SizedBox(height: 16),
        const Text('Step 1 / 3 · 设置店铺信息',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            textAlign: TextAlign.center),
        const SizedBox(height: 8),
        const Text('店铺名会打印在每张小票的顶部',
            style: TextStyle(color: Colors.grey),
            textAlign: TextAlign.center),
        const SizedBox(height: 32),
        TextField(
          controller: _shopNameCtrl,
          decoration: const InputDecoration(
            labelText: '店铺名',
            prefixIcon: Icon(Icons.store_outlined),
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _shopPhoneCtrl,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(
            labelText: '联系电话（可选）',
            prefixIcon: Icon(Icons.phone_outlined),
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          '稍后还可以在「关于 → 店铺设置」中修改、上传 Logo。',
          style: TextStyle(fontSize: 12, color: Colors.grey),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }

  // ---------- Step 1: 蓝牙权限 ----------
  Widget _stepPermission() {
    final isMobile = PlatformHelper.isMobile;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Icon(
          _grantedPermission ? Icons.check_circle : Icons.bluetooth,
          size: 64,
          color: _grantedPermission ? Colors.green : Colors.blue,
        ),
        const SizedBox(height: 16),
        const Text('Step 2 / 3 · 蓝牙权限',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            textAlign: TextAlign.center),
        const SizedBox(height: 8),
        Text(
          isMobile
              ? '连接蓝牙打印机需要"附近设备 / 蓝牙 / 定位"权限。\n点击"下一步"会弹出系统授权框，请选"允许"。'
              : '当前为电脑预览模式，无需蓝牙权限。点"下一步"继续。',
          style: const TextStyle(color: Colors.grey, fontSize: 14),
          textAlign: TextAlign.center,
        ),
        if (_grantedPermission)
          const Padding(
            padding: EdgeInsets.only(top: 24),
            child: Text('✔ 已授予',
                style: TextStyle(
                    color: Colors.green, fontWeight: FontWeight.bold),
                textAlign: TextAlign.center),
          ),
      ],
    );
  }

  // ---------- Step 2: 加载演示数据 ----------
  Widget _stepData() {
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Icon(
          _seededDemo ? Icons.check_circle : Icons.inventory_2_outlined,
          size: 64,
          color: _seededDemo ? Colors.green : Colors.blue,
        ),
        const SizedBox(height: 16),
        const Text('Step 3 / 3 · 准备商品数据',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            textAlign: TextAlign.center),
        const SizedBox(height: 8),
        const Text(
          '可以先加载 10 条演示商品，立即体验开单流程；\n或者跳过，到「同步数据」页配置自己的接口。',
          style: TextStyle(color: Colors.grey, fontSize: 14),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 24),
        OutlinedButton.icon(
          icon: const Icon(Icons.science_outlined),
          label: Text(_seededDemo ? '已加载（再点一次会重置）' : '加载 10 条演示商品'),
          onPressed: () async {
            final n = await DemoDataService.seedSampleProducts();
            if (!mounted) return;
            setState(() => _seededDemo = true);
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('已写入/更新 $n 条演示商品')),
            );
          },
        ),
      ],
    );
  }
}
