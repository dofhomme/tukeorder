import 'package:intl/intl.dart';

/// 通用格式化（金额、数量、日期）
class Formatters {
  static final _money = NumberFormat('#,##0.00');
  static final _printTotal = NumberFormat('#,##0.0');
  static final _qty = NumberFormat('#,##0.###');
  static final _dt = DateFormat('yyyy-MM-dd HH:mm');
  static final _d = DateFormat('yyyy-MM-dd');

  static String money(num v) => _money.format(v);
  /// 小票合计金额：保留 1 位小数，不抹零取整
  static String printTotalMoney(num v) => _printTotal.format(v);
  static String qty(num v) => _qty.format(v);
  /// 日期 + 时:分（小票、订单列表等）
  static String dateTime(DateTime v) => _dt.format(v);
  static String date(DateTime v) => _d.format(v);

  /// 保留 [date] 的年月日，时分取当前时刻
  static DateTime combineDateWithNow(DateTime date) {
    final now = DateTime.now();
    return DateTime(date.year, date.month, date.day, now.hour, now.minute);
  }

  /// 小票上打印的时间：模版指定 > 单据时间（仅日期时补当前时分）
  static DateTime receiptPrintTime({
    required DateTime orderCreatedAt,
    DateTime? templatePrintTime,
    required bool useTemplateTimeOption,
  }) {
    if (useTemplateTimeOption && templatePrintTime != null) {
      return templatePrintTime;
    }
    final base = orderCreatedAt;
    if (base.hour == 0 && base.minute == 0 && base.second == 0) {
      return combineDateWithNow(base);
    }
    return base;
  }
}
