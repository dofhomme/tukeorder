import 'dart:typed_data';

import 'package:gbk_codec/gbk_codec.dart';

import '../../models/print_options_settings.dart';

/// ESC/POS 多品牌便携热敏机兼容层（SPP 蓝牙串口通用）。
///
/// Android：RFCOMM UUID 00001101 → `OutputStream.write(byte[])`。
/// Windows：Outgoing COM → `WriteFile(Uint8List)`，字节流与 Android 相同。
///
/// 本 App **不经过** Windows 打印后台（Print Spooler），直接向 COM 灌 ESC/POS 字节。
/// 文本必须用 GBK/ASCII 字节；行尾仅 LF(0x0A)；禁止 UTF-16 或块间插入额外 0x0A。
class EscPosCompat {
  EscPosCompat._();

  static const List<int> lineEnding = [0x0A];

  static final Uint8List probeBytes = Uint8List.fromList([0x1B, 0x40]);

  /// 标准串口调试自检（须在串口工具勾选 **HEX 发送**，勿当 ASCII 字符串发）。
  static Uint8List get standardEscPosHelloTest {
    final b = BytesBuilder();
    b.add(const [0x1B, 0x40, 0x1B, 0x61, 0x01]);
    b.add('Hello'.codeUnits);
    writeFinish(b, feedLines: 3, partialCut: false);
    return b.toBytes();
  }

  /// 连接/通道探针（与 [standardEscPosHelloTest] 相同）。
  static Uint8List channelProbe() => standardEscPosHelloTest;

  static Uint8List minimalAsciiSelfTest() => standardEscPosHelloTest;

  /// 默认：ESC @ + 代码页 16（GBK），与插件历史逻辑一致，避免 FS& 导致部分机停纸。
  static void writeStandardInit(BytesBuilder buf) {
    buf.add(const [0x1B, 0x40]);
    buf.add(const [0x1C, 0x2E]);
    buf.add(const [0x1B, 0x74, 0x10]);
  }

  /// 兼容模式：额外字符集指令（部分老款需要）。
  static void writeCompatibleInit(BytesBuilder buf) {
    writeStandardInit(buf);
    buf.add(const [0x1B, 0x52, 0x0F]);
  }

  static void writeAsciiInit(BytesBuilder buf) {
    buf.add(const [0x1B, 0x40]);
  }

  static void applyPrintModeInit(BytesBuilder buf, PrintMode mode) {
    switch (mode) {
      case PrintMode.compat:
        writeCompatibleInit(buf);
        break;
      case PrintMode.dense:
        writeAsciiInit(buf);
        break;
      case PrintMode.defaultMode:
        writeStandardInit(buf);
        break;
    }
  }

  /// 收尾：打印并走纸，避免排版数据留在缓冲区只动 0.5cm 后停住。
  ///
  /// - [ESC d n] 打印缓冲并进纸 n 行
  /// - 0A×4 额外换行（多数便携机靠 LF 触发真正出纸）
  /// - [GS V 66 00] 走纸后部分切纸（无切刀机型通常忽略，无害）
  static void writeFinish(
    BytesBuilder buf, {
    int feedLines = 4,
    bool partialCut = true,
  }) {
    final n = feedLines.clamp(1, 10);
    buf.add([0x1B, 0x64, n]);
    for (var i = 0; i < 4; i++) {
      buf.add(lineEnding);
    }
    if (partialCut) {
      buf.add(const [0x1D, 0x56, 0x42, 0x00]);
    }
  }

  /// 合并多段 ESC/POS 后统一收尾（整单一次写入，避免分包中途停纸）。
  static Uint8List mergePrintJob(List<Uint8List> segments) {
    final b = BytesBuilder();
    for (final part in segments) {
      if (part.isNotEmpty) b.add(part);
    }
    writeFinish(b);
    return b.toBytes();
  }

  /// 在已有字节流末尾追加标准收尾（用于单段任务兜底）。
  static Uint8List ensureTrailingFinish(Uint8List body) {
    if (body.isEmpty) return body;
    final b = BytesBuilder()..add(body);
    writeFinish(b);
    return b.toBytes();
  }

  static Uint8List prepareForSend(Uint8List body) {
    if (body.isEmpty) return standardEscPosHelloTest;
    return body;
  }

  /// 若内容为「1B 40 …」十六进制串，解析为原始字节（勿当 ASCII 发送）。
  static Uint8List? tryParseHexEscPos(String text) {
    final raw = text.trim();
    if (raw.isEmpty) return null;
    if (!RegExp(r'1[Bb]|1[Dd]|0[Aa]').hasMatch(raw)) return null;
    final hex = raw.replaceAll(RegExp(r'[^0-9A-Fa-f]'), '');
    if (hex.length < 4 || hex.length % 2 != 0) {
      return null;
    }
    final nonHex = raw.replaceAll(RegExp(r'[0-9A-Fa-f\s]'), '');
    if (nonHex.isNotEmpty && nonHex.length > raw.length * 0.15) {
      return null;
    }
    final out = Uint8List(hex.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }

  static List<int> encodeTextLine(String content) {
    final cleaned = content.replaceAll(RegExp(r'[\r\n]+'), ' ');
    return gbk_bytes.encode(cleaned);
  }
}
