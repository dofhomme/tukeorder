import '../../models/order.dart';
import '../../utils/formatters.dart';

/// 客户对账单 / 汇总单文本（用于 printRawText）
class CustomerStatementRenderer {
  static String render({
    required String shopName,
    required String customerName,
    String? customerPhone,
    required List<Order> orders,
    DateTime? from,
    DateTime? to,
    bool unpaidOnly = false,
    int paperWidth = 58,
  }) {
    if (orders.isEmpty) return '所选条件下无订单';

    final lineWidth = paperWidth == 80 ? 48 : 32;
    final sb = StringBuffer();

    String center(String s) {
      final w = _visualWidth(s);
      if (w >= lineWidth) return s;
      return ' ' * ((lineWidth - w) ~/ 2) + s;
    }

    String right(String s) {
      final w = _visualWidth(s);
      if (w >= lineWidth) return s;
      return ' ' * (lineWidth - w) + s;
    }

    String divider([String c = '-']) => c * lineWidth;

    sb.writeln(center(shopName));
    sb.writeln(center(unpaidOnly ? '客户对账单(未付款)' : '客户对账单'));
    sb.writeln(divider());
    sb.writeln('客户: $customerName');
    if (customerPhone != null && customerPhone.isNotEmpty) {
      sb.writeln('电话: $customerPhone');
    }
    if (from != null || to != null) {
      final f = from != null ? Formatters.date(from) : '…';
      final t = to != null ? Formatters.date(to) : '…';
      sb.writeln('时段: $f ~ $t');
    }
    sb.writeln(divider());

    var total = 0.0;
    var unpaid = 0.0;
  for (final o in orders) {
      final no = o.orderNo.contains('__trash_')
          ? o.orderNo
          : o.orderNo;
      sb.writeln('${Formatters.dateTime(o.createdAt)}  $no');
      sb.writeln(
        '  ¥${Formatters.money(o.totalAmount)}  ${o.totalQuantity}件  '
        '${o.isPaid ? '已付' : '未付'}',
      );
      total += o.totalAmount;
      if (!o.isPaid) unpaid += o.totalAmount;
    }

    sb.writeln(divider());
    sb.writeln('合计 ${orders.length} 单  ¥${Formatters.money(total)}');
    if (unpaidOnly || unpaid > 0) {
      sb.writeln(right('未付合计 ¥${Formatters.money(unpaid)}'));
    }
    sb.writeln(divider());
    sb.writeln(center('请核对后签字'));
    return sb.toString();
  }

  static int _visualWidth(String s) {
    var w = 0;
    for (final c in s.runes) {
      w += c <= 0x7f ? 1 : 2;
    }
    return w;
  }
}
