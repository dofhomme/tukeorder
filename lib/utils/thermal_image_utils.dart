import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// 热敏机图片预处理（收款码等）
class ThermalImageUtils {
  ThermalImageUtils._();

  /// 58mm 约 180px、80mm 约 260px，可扫描且不会占满纸宽
  static int qrPrintSizePx(int paperWidthMm) =>
      paperWidthMm >= 80 ? 260 : 180;

  /// 将 PNG/JPEG 缩放到适合热敏打印的收款码尺寸
  static Uint8List? prepareQrForPrint(
    Uint8List bytes, {
    required int paperWidthMm,
  }) {
    try {
      final decoded = img.decodeImage(bytes);
      if (decoded == null) return null;
      final size = qrPrintSizePx(paperWidthMm);
      final resized = img.copyResize(
        decoded,
        width: size,
        height: size,
        interpolation: img.Interpolation.nearest,
      );
      return Uint8List.fromList(img.encodePng(resized));
    } catch (_) {
      return null;
    }
  }
}
