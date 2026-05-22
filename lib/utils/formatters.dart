import 'package:intl/intl.dart';

/// 通用格式化（金额、数量、日期）
class Formatters {
  static final _money = NumberFormat('#,##0.00');
  static final _qty = NumberFormat('#,##0.###');
  static final _dt = DateFormat('yyyy-MM-dd HH:mm');
  static final _d = DateFormat('yyyy-MM-dd');

  static String money(num v) => _money.format(v);
  static String qty(num v) => _qty.format(v);
  static String dateTime(DateTime v) => _dt.format(v);
  static String date(DateTime v) => _d.format(v);
}
