import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../../models/print_options_settings.dart';
import 'esc_pos_compat.dart';

/// 直接生成 ESC/POS 字节流，用于通过 SPP 蓝牙发送到热敏打印机。
///
/// 设计要点：
/// - 中文走 GBK 编码（市面国产热敏机内置 GBK 字库）。
/// - 初始化走 [EscPosCompat] 多厂兼容序列。
/// - 换行使用 LF（0x0A），避免 CRLF 导致只走纸无字。
/// - 不发送切纸/钱箱指令（便携蓝牙机一般无切刀）。
class EscPosBuilder {
  EscPosBuilder({
    this.paperWidthMm = 58,
    PrintMode printMode = PrintMode.defaultMode,
    this.extraLineFeedsPerText = 0,
  }) {
    EscPosCompat.applyPrintModeInit(_buf, printMode);
  }

  /// 58mm 纸宽 → 384 点；80mm → 576 点（标准 8 点/mm）。
  final int paperWidthMm;

  /// 「打印缺失修正」：每行文字后额外进纸（0~20）。
  final int extraLineFeedsPerText;

  int get _dotsPerLine => paperWidthMm >= 80 ? 576 : 384;

  final BytesBuilder _buf = BytesBuilder();

  Uint8List build() => _buf.toBytes();

  void rawBytes(List<int> data) => _buf.add(data);

  void linefeed([int count = 1]) {
    for (var i = 0; i < count; i++) {
      _buf.add(EscPosCompat.lineEnding);
    }
  }

  /// 完整结束：打印缓冲 + 走纸 + 可选部分切纸（见 [EscPosCompat.writeFinish]）。
  void feedAndFinish({int feedLines = 4, bool partialCut = true}) {
    EscPosCompat.writeFinish(
      _buf,
      feedLines: feedLines,
      partialCut: partialCut,
    );
  }

  // ===== 样式 =====

  void _align(EscAlign a) {
    _buf.add([0x1B, 0x61, a.index]);
  }

  void _bold(bool on) {
    _buf.add([0x1B, 0x45, on ? 1 : 0]);
  }

  /// 字号倍宽倍高（zoom 1-4 都支持，1=普通，2=2 倍）。
  void _size(int zoom) {
    final n = (((zoom - 1).clamp(0, 7)) << 4) | ((zoom - 1).clamp(0, 7));
    _buf.add([0x1D, 0x21, n]); // GS ! n
  }

  // ===== 文本输出 =====

  /// 输出一行文本（自动换行）。
  void text(
    String content, {
    EscAlign align = EscAlign.left,
    bool bold = false,
    int zoom = 1,
  }) {
    _align(align);
    if (bold) _bold(true);
    if (zoom != 1) _size(zoom);
    _buf.add(EscPosCompat.encodeTextLine(content));
    if (zoom != 1) _size(1);
    if (bold) _bold(false);
    _buf.add(EscPosCompat.lineEnding);
    if (extraLineFeedsPerText > 0) {
      linefeed(extraLineFeedsPerText.clamp(0, 20));
    }
  }

  /// 整段文本：按 \n 拆行后逐行输出。
  void textBlock(
    String block, {
    EscAlign align = EscAlign.left,
    bool bold = false,
    int zoom = 1,
  }) {
    for (final raw in block.split('\n')) {
      final line = raw.replaceAll('\r', '');
      if (line.isEmpty) {
        linefeed();
      } else {
        text(line, align: align, bold: bold, zoom: zoom);
      }
    }
  }

  /// 居中分隔线（按纸宽自适应字符数）。
  void divider({String char = '-'}) {
    final n = paperWidthMm >= 80 ? 48 : 32;
    text(char * n, align: EscAlign.center);
  }

  // ===== 图片（光栅位图，GS v 0） =====

  /// 将图片缩放为不超过纸宽并以 1-bit 光栅形式发送。
  void image(img.Image source) {
    final maxWidth = _dotsPerLine;
    var src = source;
    if (src.width < 1 || src.height < 1) return;
    if (src.width > maxWidth) {
      final newH = (src.height * maxWidth / src.width).round();
      src = img.copyResize(src, width: maxWidth, height: newH);
    }
    if (src.width < 1 || src.height < 1) return;
    final widthBytes = (src.width + 7) >> 3;
    final paddedWidth = widthBytes * 8;
    final raster = Uint8List(widthBytes * src.height);
    for (var y = 0; y < src.height; y++) {
      for (var x = 0; x < paddedWidth; x++) {
        bool black = false;
        if (x < src.width) {
          final px = src.getPixel(x, y);
          final r = px.r.toDouble();
          final g = px.g.toDouble();
          final b = px.b.toDouble();
          final a = px.a.toDouble();
          if (a > 32) {
            final lum = 0.299 * r + 0.587 * g + 0.114 * b;
            black = lum < 160;
          }
        }
        if (black) {
          raster[y * widthBytes + (x >> 3)] |= 1 << (7 - (x & 7));
        }
      }
    }
    _align(EscAlign.center);
    _buf.add(const [0x1D, 0x76, 0x30, 0x00]); // GS v 0 m=0
    _buf.add([widthBytes & 0xFF, (widthBytes >> 8) & 0xFF]);
    _buf.add([src.height & 0xFF, (src.height >> 8) & 0xFF]);
    _buf.add(raster);
    _buf.add(EscPosCompat.lineEnding);
  }
}

enum EscAlign { left, center, right }
