/// 根据蓝牙设备名判断是否为常见的热敏小票打印机。
///
/// 用于把扫描结果中的真打印机从耳机/键盘/车载/手环等大量已配对设备里
/// 挑出来置顶。**仅作排序提示**，不会隐藏未识别设备——避免把冷门型号
/// 当成非打印机藏起来。
class PrinterNameDetector {
  PrinterNameDetector._();

  /// 通用关键字（出现即认为是打印机）。
  static const _keywords = <String>[
    'PRINTER',
    'PRINT',
    'POS',
    'RECEIPT',
    '打印',
    '热敏',
    '票据',
  ];

  /// 常见 ESC/POS 蓝牙热敏机型号前缀 / 子串。
  /// 列表偏宽松（宁可多标记一台耳机也别漏标一台打印机）。
  static const _modelTokens = <String>[
    'GP-', 'GP_', 'GPRINTER',
    'XP-', 'XP_', 'XPRINTER',
    'TM-', // EPSON TM-T20 / TM-T82 等
    'PT-', 'PRT', 'PRT-',
    'MPT-', 'MHT-', 'MTP-',
    'RPP', // 富日 / RPP02 / RPP02N
    'TP-', 'SPP-R',
    'BIXOLON', 'STAR', 'EPSON', 'CITIZEN', 'ZEBRA', 'TSC', 'GAINSCHA',
    'JIABO', 'XPRINTER', 'GOOJPRT',
    'BT-PRINTER', 'BT-IMPRESORA',
    'P58', 'P80', 'POS-58', 'POS-80',
    'SUNMI',
    'MUNBYN',
    'NETUM',
    'HM-A', 'HM-Z', // 汉印 HM-A300/A301、HM-Z200
    'HPRT', // 汉印 HPRT
    'YK-',
    'BL-',
    // B 系列便携小票机（汉印 B11 / B16、海纸 B11 等便携 58mm 机）
    'B11', 'B12', 'B16', 'B18', 'B21',
    'B-58', 'B-80',
    // 京东打印机、菜鸟打印
    'JD-', 'CAINIAO',
  ];

  /// 反向黑名单：明显不是打印机的设备（避免误标）。
  static const _negativeTokens = <String>[
    'AIRPODS', 'BUDS', 'HEADSET', 'HEADPHONE', 'EARBUD', 'EARPHONE',
    'KEYBOARD', 'MOUSE', 'GAMEPAD', 'JOYSTICK', 'CONTROLLER',
    'SPEAKER', 'JBL', 'BOSE', 'BEATS', 'SOUNDBAR',
    'WATCH', 'BAND', 'MI BAND', 'HUAWEI BAND', 'FIT', 'FITBIT',
    'CAR', '汽车', 'AUDI', 'BMW', 'TOYOTA', 'VOLVO', 'HONDA', 'KIA',
    'GLASSES', 'CAMERA',
    'TV', 'XIAOMI TV', 'SAMSUNG TV',
    '耳机', '音箱', '键盘', '鼠标', '手环', '手表',
  ];

  /// 判断设备名是否疑似打印机。
  ///
  /// 优先匹配反向黑名单：若命中（如 AirPods），直接返回 false。
  /// 否则只要匹配到任意关键字 / 型号 token，即判定为疑似打印机。
  static bool isLikelyPrinter(String? name) {
    if (name == null) return false;
    final s = name.trim();
    if (s.isEmpty) return false;
    final up = s.toUpperCase();

    for (final neg in _negativeTokens) {
      if (up.contains(neg)) return false;
    }
    for (final k in _keywords) {
      if (up.contains(k.toUpperCase())) return true;
    }
    for (final m in _modelTokens) {
      if (up.contains(m)) return true;
    }
    // 常见迷你票据机命名：单字母 P 加 58/80（如 "P58"、"P80B"）
    if (RegExp(r'P-?\d{2,4}').hasMatch(up)) return true;
    // B 系列出厂名常为 MAC 后 4 位纯十六进制（如 A1B2、12AB）
    if (RegExp(r'^[0-9A-F]{4,6}$').hasMatch(up)) return true;
    // 蓝牙名仅为数字型号（如 58、801）
    if (RegExp(r'^\d{2,4}[A-Z]?$').hasMatch(up)) return true;
    return false;
  }
}
