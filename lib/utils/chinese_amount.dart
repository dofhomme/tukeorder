/// 金额转中文大写（收款收据用）
class ChineseAmount {
  ChineseAmount._();

  static const _digits = ['零', '壹', '贰', '叁', '肆', '伍', '陆', '柒', '捌', '玖'];
  static const _units = ['', '拾', '佰', '仟'];
  static const _bigUnits = ['', '万', '亿'];

  static String upper(double amount) {
    if (amount == 0) return '零元整';
    final negative = amount < 0;
    var value = amount.abs();
    final yuan = value.floor();
    final jiao = ((value - yuan) * 10).round();
    final fen = ((value - yuan) * 100).round() % 10;

    final sb = StringBuffer();
    if (negative) sb.write('负');
    if (yuan > 0) {
      sb.write(_integerPart(yuan));
      sb.write('元');
    } else {
      sb.write('零元');
    }
    if (jiao == 0 && fen == 0) {
      sb.write('整');
    } else {
      if (jiao > 0) sb.write('${_digits[jiao]}角');
      if (fen > 0) {
        sb.write('${_digits[fen]}分');
      } else if (jiao > 0) {
        sb.write('整');
      }
    }
    return sb.toString();
  }

  static String _integerPart(int n) {
    if (n == 0) return _digits[0];
    final s = n.toString();
    final groups = <String>[];
    var i = s.length;
    while (i > 0) {
      final start = i - 4 < 0 ? 0 : i - 4;
      groups.insert(0, s.substring(start, i));
      i = start;
    }
    final sb = StringBuffer();
    for (var g = 0; g < groups.length; g++) {
      final part = int.parse(groups[g]);
      if (part == 0) continue;
      sb.write(_group(part));
      sb.write(_bigUnits[groups.length - 1 - g]);
    }
    return sb.toString().replaceAll(RegExp(r'零+'), '零').replaceAll(RegExp(r'零$'), '');
  }

  static String _group(int n) {
    if (n == 0) return '';
    final s = n.toString().padLeft(4, '0');
    final sb = StringBuffer();
    for (var i = 0; i < 4; i++) {
      final d = int.parse(s[i]);
      if (d == 0) {
        if (sb.isNotEmpty && !sb.toString().endsWith('零')) sb.write('零');
      } else {
        sb.write(_digits[d]);
        sb.write(_units[3 - i]);
      }
    }
    return sb.toString().replaceAll(RegExp(r'零+$'), '');
  }
}
