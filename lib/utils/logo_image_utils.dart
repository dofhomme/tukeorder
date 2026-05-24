import 'dart:typed_data';
import 'dart:ui' as ui;

/// 热敏打印 Logo 预处理：按纸宽等比缩放，避免打印变形
class LogoImageUtils {
  LogoImageUtils._();

  /// 58mm 纸宽约 384 点，80mm 约 576 点（203 DPI）
  static int maxPrintWidthPx(int paperWidthMm) =>
      paperWidthMm >= 80 ? 576 : 384;

  static Future<Uint8List?> prepareForThermalPrint(
    Uint8List bytes, {
    required int paperWidthMm,
  }) async {
    try {
      final maxWidth = maxPrintWidthPx(paperWidthMm);
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final src = frame.image;

      if (src.width <= maxWidth) {
        final data = await src.toByteData(format: ui.ImageByteFormat.png);
        src.dispose();
        return data?.buffer.asUint8List();
      }

      final scale = maxWidth / src.width;
      final targetWidth = maxWidth;
      final targetHeight = (src.height * scale).round().clamp(1, 4096);

      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      canvas.drawImageRect(
        src,
        ui.Rect.fromLTWH(0, 0, src.width.toDouble(), src.height.toDouble()),
        ui.Rect.fromLTWH(
          0,
          0,
          targetWidth.toDouble(),
          targetHeight.toDouble(),
        ),
        ui.Paint(),
      );
      src.dispose();

      final picture = recorder.endRecording();
      final resized = await picture.toImage(targetWidth, targetHeight);
      picture.dispose();
      final data = await resized.toByteData(format: ui.ImageByteFormat.png);
      resized.dispose();
      return data?.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }
}
