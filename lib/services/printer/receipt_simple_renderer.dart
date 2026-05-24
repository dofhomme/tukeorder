import '../../models/order.dart';
import '../../utils/formatters.dart';

/// 简易文本模版：将销售单格式化为逐行文本（与预览「简易文本」一致）
class ReceiptSimpleRenderer {
  static String render(
    Order order, {
    DateTime? printTime,
    bool includeTimeLine = true,
  }) {
    final sb = StringBuffer();
    if (order.isReturn) {
      sb.writeln('★ 退 单 ★');
      if (order.returnForDate != null) {
        sb.writeln('原单日期: ${Formatters.date(order.returnForDate!)}');
      }
      sb.writeln('');
    }
    if ((order.customerName ?? '').isNotEmpty) {
      sb.writeln('客户: ${order.customerName}');
    }
    if ((order.customerPhone ?? '').isNotEmpty) {
      sb.writeln('电话: ${order.customerPhone}');
    }
    sb.writeln('单号: ${order.orderNo}');
    if (includeTimeLine) {
      sb.writeln('时间: ${Formatters.dateTime(printTime ?? order.createdAt)}');
    }
    if (order.items.isNotEmpty) {
      sb.writeln('');
      for (final it in order.items) {
        final unit = it.unit ?? '';
        final qty = '${Formatters.qty(it.quantity)}$unit';
        sb.writeln(
          '${it.productName}  $qty × ${Formatters.money(it.price)} = ${Formatters.money(it.subtotal)}',
        );
      }
    }
    sb.writeln('');
    sb.writeln('合计数量: ${order.totalQuantity}');
    sb.writeln('合计金额: ¥${Formatters.printTotalMoney(order.totalAmount)}');
    if ((order.remark ?? '').isNotEmpty) {
      sb.writeln('备注: ${order.remark}');
    }
    return sb.toString();
  }
}
