import 'dart:typed_data';

/// ESC/POS 多品牌便携热敏机兼容层（SPP 蓝牙串口通用）。
///
/// 覆盖常见国产模块：芯烨(Xprinter)、佳博(GP)、汉印(HPRT)、启锐、
/// 捷诚、毕索隆、部分 EPSON 兼容固件等。策略是「宽松初始化 + 统一
/// CRLF 换行 + 每张作业前唤醒」，避免各厂私有协议差异导致乱码或无反应。
class EscPosCompat {
  EscPosCompat._();

  /// 多数固件按 CRLF 判行（仅 LF 时部分机型不换行）。
  static const List<int> lineEnding = [0x0D, 0x0A];

  /// 串口探测：双复位 + 进中文（写入成功即可认为端口可打印）。
  static final Uint8List probeBytes = Uint8List.fromList([
    0x1B, 0x40,
    0x1B, 0x40,
    0x1C, 0x26,
    0x1B, 0x74, 15,
    ...lineEnding,
  ]);

  /// 每张作业前唤醒（蓝牙模块休眠、Windows COM 刚打开时尤其需要）。
  static final Uint8List wakePrefix = Uint8List.fromList([
    0x1B, 0x40,
    0x1B, 0x40,
    0x1C, 0x26,
  ]);

  /// 写入 [EscPosBuilder] 缓冲区：叠加多厂均接受的初始化（不依赖单一 codepage）。
  static void writeCompatibleInit(BytesBuilder buf) {
    buf.add(const [0x1B, 0x40]); // ESC @
    buf.add(const [0x1B, 0x40]); // 再次复位（廉价蓝牙模块常见要求）
    buf.add(const [0x1B, 0x32]); // ESC 2 默认行间距
    buf.add(const [0x1D, 0x21, 0x00]); // GS ! 正常字号
    buf.add(const [0x1B, 0x45, 0x00]); // 加粗关
    buf.add(const [0x1B, 0x61, 0x00]); // 左对齐
    buf.add(const [0x1C, 0x26]); // FS & 中文模式（芯烨/佳博/汉印）
    buf.add(const [0x1B, 0x39, 0x01]); // ESC 9 选汉字模式（佳博系）
    buf.add(const [0x1B, 0x74, 15]); // ESC t 15 GBK/GB18030 代码页
    buf.add(const [0x1B, 0x52, 15]); // ESC R 15 国际字符集：中国
  }

  /// 收尾进纸（便携机一般无切刀，只进纸不发送切刀指令）。
  static void writeFinish(BytesBuilder buf, {int feedLines = 4}) {
    buf.add([0x1B, 0x64, feedLines]); // ESC d n — 进纸 n 行（EPSON 兼容）
    for (var i = 0; i < feedLines; i++) {
      buf.add(lineEnding);
    }
  }

  /// 发送前包装：唤醒 + 正文 + 尾部换行（提高 SPP 一次性成功率）。
  static Uint8List prepareForSend(Uint8List body) {
    if (body.isEmpty) return wakePrefix;
    final out = BytesBuilder(copy: false);
    out.add(wakePrefix);
    out.add(body);
    // 尾部再补两行，避免最后一段被模块缓冲吞掉
    out.add(lineEnding);
    out.add(lineEnding);
    return out.toBytes();
  }
}
