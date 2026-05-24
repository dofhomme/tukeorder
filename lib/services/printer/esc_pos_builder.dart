import 'dart:typed_data';

import 'package:gbk_codec/gbk_codec.dart';
import 'package:image/image.dart' as img;

/// 直接生成 ESC/POS 字节流，用于通过 SPP 蓝牙发送到热敏打印机。
///
/// 设计要点：
/// - 中文走 GBK 编码（市面 99% 国产热敏机内置 GBK 字库）。
/// - 严格按字节构造命令，避免依赖任何第三方解析层。
/// - 不发送切纸/钱箱指令（便携蓝牙机一般无切刀）。
class EscPosBuilder {
  EscPosBuilder({this.paperWidthMm = 58}) {
    _init();
  }

  /// 58mm 纸宽 → 384 点；80mm → 576 点（标准 8 点/mm）。
  final int paperWidthMm;

  int get _dotsPerLine => paperWidthMm >= 80 ? 576 : 384;

  final BytesBuilder _buf = BytesBuilder();

  Uint8List build() => _buf.toBytes();

  // ===== 基础命令 =====

  /// 初始化打印机 + 进入中文模式 + 选 GBK 字符表。
  void _init() {
    _buf.add(const [0x1B, 0x40]); // ESC @ : initialize
    _buf.add(const [0x1B, 0x74, 15]); // ESC t 15 : China codepage (GB18030/GBK)
    _buf.add(const [0x1C, 0x26]); // FS &  : enter Chinese mode
    _buf.add(const [0x1B, 0x52, 15]); // ESC R 15 : China international charset
  }

  void rawBytes(List<int> data) => _buf.add(data);

  void linefeed([int count = 1]) {
    for (var i = 0; i < count; i++) {
      _buf.add(const [0x0A]);
    }
  }

  /// 完整结束：进纸 n 行（便于撕纸），不发送切刀指令。
  void feedAndFinish({int feedLines = 4}) {
    linefeed(feedLines);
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
    _buf.add(gbk_bytes.encode(content));
    if (zoom != 1) _size(1);
    if (bold) _bold(false);
    _buf.add(const [0x0A]);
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
    if (src.width > maxWidth) {
      final newH = (src.height * maxWidth / src.width).round();
      src = img.copyResize(src, width: maxWidth, height: newH);
    }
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
          // 透明像素当白色，否则用亮度阈值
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
    _buf.add(const [0x0A]);
  }
}

enum EscAlign { left, center, right }
