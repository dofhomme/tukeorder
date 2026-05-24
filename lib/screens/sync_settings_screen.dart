import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../config/app_config.dart';
import '../providers/auth_provider.dart';
import '../models/stall_application.dart';
import '../services/auth_service.dart';
import '../services/client_id_service.dart';
import '../services/demo_data_service.dart';
import '../services/stall_apply_service.dart';
import '../services/sync_service.dart';
import '../utils/formatters.dart';
import '../widgets/cloud_sync_action.dart';

/// 获取数据：用户提交档口 → 管理员采集审核 → 通过后下载
class SyncSettingsScreen extends StatefulWidget {
  const SyncSettingsScreen({super.key});

  @override
  State<SyncSettingsScreen> createState() => _SyncSettingsScreenState();
}

class _SyncSettingsScreenState extends State<SyncSettingsScreen> {
  final _platformCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _stallCtrl = TextEditingController();
  final _remarkCtrl = TextEditingController();

  String? _clientId;
  String? _loggedInPhone;
  StallApplication? _app;
  DateTime? _lastSync;
  bool _busy = false;
  bool _registerMode = false;
  String _progress = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final base = await StallApplyService.instance.ensurePlatformBaseUrl();
    _platformCtrl.text = base;
    final local = await StallApplyService.instance.loadLocal();
    _stallCtrl.text = local?.stallUrl ?? 'https://www.wsy.com/113154';
    _clientId = await ClientIdService.instance.getOrCreate();
    _loggedInPhone = await AuthService.instance.loggedInPhone;
    _phoneCtrl.text = _loggedInPhone ?? '';
    _app = local;
    _lastSync = await SyncService.instance.getLastSyncTime();
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _platformCtrl.dispose();
    _phoneCtrl.dispose();
    _passwordCtrl.dispose();
    _stallCtrl.dispose();
    _remarkCtrl.dispose();
    super.dispose();
  }

  Future<void> _savePlatform() async {
    await StallApplyService.instance.setPlatformBaseUrl(_platformCtrl.text);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('平台地址已保存')),
      );
    }
  }

  Future<void> _authSubmit() async {
    setState(() {
      _busy = true;
      _progress = _registerMode ? '注册中...' : '登录中...';
    });
    final r = _registerMode
        ? await AuthService.instance.register(
            phone: _phoneCtrl.text,
            password: _passwordCtrl.text,
          )
        : await AuthService.instance.login(
            phone: _phoneCtrl.text,
            password: _passwordCtrl.text,
          );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _loggedInPhone = r.ok ? _phoneCtrl.text.trim() : _loggedInPhone;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          r.ok
              ? (_registerMode ? '注册成功' : '登录成功')
              : (r.error ?? '失败'),
        ),
      ),
    );
  }

  Future<void> _logout() async {
    await context.read<AuthProvider>().logout();
    _passwordCtrl.clear();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已退出登录')),
      );
    }
  }

  Future<void> _submitStall() async {
    setState(() {
      _busy = true;
      _progress = '提交中...';
    });
    final r = await StallApplyService.instance.submitStall(
      stallUrl: _stallCtrl.text,
      remark: _remarkCtrl.text,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _app = r.app;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(r.ok
            ? '档口已提交，请等待管理员采集审核'
            : (r.error ?? '提交失败')),
      ),
    );
  }

  Future<void> _refreshStatus() async {
    setState(() {
      _busy = true;
      _progress = '查询状态...';
    });
    final r = await StallApplyService.instance.refreshStatus();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _app = r.app ?? _app;
    });
    if (r.error != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(r.error!)),
      );
    }
  }

  Future<void> _download() async {
    setState(() {
      _busy = true;
      _progress = '下载中...';
    });
    final result = await SyncService.instance.pullProducts(onProgress: (s) {
      if (mounted) setState(() => _progress = s);
    });
    if (!mounted) return;
    setState(() {
      _busy = false;
      _lastSync = result.time;
    });
    showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(result.success ? '下载成功' : '无法下载'),
        content: Text(result.success
            ? '共 ${result.total} 条，已写入本地 ${result.saved} 条（货号+批价）'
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

  Color _statusColor(StallApplyStatus s) {
    switch (s) {
      case StallApplyStatus.approved:
        return Colors.green.shade50;
      case StallApplyStatus.rejected:
        return Colors.red.shade50;
      case StallApplyStatus.pending:
      case StallApplyStatus.collecting:
        return Colors.orange.shade50;
      case StallApplyStatus.none:
        return Colors.grey.shade100;
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = _app?.status ?? StallApplyStatus.none;
    final canDownload = status == StallApplyStatus.approved;

    return Scaffold(
      appBar: AppBar(title: const Text('获取数据')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            color: Colors.indigo.shade50,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    '团队云端数据',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    '登录后同步商品、分类、店铺设置、订单到云端 MySQL，'
                    '重装 App 后登录可恢复。',
                    style: TextStyle(fontSize: 12, height: 1.45),
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    onPressed: _busy ? null : () => runCloudSync(context),
                    icon: const Icon(Icons.cloud_sync_outlined),
                    label: const Text('同步云端数据'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Card(
            color: Color(0xFFE8F5E9),
            child: Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                '安全说明\n\n'
                '本 App 不会要求您登录网商园，也不会在手机上采集网商园。\n'
                '您只需提交档口链接；管理员在授权环境下采集货号、批价，'
                '审核通过后您再下载到本机。',
                style: TextStyle(fontSize: 12, height: 1.45),
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Text('平台账号',
              style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          if (_loggedInPhone != null) ...[
            Card(
              color: Colors.blue.shade50,
              child: ListTile(
                leading: const Icon(Icons.account_circle, color: Colors.blue),
                title: Text('已登录：$_loggedInPhone'),
                subtitle: const Text('提交档口前须保持登录'),
                trailing: TextButton(
                  onPressed: _busy ? null : _logout,
                  child: const Text('退出'),
                ),
              ),
            ),
          ] else ...[
            TextField(
              controller: _phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: '手机号',
                prefixIcon: Icon(Icons.phone_android),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _passwordCtrl,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: '密码',
                prefixIcon: Icon(Icons.lock_outline),
                helperText: '商铺注册：手机号+密码；成员请用老板分配的账号登录',
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton(
                    onPressed: _busy
                        ? null
                        : () {
                            setState(() => _registerMode = false);
                            _authSubmit();
                          },
                    child: const Text('登录'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () {
                            setState(() => _registerMode = true);
                            _authSubmit();
                          },
                    child: const Text('商铺注册'),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 20),
          const Text('平台服务地址',
              style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          TextField(
            controller: _platformCtrl,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              hintText: 'https://api.imageok.cn',
              prefixIcon: Icon(Icons.dns_outlined),
              helperText: '默认 ${AppConfig.defaultPlatformApiUrl}',
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.save_outlined),
            label: const Text('保存平台地址'),
            onPressed: _busy ? null : _savePlatform,
          ),
          const SizedBox(height: 20),
          const Text('我的网商园档口',
              style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          TextField(
            controller: _stallCtrl,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              hintText: 'https://www.wsy.com/113154',
              prefixIcon: Icon(Icons.storefront_outlined),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _remarkCtrl,
            decoration: const InputDecoration(
              labelText: '备注（可选）',
              hintText: '档口名称、楼层等，方便管理员核对',
            ),
          ),
          const SizedBox(height: 12),
          if (_clientId != null)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text('本机编号', style: TextStyle(fontSize: 12)),
              subtitle: SelectableText(
                _clientId!,
                style: const TextStyle(fontSize: 11, fontFamily: 'monospace'),
              ),
              trailing: IconButton(
                icon: const Icon(Icons.copy, size: 20),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: _clientId!));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('已复制，可发给管理员核对')),
                  );
                },
              ),
            ),
          const SizedBox(height: 8),
          Card(
            color: _statusColor(status),
            child: ListTile(
              leading: Icon(
                canDownload ? Icons.verified : Icons.hourglass_top,
                color: canDownload ? Colors.green : Colors.orange,
              ),
              title: Text('审核状态：${status.label}'),
              subtitle: Text(
                _app?.adminMessage ??
                    (status == StallApplyStatus.none
                        ? '请先提交档口链接'
                        : '管理员采集完成后会变为「已通过」'),
              ),
            ),
          ),
          const SizedBox(height: 12),
          ElevatedButton.icon(
            icon: const Icon(Icons.send_outlined),
            label: const Text('提交档口申请'),
            onPressed: _busy || _loggedInPhone == null ? null : _submitStall,
          ),
          if (_loggedInPhone == null)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                '请先登录或注册后再提交档口',
                style: TextStyle(fontSize: 12, color: Colors.orange),
              ),
            ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.refresh),
            label: const Text('刷新审核状态'),
            onPressed: _busy ? null : _refreshStatus,
          ),
          const SizedBox(height: 20),
          Card(
            child: ListTile(
              leading: const Icon(Icons.access_time),
              title: const Text('上次下载时间'),
              subtitle: Text(_lastSync == null
                  ? '尚未下载'
                  : Formatters.dateTime(_lastSync!)),
            ),
          ),
          const SizedBox(height: 12),
          ElevatedButton.icon(
            icon: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.cloud_download),
            label: Text(
              _busy
                  ? _progress
                  : (canDownload ? '下载商品数据' : '下载商品数据（须已通过）'),
            ),
            onPressed: _busy || !canDownload ? null : _download,
          ),
          const SizedBox(height: 24),
          const Divider(),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text('演示',
                style: TextStyle(
                    fontWeight: FontWeight.bold, color: Colors.grey)),
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.science_outlined),
            label: const Text('加载 10 条演示商品'),
            onPressed: _busy
                ? null
                : () async {
                    final n = await DemoDataService.seedSampleProducts();
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('已写入 $n 条演示商品')),
                    );
                  },
          ),
        ],
      ),
    );
  }
}
