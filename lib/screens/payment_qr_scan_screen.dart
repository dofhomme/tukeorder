import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';

import '../services/payment_qr_service.dart';
import '../utils/platform_helper.dart';

/// 扫描微信 / 支付宝收款码（扫一次即返回内容）
class PaymentQrScanScreen extends StatefulWidget {
  const PaymentQrScanScreen({super.key, required this.wechat});

  final bool wechat;

  @override
  State<PaymentQrScanScreen> createState() => _PaymentQrScanScreenState();
}

class _PaymentQrScanScreenState extends State<PaymentQrScanScreen> {
  MobileScannerController? _controller;
  bool _starting = true;
  bool _done = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (PlatformHelper.isMobile) {
      _initCamera();
    } else {
      _starting = false;
      _error = '当前环境请从相册选择收款码图片';
    }
  }

  Future<void> _initCamera() async {
    setState(() {
      _starting = true;
      _error = null;
    });
    final status = await Permission.camera.request();
    if (!status.isGranted) {
      if (!mounted) return;
      setState(() {
        _starting = false;
        _error = '需要相机权限才能扫描收款码';
      });
      return;
    }

    _controller?.dispose();
    final controller = MobileScannerController(autoStart: false);
    try {
      await controller.start();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _controller = controller;
        _starting = false;
      });
    } catch (_) {
      await controller.dispose();
      if (!mounted) return;
      setState(() {
        _starting = false;
        _error = '相机启动失败';
      });
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_done || !mounted) return;
    for (final b in capture.barcodes) {
      final raw = b.rawValue?.trim();
      if (raw == null || raw.isEmpty) continue;

      final err = PaymentQrService.validateForChannel(
        raw,
        wechat: widget.wechat,
      );
      if (err != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(err), duration: const Duration(seconds: 2)),
        );
        continue;
      }

      _done = true;
      Navigator.pop(context, raw);
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.wechat ? '扫描微信收款码' : '扫描支付宝收款码';
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_starting) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null || _controller == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error ?? '无法打开相机', textAlign: TextAlign.center),
              const SizedBox(height: 16),
              if (PlatformHelper.isMobile)
                FilledButton(onPressed: _initCamera, child: const Text('重试')),
            ],
          ),
        ),
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        MobileScanner(
          controller: _controller,
          onDetect: _onDetect,
          errorBuilder: (context, error, child) => Center(
            child: Text(
              '扫码失败，请重试',
              style: TextStyle(color: Colors.white.withValues(alpha: 0.9)),
            ),
          ),
        ),
        Positioned(
          left: 24,
          right: 24,
          bottom: 32,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.black54,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              widget.wechat
                  ? '对准微信「收付款 → 二维码收款」中的收款码'
                  : '对准支付宝「收钱」中的收款码',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 14),
            ),
          ),
        ),
      ],
    );
  }
}
