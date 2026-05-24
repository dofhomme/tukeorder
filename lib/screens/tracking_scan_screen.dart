import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';

import '../utils/platform_helper.dart';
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
  MobileScannerController? _controller;

  String? _lastCode;
  DateTime? _lastAt;

  bool _starting = true;
  bool _cameraReady = false;
  String? _cameraError;

  bool get _canUseCamera => PlatformHelper.isMobile;

  @override
  void initState() {
    super.initState();
    _nos = List<String>.from(widget.initial);
    if (_canUseCamera) {
      _initCamera();
    } else {
      _starting = false;
    }
  }

  Future<void> _initCamera() async {
    setState(() {
      _starting = true;
      _cameraReady = false;
      _cameraError = null;
    });

    final status = await Permission.camera.request();
    if (!status.isGranted) {
      if (!mounted) return;
      setState(() {
        _starting = false;
        _cameraError = '需要相机权限才能扫描快递单，请手动输入单号';
      });
      return;
    }

    _controller?.dispose();
    final controller = MobileScannerController(
      autoStart: false,
      detectionSpeed: DetectionSpeed.normal,
      facing: CameraFacing.back,
    );

    try {
      await controller.start();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _controller = controller;
        _starting = false;
        _cameraReady = true;
      });
    } catch (e) {
      await controller.dispose();
      if (!mounted) return;
      setState(() {
        _starting = false;
        _cameraError = '相机启动失败，请手动输入单号或稍后重试';
      });
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  void _addCode(String raw) {
    final code = raw.trim();
    if (code.isEmpty || !mounted) return;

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
        SnackBar(
          content: Text('单号已存在：$code'),
          duration: const Duration(seconds: 1),
        ),
      );
      return;
    }

    setState(() => _nos.add(code));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('已添加：$code'),
        duration: const Duration(seconds: 1),
      ),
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
    if (!_canUseCamera) {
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
            child: _buildScannerArea(),
          ),
          Expanded(flex: 2, child: _buildListOnly()),
        ],
      ),
    );
  }

  Widget _buildScannerArea() {
    if (_starting) {
      return const ColoredBox(
        color: Colors.black,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: Colors.white),
              SizedBox(height: 16),
              Text('正在启动相机…', style: TextStyle(color: Colors.white70)),
            ],
          ),
        ),
      );
    }

    if (_cameraError != null || !_cameraReady || _controller == null) {
      return ColoredBox(
        color: Colors.black87,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.qr_code_scanner, color: Colors.white70, size: 48),
                const SizedBox(height: 16),
                Text(
                  _cameraError ?? '无法打开相机',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 15),
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: _initCamera,
                  icon: const Icon(Icons.refresh),
                  label: const Text('重试'),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: _manualAdd,
                  icon: const Icon(Icons.keyboard),
                  label: const Text('手动输入单号'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white54),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        MobileScanner(
          controller: _controller,
          errorBuilder: (context, error, child) {
            return ColoredBox(
              color: Colors.black87,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.error_outline,
                          color: Colors.white70, size: 48),
                      const SizedBox(height: 16),
                      Text(
                        _scanErrorMessage(error),
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white, fontSize: 15),
                      ),
                      const SizedBox(height: 20),
                      FilledButton.icon(
                        onPressed: _initCamera,
                        icon: const Icon(Icons.refresh),
                        label: const Text('重试'),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: _manualAdd,
                        icon: const Icon(Icons.keyboard),
                        label: const Text('手动输入单号'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white54),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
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
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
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
    );
  }

  String _scanErrorMessage(MobileScannerException error) {
    return switch (error.errorCode) {
      MobileScannerErrorCode.permissionDenied => '相机权限被拒绝，请在系统设置中允许相机权限',
      MobileScannerErrorCode.unsupported => '本设备不支持扫码，请手动输入单号',
      MobileScannerErrorCode.controllerUninitialized => '相机未就绪，请点重试',
      _ => '扫码失败，请重试或手动输入单号',
    };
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
                '已扫 ${_nos.length} 个单号',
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
                    manualOnly ? '当前环境请手动添加运单号' : '暂无单号，请扫描或手动添加',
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
