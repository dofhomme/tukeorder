import 'package:flutter/material.dart';

import '../models/advanced_settings.dart';
import '../services/advanced_settings_service.dart';
import '../widgets/settings_radio_toggle.dart';

/// 高级设置（截图样式）
class AdvancedSettingsScreen extends StatefulWidget {
  const AdvancedSettingsScreen({super.key});

  @override
  State<AdvancedSettingsScreen> createState() => _AdvancedSettingsScreenState();
}

class _AdvancedSettingsScreenState extends State<AdvancedSettingsScreen> {
  AdvancedSettings _s = AdvancedSettings.defaults;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = await AdvancedSettingsService.instance.load();
    if (mounted) {
      setState(() {
        _s = s;
        _loading = false;
      });
    }
  }

  Future<void> _update(AdvancedSettings next) async {
    setState(() => _s = next);
    await AdvancedSettingsService.instance.save(next);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('高级设置')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              children: [
                SettingsRadioToggle(
                  title: '输入商品或扫码自动显示成本：',
                  subtitle: '开启之后显示我的商品成本',
                  value: _s.showCostOnInput,
                  onChanged: (v) => _update(_s.copyWith(showCostOnInput: v)),
                ),
                const Divider(height: 1),
                SettingsRadioToggle(
                  title: '订单保存之后自动出库：',
                  subtitle: '开启之后保存订单同时自动出库',
                  value: _s.autoStockOutOnSave,
                  onChanged: (v) => _update(_s.copyWith(autoStockOutOnSave: v)),
                ),
                const Divider(height: 1),
                SettingsRadioToggle(
                  title: '打印时间：',
                  subtitle: '开启之后打印当前时间',
                  value: _s.printTime,
                  onChanged: (v) => _update(_s.copyWith(printTime: v)),
                ),
                const Divider(height: 1),
                SettingsRadioToggle(
                  title: '打印总金额抹零：',
                  subtitle: '开启之后总金额取整数',
                  value: _s.roundTotalAmount,
                  onChanged: (v) => _update(_s.copyWith(roundTotalAmount: v)),
                ),
                const Divider(height: 1),
                SettingsRadioToggle(
                  title: '打印条形码：',
                  subtitle: '开启之后打印商品条形码',
                  value: _s.printBarcode,
                  onChanged: (v) => _update(_s.copyWith(printBarcode: v)),
                ),
                const Divider(height: 1),
                SettingsRadioToggle(
                  title: '商品名联想词：',
                  subtitle: '开启之后会有联想词提示',
                  value: _s.productNameSuggestions,
                  onChanged: (v) =>
                      _update(_s.copyWith(productNameSuggestions: v)),
                ),
                const Divider(height: 1),
                SettingsRadioToggle(
                  title: '显示成本利润：',
                  subtitle: '开启之后首页显示成本利润',
                  value: _s.showCostProfitOnHome,
                  onChanged: (v) =>
                      _update(_s.copyWith(showCostProfitOnHome: v)),
                ),
                const Divider(height: 1),
                SettingsCurrencyPicker(
                  value: _s.currency,
                  onChanged: (c) => _update(_s.copyWith(currency: c)),
                ),
                const SizedBox(height: 24),
              ],
            ),
    );
  }
}
