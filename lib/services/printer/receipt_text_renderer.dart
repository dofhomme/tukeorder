import '../../models/order.dart';
import '../../utils/formatters.dart';

/// 把订单渲染成纯文本小票（等宽字体），用于桌面端预览。
/// 行宽：58mm 纸 ≈ 32 字符；80mm 纸 ≈ 48 字符（按 ASCII 计）。
///
/// 中文字符占 2 个英文宽度，这里也做了简单的视觉宽度计算。
class ReceiptTextRenderer {
  static String render(
    Order order, {
    String? shopName,
    String? footer,
    String? logoPath,
    String? address,
    String? phone,
    int paperWidth = 58,
    DateTime? printTime,
    bool enlargeHeader = false,
    bool printPaymentQr = false,
    bool hasWechatQr = false,
    bool hasAlipayQr = false,
  }) {
    final lineWidth = paperWidth == 80 ? 48 : 32;
    final sb = StringBuffer();

    String center(String s) {
      final w = _visualWidth(s);
      if (w >= lineWidth) return s;
      final pad = (lineWidth - w) ~/ 2;
      return ' ' * pad + s;
    }

    String right(String s) {
      final w = _visualWidth(s);
      if (w >= lineWidth) return s;
      return ' ' * (lineWidth - w) + s;
    }

    String divider([String c = '-']) => c * lineWidth;

    // Logo 占位（演示模式下文本无法呈现真实图像）
    if (logoPath != null && logoPath.isNotEmpty) {
      sb.writeln(center('[ LOGO ]'));
    }
    if (shopName != null && shopName.isNotEmpty) {
      final headerLine = enlargeHeader ? '【 $shopName 】' : shopName;
      sb.writeln(center(headerLine));
    }
    if (address != null && address.isNotEmpty) {
      sb.writeln(center(address));
    }
    if (phone != null && phone.isNotEmpty) {
      sb.writeln(center('TEL: $phone'));
    }
    sb.writeln(center(order.receiptDocTitle));
    if (order.isReturn) {
      sb.writeln(center('★ 退 单 ★'));
      if (order.returnForDate != null) {
        sb.writeln(center('退单日期: ${Formatters.date(order.returnForDate!)}'));
      }
    }
    sb.writeln(divider());

    sb.writeln('单号: ${order.orderNo}');
    sb.writeln('时间: ${Formatters.dateTime(printTime ?? order.createdAt)}');
    if ((order.customerName ?? '').isNotEmpty) {
      sb.writeln('客户: ${order.customerName}');
    }
    if ((order.customerPhone ?? '').isNotEmpty) {
      sb.writeln('电话: ${order.customerPhone}');
    }
    sb.writeln(
      '状态: ${order.isPaid ? '已付' : '未付'} / ${order.shipStatusLabel}',
    );
    if (order.trackingNos.isNotEmpty) {
      for (final no in order.trackingNos) {
        sb.writeln('运单: $no');
      }
    }
    sb.writeln(divider());

    // 表头：品名 / 数量×单价 / 小计
    sb.writeln(_threeColumn('品名', '数量×单价', '小计', lineWidth));
    sb.writeln(divider());

    for (final it in order.items) {
      final title = (it.spec ?? '').isEmpty
          ? it.productName
          : '${it.productName} ${it.spec}';
      sb.writeln(title);
      final mid =
          '${Formatters.qty(it.quantity)}${it.unit ?? ''} × ${Formatters.money(it.price)}';
      final right = Formatters.money(it.subtotal);
      sb.writeln(_threeColumn('', mid, right, lineWidth));
    }

    sb.writeln(divider());
    sb.writeln('合计数量: ${order.totalQuantity}');
    sb.writeln(right('合计金额: ¥${Formatters.printTotalMoney(order.totalAmount)}'));

    if ((order.remark ?? '').isNotEmpty) {
      sb.writeln('备注: ${order.remark}');
    }
    sb.writeln('');
    if (footer != null && footer.isNotEmpty) {
      sb.writeln(center(footer));
    }
    if (printPaymentQr) {
      sb.writeln('');
      if (hasWechatQr) sb.writeln(center('[ 微信收款码 ]'));
      if (hasAlipayQr) sb.writeln(center('[ 支付宝收款码 ]'));
    }
    return sb.toString();
  }

  /// 三列布局（左 / 中 / 右），按视觉宽度对齐
  static String _threeColumn(String l, String m, String r, int width) {
    final lW = _visualWidth(l);
    final mW = _visualWidth(m);
    final rW = _visualWidth(r);
    final total = lW + mW + rW;
    if (total >= width) {
      return '$l $m $r';
    }
    final gap1 = (width - total) ~/ 2;
    final gap2 = width - total - gap1;
    return l + ' ' * gap1 + m + ' ' * gap2 + r;
  }

  /// 计算字符串"视觉宽度"：ASCII = 1，其他（中文等）= 2
  static int _visualWidth(String s) {
    var w = 0;
    for (final r in s.runes) {
      if (r > 127) {
        w += 2;
      } else {
        w += 1;
      }
    }
    return w;
  }
}
