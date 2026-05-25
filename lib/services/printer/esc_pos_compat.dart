import 'dart:typed_data';

/// ESC/POS 多品牌便携热敏机兼容层（SPP 蓝牙串口通用）。
///
/// 注意：热敏 ESC/POS 文本行尾必须用 **LF (0x0A)**。
/// 使用 CRLF 时，部分固件会把 CR 当成「立即打印空行」，出现只走纸 1 秒无字。
class EscPosCompat {
  EscPosCompat._();

  /// ESC/POS 标准换行（勿用 CR+LF）。
  static const List<int> lineEnding = [0x0A];

  /// 连接探测：单次复位即可，避免探测时走空白纸。
  static final Uint8List probeBytes = Uint8List.fromList([0x1B, 0x40]);

  /// 写入 [EscPosBuilder]：一次复位 + 中文模式 + GBK 代码页。
  static void writeCompatibleInit(BytesBuilder buf) {
    buf.add(const [0x1B, 0x40]); // ESC @ 复位
    buf.add(const [0x1C, 0x26]); // FS & 中文
    buf.add(const [0x1B, 0x74, 15]); // ESC t 15 GBK
    buf.add(const [0x1B, 0x52, 15]); // ESC R 15 中国
  }

  /// 收尾进纸（不发送切刀）。
  static void writeFinish(BytesBuilder buf, {int feedLines = 4}) {
    buf.add([0x1B, 0x64, feedLines]); // ESC d n
    for (var i = 0; i < feedLines; i++) {
      buf.add(lineEnding);
    }
  }

  /// 发送前不再套一层唤醒/复位（正文 [EscPosBuilder] 已含初始化）。
  static Uint8List prepareForSend(Uint8List body) {
    if (body.isEmpty) return Uint8List.fromList(probeBytes);
    return body;
  }
}
