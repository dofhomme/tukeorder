import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../config/app_config.dart';
import '../services/admin_service.dart';
import '../services/wsy/wsy_collect_service.dart';

/// 管理员：审核档口申请，一键采集货号+批价并上传
class AdminReviewScreen extends StatefulWidget {
  const AdminReviewScreen({super.key});

  @override
  State<AdminReviewScreen> createState() => _AdminReviewScreenState();
}

class _AdminReviewScreenState extends State<AdminReviewScreen> {
  final _cookieCtrl = TextEditingController();
  List<AdminStallRow> _rows = [];
  bool _busy = false;
  String _filter = 'pending';

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final cookie = await AdminService.instance.getWsyCookie();
    if (cookie != null) _cookieCtrl.text = cookie;
    await _load();
  }

  @override
  void dispose() {
    _cookieCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _busy = true);
    final r = await AdminService.instance.listStalls(status: _filter);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _rows = r.rows;
    });
    if (r.error != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(r.error!)),
      );
    }
  }

  Future<void> _saveCookie() async {
    await AdminService.instance.setWsyCookie(_cookieCtrl.text);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('网商园 Cookie 已保存')),
      );
    }
  }

  Future<void> _collectAndApprove(AdminStallRow row) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('一键采集并审核'),
        content: Text(
          '用户：${row.phone}\n'
          '档口：${row.stallUrl}\n\n'
          '将从网商园抓取货号+批价并上传，用户可下载。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('开始'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    setState(() => _busy = true);
    await AdminService.instance.setWsyCookie(_cookieCtrl.text);
    final collected = await WsyCollectService.instance.collect(
      stallUrl: row.stallUrl,
      cookie: _cookieCtrl.text,
    );
    if (!collected.ok) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(collected.error ?? '采集失败')),
      );
      return;
    }

    final uploaded = await AdminService.instance.uploadProducts(
      targetClientId: row.clientId,
      products: collected.products,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (uploaded.ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '已通过：上传 ${uploaded.count ?? collected.products.length} 个货号',
          ),
        ),
      );
      await _load();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(uploaded.error ?? '上传失败')),
      );
    }
  }

  Future<void> _reject(AdminStallRow row) async {
    setState(() => _busy = true);
    final r = await AdminService.instance.rejectStall(
      targetClientId: row.clientId,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(r.ok ? '已驳回' : (r.error ?? '失败'))),
    );
    if (r.ok) await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('审核数据'),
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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '管理员 ${AppConfig.adminPhone}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                const Text(
                  '网商园 Cookie（电脑浏览器登录 wsy.com 后 F12 复制）',
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
                const SizedBox(height: 4),
                TextField(
                  controller: _cookieCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    hintText: 'JSESSIONID=...',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    OutlinedButton(
                      onPressed: _saveCookie,
                      child: const Text('保存 Cookie'),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(value: 'pending', label: Text('待审')),
                          ButtonSegment(value: 'approved', label: Text('已通过')),
                          ButtonSegment(value: '', label: Text('全部')),
                        ],
                        selected: {_filter},
                        onSelectionChanged: (s) {
                          setState(() => _filter = s.first);
                          _load();
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (_busy) const LinearProgressIndicator(),
          Expanded(
            child: _rows.isEmpty
                ? const Center(child: Text('暂无申请记录'))
                : ListView.builder(
                    itemCount: _rows.length,
                    itemBuilder: (_, i) {
                      final row = _rows[i];
                      return Card(
                        margin: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '用户 ${row.phone}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                '状态：${row.status}',
                                style: TextStyle(
                                  color: row.status == 'pending'
                                      ? Colors.orange
                                      : Colors.green,
                                ),
                              ),
                              const SizedBox(height: 4),
                              SelectableText(
                                row.stallUrl,
                                style: const TextStyle(fontSize: 12),
                              ),
                              if (row.remark != null &&
                                  row.remark!.isNotEmpty)
                                Text('备注：${row.remark}',
                                    style: const TextStyle(fontSize: 12)),
                              Text(
                                'clientId: ${row.clientId}',
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontFamily: 'monospace',
                                  color: Colors.grey,
                                ),
                              ),
                              const SizedBox(height: 8),
                              if (row.status == 'pending') ...[
                                FilledButton.icon(
                                  onPressed: _busy
                                      ? null
                                      : () => _collectAndApprove(row),
                                  icon: const Icon(Icons.cloud_download),
                                  label: const Text('一键采集并审核通过'),
                                ),
                                TextButton(
                                  onPressed:
                                      _busy ? null : () => _reject(row),
                                  child: const Text('驳回'),
                                ),
                              ],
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
