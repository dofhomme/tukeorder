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

  /// 标准串口调试自检（与常见十六进制测试一致）：
  /// `1B 40` 初始化 → `1B 61 01` 居中 → `Hello` → `0A×3` 换行走纸。
  static final Uint8List standardEscPosHelloTest = Uint8List.fromList([
    0x1B,
    0x40,
    0x1B,
    0x61,
    0x01,
    0x48,
    0x65,
    0x6C,
    0x6C,
    0x6F,
    0x0A,
    0x0A,
    0x0A,
  ]);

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

  /// 收尾：ESC d 进纸 + LF，避免内容留在缓冲区只走纸不出字。
  static void writeFinish(BytesBuilder buf, {int feedLines = 2}) {
    if (feedLines <= 0) return;
    buf.add([0x1B, 0x64, feedLines]);
    buf.add(lineEnding);
  }

  static Uint8List prepareForSend(Uint8List body) {
    if (body.isEmpty) return standardEscPosHelloTest;
    return body;
  }

  static List<int> encodeTextLine(String content) {
    final cleaned = content.replaceAll(RegExp(r'[\r\n]+'), ' ');
    return gbk_bytes.encode(cleaned);
  }
}
