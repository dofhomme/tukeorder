import 'package:flutter/material.dart';

import '../services/demo_data_service.dart';
import '../services/sync_service.dart';
import '../utils/formatters.dart';

class SyncSettingsScreen extends StatefulWidget {
  const SyncSettingsScreen({super.key});

  @override
  State<SyncSettingsScreen> createState() => _SyncSettingsScreenState();
}

class _SyncSettingsScreenState extends State<SyncSettingsScreen> {
  final _urlCtrl = TextEditingController();
  final _tokenCtrl = TextEditingController();

  DateTime? _lastSync;
  bool _syncing = false;
  String _progress = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    _urlCtrl.text = await SyncService.instance.getApiUrl() ?? '';
    _tokenCtrl.text = await SyncService.instance.getApiToken() ?? '';
    _lastSync = await SyncService.instance.getLastSyncTime();
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    _tokenCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    await SyncService.instance.setApiUrl(_urlCtrl.text);
    await SyncService.instance.setApiToken(_tokenCtrl.text);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已保存')),
      );
    }
  }

  Future<void> _runSync() async {
    await _save();
    setState(() {
      _syncing = true;
      _progress = '准备中...';
    });
    final result = await SyncService.instance.pullProducts(onProgress: (s) {
      if (mounted) setState(() => _progress = s);
    });
    if (!mounted) return;
    setState(() {
      _syncing = false;
      _lastSync = result.time;
    });
    showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(result.success ? '同步成功' : '同步失败'),
        content: Text(result.success
            ? '共获取 ${result.total} 条数据，已写入 ${result.saved} 条。'
            : (result.error ?? '未知错误')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('好'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('远程数据同步')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('接口地址（GET 返回商品 JSON 数组）',
              style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          TextField(
            controller: _urlCtrl,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              hintText: 'https://example.com/api/products',
              prefixIcon: Icon(Icons.link),
            ),
          ),
          const SizedBox(height: 16),
          const Text('鉴权 Token（可选，Bearer）',
              style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          TextField(
            controller: _tokenCtrl,
            decoration: const InputDecoration(
              hintText: '留空表示不携带 Token',
              prefixIcon: Icon(Icons.vpn_key),
            ),
          ),
          const SizedBox(height: 24),
          Card(
            child: ListTile(
              leading: const Icon(Icons.access_time),
              title: const Text('上次同步时间'),
              subtitle: Text(_lastSync == null
                  ? '尚未同步'
                  : Formatters.dateTime(_lastSync!)),
            ),
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            icon: _syncing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.cloud_download),
            label: Text(_syncing ? _progress : '一键同步商品数据'),
            onPressed: _syncing ? null : _runSync,
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.save_outlined),
            label: const Text('仅保存设置'),
            onPressed: _syncing ? null : _save,
          ),
          const SizedBox(height: 24),
          const Divider(),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text('演示与维护',
                style: TextStyle(
                    fontWeight: FontWeight.bold, color: Colors.grey)),
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.science_outlined),
            label: const Text('加载 10 条演示商品'),
            onPressed: _syncing
                ? null
                : () async {
                    final n = await DemoDataService.seedSampleProducts();
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('已写入/更新 $n 条演示商品')),
                    );
                  },
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon:
                const Icon(Icons.delete_sweep_outlined, color: Colors.red),
            label: const Text('清空商品库',
                style: TextStyle(color: Colors.red)),
            onPressed: _syncing
                ? null
                : () async {
                    final yes = await showDialog<bool>(
                      context: context,
                      builder: (_) => AlertDialog(
                        title: const Text('清空所有商品？'),
                        content: const Text('该操作不可恢复，确认继续吗？'),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(context, false),
                            child: const Text('取消'),
                          ),
                          TextButton(
                            onPressed: () => Navigator.pop(context, true),
                            child: const Text('确认清空',
                                style: TextStyle(color: Colors.red)),
                          ),
                        ],
                      ),
                    );
                    if (yes != true) return;
                    final n = await DemoDataService.clearAllProducts();
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('已清空 $n 条商品')),
                    );
                  },
          ),
          const SizedBox(height: 24),
          const Card(
            color: Color(0xFFFFF8E1),
            child: Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                '接口数据示例（支持以下任一格式）:\n\n'
                '[\n  {"code":"A001","name":"商品1","price":12.5,"unit":"件"},\n  {"code":"A002","name":"商品2","price":8.0}\n]\n\n'
                '或：\n{ "data": [ {...}, {...} ] }\n\n'
                '字段名兼容中英文：code/货号、name/品名、'
                'price/价格、unit/单位、spec/规格、stock/库存、barcode/条码',
                style: TextStyle(fontSize: 12, color: Colors.brown),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
