import 'dart:typed_data';

import 'package:gbk_codec/gbk_codec.dart';

/// ESC/POS 多品牌便携热敏机兼容层（SPP 蓝牙串口通用）。
///
/// Android：经典蓝牙 RFCOMM UUID 00001101 → OutputStream.write(byte[])。
/// Windows：配对后 Outgoing COM → WriteFile(Uint8List)，协议字节流与 Android 相同。
///
/// 注意：行尾必须用 **LF (0x0A)**；文本必须用 **GBK/ASCII 字节**，禁止 UTF-16 Write。
class EscPosCompat {
  EscPosCompat._();

  /// ESC/POS 标准换行（勿用 CR+LF）。
  static const List<int> lineEnding = [0x0A];

  /// 连接探测：单次复位即可。
  static final Uint8List probeBytes = Uint8List.fromList([0x1B, 0x40]);

  /// 最小 ASCII 自检包：ESC @ + Hello + LF（用于排查编码/指令问题）。
  static Uint8List minimalAsciiSelfTest() {
    return Uint8List.fromList([
      0x1B,
      0x40,
      ...'Hello'.codeUnits,
      0x0A,
    ]);
  }

  /// 写入 [EscPosBuilder]：一次复位 + 中文模式 + GBK 代码页。
  static void writeCompatibleInit(BytesBuilder buf) {
    buf.add(const [0x1B, 0x40]); // ESC @ 复位
    buf.add(const [0x1C, 0x26]); // FS & 中文
    buf.add(const [0x1B, 0x74, 15]); // ESC t 15 GBK
    buf.add(const [0x1B, 0x52, 15]); // ESC R 15 中国
  }

  /// 仅 ASCII 初始化（部分固件对 FS& / 代码页敏感，走纸无字时可降级）。
  static void writeAsciiInit(BytesBuilder buf) {
    buf.add(const [0x1B, 0x40]);
  }

  /// 收尾进纸（不发送切刀）。仅 ESC d，避免重复 LF 导致只走空白纸。
  static void writeFinish(BytesBuilder buf, {int feedLines = 2}) {
    if (feedLines <= 0) return;
    buf.add([0x1B, 0x64, feedLines]); // ESC d n
  }

  /// 发送前不再套一层唤醒/复位（正文 [EscPosBuilder] 已含初始化）。
  static Uint8List prepareForSend(Uint8List body) {
    if (body.isEmpty) return minimalAsciiSelfTest();
    return body;
  }

  /// 将文本按 GBK 编码为字节；行内裸 \\r/\\n 先去掉，换行只由 [lineEnding] 控制。
  static List<int> encodeTextLine(String content) {
    final cleaned = content.replaceAll(RegExp(r'[\r\n]+'), ' ');
    return gbk_bytes.encode(cleaned);
  }
}
