import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';

import '../widgets/tracking_no_dialog.dart';

/// 扫描快递单号（可连续扫多个）
class TrackingScanScreen extends StatefulWidget {
  const TrackingScanScreen({super.key, required this.initial});

  final List<String> initial;

  @override
  State<TrackingScanScreen> createState() => _TrackingScanScreenState();
}

class _TrackingScanScreenState extends State<TrackingScanScreen> {
  late List<String> _nos;
  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.normal,
    facing: CameraFacing.back,
  );
  String? _lastCode;
  DateTime? _lastAt;

  @override
  void initState() {
    super.initState();
    _nos = List<String>.from(widget.initial);
    if (!kIsWeb) {
      _ensureCamera();
    }
  }

  Future<void> _ensureCamera() async {
    final status = await Permission.camera.request();
    if (!status.isGranted && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('需要相机权限才能扫描快递单')),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _addCode(String raw) {
    final code = raw.trim();
    if (code.isEmpty) return;
    final now = DateTime.now();
    if (_lastCode == code &&
        _lastAt != null &&
        now.difference(_lastAt!) < const Duration(seconds: 2)) {
      return;
    }
    _lastCode = code;
    _lastAt = now;
    if (_nos.contains(code)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('单号已存在：$code'), duration: const Duration(seconds: 1)),
      );
      return;
    }
    setState(() => _nos.add(code));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已添加：$code'), duration: const Duration(seconds: 1)),
    );
  }

  Future<void> _manualAdd() async {
    final no = await showTrackingNoDialog(context);
    if (no != null) _addCode(no);
  }

  void _remove(String code) {
    setState(() => _nos.remove(code));
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) {
      return Scaffold(
        appBar: AppBar(title: const Text('录入运单号')),
        body: _buildListOnly(manualOnly: true),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('扫描快递单'),
        actions: [
          IconButton(
            tooltip: '手动输入',
            icon: const Icon(Icons.keyboard),
            onPressed: _manualAdd,
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, _nos),
            child: const Text('完成', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            flex: 3,
            child: Stack(
              fit: StackFit.expand,
              children: [
                MobileScanner(
                  controller: _controller,
                  onDetect: (capture) {
                    for (final b in capture.barcodes) {
                      final v = b.rawValue;
                      if (v != null && v.isNotEmpty) {
                        _addCode(v);
                        break;
                      }
                    }
                  },
                ),
                Positioned(
                  left: 24,
                  right: 24,
                  bottom: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Text(
                      '对准快递条码，可连续扫描多个单号',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white, fontSize: 13),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(flex: 2, child: _buildListOnly()),
        ],
      ),
    );
  }

  Widget _buildListOnly({bool manualOnly = false}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(
            children: [
              Text(
                '已扫 ${ _nos.length } 个单号',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: _manualAdd,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('手动添加'),
              ),
            ],
          ),
        ),
        Expanded(
          child: _nos.isEmpty
              ? Center(
                  child: Text(
                    manualOnly ? 'Web 预览请手动添加运单号' : '暂无单号，请扫描或手动添加',
                    style: TextStyle(color: Colors.grey.shade600),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  itemCount: _nos.length,
                  itemBuilder: (_, i) {
                    final code = _nos[i];
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: const Icon(Icons.qr_code_2),
                        title: Text(code),
                        trailing: IconButton(
                          icon: const Icon(Icons.close, color: Colors.red),
                          onPressed: () => _remove(code),
                        ),
                      ),
                    );
                  },
                ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: FilledButton(
              onPressed: () => Navigator.pop(context, _nos),
              child: Text('完成（${_nos.length} 个单号）'),
            ),
          ),
        ),
      ],
    );
  }
}
