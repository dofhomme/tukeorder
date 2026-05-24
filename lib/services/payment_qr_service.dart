import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:qr/qr.dart';

/// 微信 / 支付宝收款码：扫描绑定并生成可支付的标准二维码图片
class PaymentQrService {
  PaymentQrService._();
  static final PaymentQrService instance = PaymentQrService._();

  static bool isWeChatPayload(String raw) {
    final s = raw.toLowerCase();
    return s.contains('wxp://') ||
        s.contains('wx.tenpay.com') ||
        s.contains('weixin://') ||
        s.contains('payapp.wechat') ||
        s.contains('u.wechat.com');
  }

  static bool isAlipayPayload(String raw) {
    final s = raw.toLowerCase();
    return s.contains('qr.alipay.com') ||
        s.contains('alipay.com') ||
        s.contains('alipays://') ||
        s.contains('render.alipay.com');
  }

  static bool looksLikePaymentPayload(String raw) {
    final t = raw.trim();
    if (t.isEmpty) return false;
    return isWeChatPayload(t) || isAlipayPayload(t);
  }

  /// 校验扫码内容与目标渠道是否匹配；返回 null 表示通过
  static String? validateForChannel(String payload, {required bool wechat}) {
    final t = payload.trim();
    if (t.isEmpty) return '未识别到收款码内容';
    if (!looksLikePaymentPayload(t)) {
      return '请扫描微信或支付宝个人/商家收款码';
    }
    if (wechat && isAlipayPayload(t) && !isWeChatPayload(t)) {
      return '当前为支付宝收款码，请扫描微信收款码';
    }
    if (!wechat && isWeChatPayload(t) && !isAlipayPayload(t)) {
      return '当前为微信收款码，请扫描支付宝收款码';
    }
    return null;
  }

  /// 从收款码文本生成 PNG 并保存，返回本地路径
  Future<String> bindFromPayload(
    String payload, {
    required bool wechat,
  }) async {
    final err = PaymentQrService.validateForChannel(payload, wechat: wechat);
    if (err != null) throw PaymentQrException(err);

    final path = await _generatePng(payload.trim(), wechat ? 'wechat' : 'alipay');
    if (path == null || path.isEmpty) {
      throw PaymentQrException('生成收款二维码失败');
    }
    return path;
  }

  /// 从相册图片识别收款码并绑定
  Future<String> bindFromImageFile(
    String imagePath, {
    required bool wechat,
  }) async {
    if (kIsWeb) {
      throw PaymentQrException('Web 预览请使用扫描绑定');
    }
    final controller = MobileScannerController(autoStart: false);
    try {
      final capture = await controller.analyzeImage(imagePath);
      String? payload;
      for (final b in capture?.barcodes ?? const []) {
        final v = b.rawValue?.trim();
        if (v != null && v.isNotEmpty) {
          payload = v;
          break;
        }
      }
      if (payload == null) {
        throw PaymentQrException('图片中未识别到收款二维码');
      }
      return bindFromPayload(payload, wechat: wechat);
    } finally {
      await controller.dispose();
    }
  }

  Future<String?> _generatePng(String data, String namePrefix) async {
    if (kIsWeb) return null;

    final qrCode = QrCode(
      payload: QrPayload.fromString(data),
      errorCorrectLevel: QrErrorCorrectLevel.medium,
    );
    final qrImage = QrImage(qrCode);
    final moduleCount = qrImage.moduleCount;
    const targetSize = 256;
    final pixelPerModule = (targetSize / moduleCount).ceil().clamp(1, 32);
    final size = pixelPerModule * moduleCount;

    final image = img.Image(width: size, height: size);
    img.fill(image, color: img.ColorRgb8(255, 255, 255));

    for (var row = 0; row < moduleCount; row++) {
      for (var col = 0; col < moduleCount; col++) {
        if (qrImage.isDark(row, col)) {
          img.fillRect(
            image,
            x1: col * pixelPerModule,
            y1: row * pixelPerModule,
            x2: (col + 1) * pixelPerModule - 1,
            y2: (row + 1) * pixelPerModule - 1,
            color: img.ColorRgb8(0, 0, 0),
          );
        }
      }
    }

    final pngBytes = img.encodePng(image);
    final dir = await _storageDir();
    final file = File(
      p.join(dir, '${namePrefix}_${DateTime.now().millisecondsSinceEpoch}.png'),
    );
    await file.writeAsBytes(pngBytes, flush: true);
    return file.path;
  }

  Future<String> _storageDir() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(base.path, 'payment_qr'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir.path;
  }
}

class PaymentQrException implements Exception {
  PaymentQrException(this.message);
  final String message;

  @override
  String toString() => message;
}
