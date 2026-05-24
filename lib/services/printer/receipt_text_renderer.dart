import '../../models/order.dart';
import '../../models/print_template_settings.dart';
import '../../utils/chinese_amount.dart';
import '../../utils/formatters.dart';
import '../../utils/receipt_item_helper.dart';

/// 把订单渲染成纯文本小票（等宽字体），用于桌面端预览。
class ReceiptTextRenderer {
  static String render(
    Order order, {
    PrintTemplateType template = PrintTemplateType.verticalTable,
    String? shopName,
    String? footer,
    String? address,
    String? phone,
    int paperWidth = 58,
    DateTime? printTime,
    bool enlargeHeader = false,
    bool printPaymentQr = false,
    bool hasWechatQr = false,
    bool hasAlipayQr = false,
  }) {
    return switch (template) {
      PrintTemplateType.cashierReceipt => _cashier(
          order,
          shopName: shopName,
          footer: footer,
          address: address,
          phone: phone,
          paperWidth: paperWidth,
          printTime: printTime,
          enlargeHeader: enlargeHeader,
          printPaymentQr: printPaymentQr,
          hasWechatQr: hasWechatQr,
          hasAlipayQr: hasAlipayQr,
        ),
      PrintTemplateType.verticalTable => _verticalTable(
          order,
          shopName: shopName,
          footer: footer,
          address: address,
          phone: phone,
          paperWidth: paperWidth,
          printTime: printTime,
          enlargeHeader: enlargeHeader,
          printPaymentQr: printPaymentQr,
          hasWechatQr: hasWechatQr,
          hasAlipayQr: hasAlipayQr,
        ),
      PrintTemplateType.horizontalTable => _horizontalTable(
          order,
          shopName: shopName,
          footer: footer,
          paperWidth: paperWidth,
          printTime: printTime,
        ),
      PrintTemplateType.paymentReceipt => _paymentReceipt(
          order,
          shopName: shopName,
          footer: footer,
          paperWidth: paperWidth,
          printTime: printTime,
        ),
    };
  }

  static String _cashier(
    Order order, {
    String? shopName,
    String? footer,
    String? address,
    String? phone,
    required int paperWidth,
    DateTime? printTime,
    bool enlargeHeader = false,
    bool printPaymentQr = false,
    bool hasWechatQr = false,
    bool hasAlipayQr = false,
  }) {
    final sb = StringBuffer();
    _writeHeader(sb, shopName, address, phone, paperWidth, enlargeHeader);
    _writeCustomerBlock(sb, order, printTime);
    sb.writeln(_divider(paperWidth));
    sb.writeln('商品    产地  数量  单价  金额');
    sb.writeln(_divider(paperWidth));
    for (final it in order.items) {
      sb.writeln(
        '${it.productName}  ${ReceiptItemHelper.originOrDash(it)}  '
        '${Formatters.qty(it.quantity)}  ${Formatters.money(it.price)}  '
        '${Formatters.money(it.subtotal)}',
      );
    }
    sb.writeln(_divider(paperWidth));
    _writeTotals(sb, order);
    _writeFooter(sb, footer, printPaymentQr, hasWechatQr, hasAlipayQr, paperWidth);
    return sb.toString();
  }

  static String _verticalTable(
    Order order, {
    String? shopName,
    String? footer,
    String? address,
    String? phone,
    required int paperWidth,
    DateTime? printTime,
    bool enlargeHeader = false,
    bool printPaymentQr = false,
    bool hasWechatQr = false,
    bool hasAlipayQr = false,
  }) {
    final sb = StringBuffer();
    _writeHeader(sb, shopName, address, phone, paperWidth, enlargeHeader);
    _writeCustomerBlock(sb, order, printTime);
    if (order.isReturn) {
      sb.writeln(_center('★ 退 单 ★', paperWidth));
    }
    sb.writeln(_divider(paperWidth));
    sb.writeln('商品    产地  数量  单价  金额');
    sb.writeln(_divider(paperWidth));
    for (final it in order.items) {
      sb.writeln(
        '${it.productName}  ${ReceiptItemHelper.originOrDash(it)}  '
        '${Formatters.qty(it.quantity)}${it.unit ?? ''}  '
        '${Formatters.money(it.price)}  ${Formatters.money(it.subtotal)}',
      );
    }
    sb.writeln(_divider(paperWidth));
    _writeTotals(sb, order);
    if ((order.remark ?? '').isNotEmpty) {
      sb.writeln('备注: ${order.remark}');
    }
    _writeFooter(sb, footer, printPaymentQr, hasWechatQr, hasAlipayQr, paperWidth);
    return sb.toString();
  }

  static String _horizontalTable(
    Order order, {
    String? shopName,
    String? footer,
    required int paperWidth,
    DateTime? printTime,
  }) {
    final sb = StringBuffer();
    if (shopName != null && shopName.isNotEmpty) sb.writeln(shopName);
    _writeCustomerBlock(sb, order, printTime);
    sb.writeln(_divider(paperWidth));
    for (final it in order.items) {
      sb.writeln(
        '${it.productName}  ${it.unit ?? '-'}  ${Formatters.qty(it.quantity)}  '
        '${Formatters.money(it.price)}  ${Formatters.money(it.subtotal)}',
      );
    }
    sb.writeln('总计大写: ${ChineseAmount.upper(order.totalAmount)}');
    sb.writeln('总计小写: ¥${Formatters.printTotalMoney(order.totalAmount)}');
    if (footer != null && footer.isNotEmpty) sb.writeln('\n$footer');
    return sb.toString();
  }

  static String _paymentReceipt(
    Order order, {
    String? shopName,
    String? footer,
    required int paperWidth,
    DateTime? printTime,
  }) {
    final sb = StringBuffer();
    sb.writeln(_center('收款收据', paperWidth));
    _writeCustomerBlock(sb, order, printTime);
    sb.writeln(_divider(paperWidth));
    sb.writeln('今收到 ${order.customerName ?? ''} 货款');
    sb.writeln(ChineseAmount.upper(order.totalAmount));
    sb.writeln('¥${Formatters.printTotalMoney(order.totalAmount)}');
    sb.writeln('此据一式两份，双方各执一份');
    if (footer != null && footer.isNotEmpty) sb.writeln('\n$footer');
    return sb.toString();
  }

  static void _writeHeader(
    StringBuffer sb,
    String? shopName,
    String? address,
    String? phone,
    int paperWidth,
    bool enlargeHeader,
  ) {
    if (shopName != null && shopName.isNotEmpty) {
      final line = enlargeHeader ? '【 $shopName 】' : shopName;
      sb.writeln(_center(line, paperWidth));
    }
    if (address != null && address.isNotEmpty) {
      sb.writeln(_center(address, paperWidth));
    }
  }

  static void _writeCustomerBlock(
    StringBuffer sb,
    Order order,
    DateTime? printTime,
  ) {
    if ((order.customerName ?? '').isNotEmpty) {
      sb.writeln('客户: ${order.customerName}');
    }
    if ((order.customerPhone ?? '').isNotEmpty) {
      sb.writeln('联系方式: ${order.customerPhone}');
    }
    sb.writeln('时间: ${Formatters.dateTime(printTime ?? order.createdAt)}');
  }

  static void _writeTotals(StringBuffer sb, Order order) {
    sb.writeln(
      '合计    ${Formatters.qty(order.totalQuantity)}    '
      '${Formatters.money(order.totalAmount)}',
    );
    sb.writeln('收款额: ¥${Formatters.printTotalMoney(order.totalAmount)}');
  }

  static void _writeFooter(
    StringBuffer sb,
    String? footer,
    bool printPaymentQr,
    bool hasWechatQr,
    bool hasAlipayQr,
    int paperWidth,
  ) {
    sb.writeln('');
    if (footer != null && footer.isNotEmpty) {
      sb.writeln(_center(footer, paperWidth));
    }
    if (printPaymentQr) {
      sb.writeln('');
      if (hasWechatQr) sb.writeln(_center('[ 微信收款码 ]', paperWidth));
      if (hasAlipayQr) sb.writeln(_center('[ 支付宝收款码 ]', paperWidth));
    }
  }

  static String _divider(int paperWidth) {
    final w = paperWidth == 80 ? 48 : 32;
    return '-' * w;
  }

  static String _center(String s, int paperWidth) {
    final lineWidth = paperWidth == 80 ? 48 : 32;
    final w = _visualWidth(s);
    if (w >= lineWidth) return s;
    final pad = (lineWidth - w) ~/ 2;
    return ' ' * pad + s;
  }

  static int _visualWidth(String s) {
    var w = 0;
    for (final r in s.runes) {
      w += r > 127 ? 2 : 1;
    }
    return w;
  }
}
