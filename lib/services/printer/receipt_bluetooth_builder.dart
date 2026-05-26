import 'dart:typed_data';

import '../../models/order.dart';
import '../../models/order_item.dart';
import '../../models/print_template_settings.dart';
import '../../models/print_options_settings.dart';
import '../../utils/chinese_amount.dart';
import '../../utils/formatters.dart';
import '../../utils/receipt_item_helper.dart';
import 'esc_pos_builder.dart';

/// 按打印模版生成蓝牙热敏 ESC/POS 字节流。
///
/// 字符宽度按可视列数计算（汉字按 2 列），保证表格对齐。
class ReceiptBluetoothBuilder {
  ReceiptBluetoothBuilder._();

  static Uint8List build({
    required Order order,
    required PrintTemplateSettings template,
    required PrintOptionsSettings opts,
    required String displayShop,
    required String displayFooter,
    required DateTime printTime,
    required int paperWidthMm,
    PrintMode printMode = PrintMode.defaultMode,
    int printMissingCorrection = 0,
    String? address,
    String? phone,
  }) {
    final b = EscPosBuilder(
      paperWidthMm: paperWidthMm,
      printMode: printMode,
      extraLineFeedsPerText: printMissingCorrection,
    );
    switch (template.template) {
      case PrintTemplateType.cashierReceipt:
        _cashier(b, order, template, displayShop, displayFooter, printTime,
            address: address, phone: phone, showAddress: opts.printAddress);
        break;
      case PrintTemplateType.verticalTable:
        _verticalTable(b, order, template, opts, displayShop, displayFooter,
            printTime,
            address: address, phone: phone, showAddress: opts.printAddress);
        break;
      case PrintTemplateType.horizontalTable:
        _horizontalTable(
            b, order, template, displayShop, displayFooter, printTime);
        break;
      case PrintTemplateType.paymentReceipt:
        _paymentReceipt(
            b, order, template, displayShop, displayFooter, printTime);
        break;
    }
    b.feedAndFinish();
    return b.build();
  }

  // ============== 模版 ==============

  static void _cashier(
    EscPosBuilder b,
    Order order,
    PrintTemplateSettings template,
    String displayShop,
    String displayFooter,
    DateTime printTime, {
    String? address,
    String? phone,
    required bool showAddress,
  }) {
    final lw = _lineWidth(b.paperWidthMm);
    _header(b, displayShop, template, order, printTime,
        address: address, phone: phone, showAddress: showAddress);
    b.divider();
    b.text('商品    产地  数量  单价  金额');
    b.divider();
    for (final it in order.items) {
      b.text(_clip(_cashierItem(it), lw));
    }
    b.divider();
    _totals(b, order);
    _footer(b, displayFooter);
  }

  static void _verticalTable(
    EscPosBuilder b,
    Order order,
    PrintTemplateSettings template,
    PrintOptionsSettings opts,
    String displayShop,
    String displayFooter,
    DateTime printTime, {
    String? address,
    String? phone,
    required bool showAddress,
  }) {
    final lw = _lineWidth(b.paperWidthMm);
    _header(b, displayShop, template, order, printTime,
        address: address, phone: phone, showAddress: showAddress);
    if (order.isReturn) {
      b.text('★ 退 单 ★', align: EscAlign.center, bold: true, zoom: 2);
    }
    b.divider();
    b.text('商品    产地  数量  单价  金额');
    b.divider();
    for (var i = 0; i < order.items.length; i++) {
      final it = order.items[i];
      var name = it.productName;
      if (opts.printLineNumber) name = '${i + 1}.$name';
      b.text(_clip(_verticalItem(it, name), lw));
    }
    b.divider();
    b.text(
      '合计    ${Formatters.qty(order.totalQuantity)}    ${Formatters.money(order.totalAmount)}',
    );
    b.text(
      '收款额: ¥${Formatters.printTotalMoney(order.totalAmount)}',
      bold: true,
    );
    if ((order.remark ?? '').isNotEmpty) {
      b.text('备注: ${order.remark}');
    }
    _footer(b, displayFooter);
  }

  static void _horizontalTable(
    EscPosBuilder b,
    Order order,
    PrintTemplateSettings template,
    String displayShop,
    String displayFooter,
    DateTime printTime,
  ) {
    if (displayShop.isNotEmpty) {
      b.text(displayShop,
          align: EscAlign.center,
          bold: true,
          zoom: template.enlargeHeaderFont ? 2 : 1);
    }
    _customerBlock(b, order, printTime, useContactLabel: true);
    b.divider();
    b.text('商品  单位  数量  单价  金额');
    b.divider();
    for (final it in order.items) {
      b.text(
        '${it.productName}  ${it.unit ?? '-'}  '
        '${Formatters.qty(it.quantity)}  ${Formatters.money(it.price)}  '
        '${Formatters.money(it.subtotal)}',
      );
    }
    b.divider();
    b.text('总计大写: ${ChineseAmount.upper(order.totalAmount)}');
    b.text(
      '总计小写: ¥${Formatters.printTotalMoney(order.totalAmount)}',
      bold: true,
    );
    _footer(b, displayFooter);
  }

  static void _paymentReceipt(
    EscPosBuilder b,
    Order order,
    PrintTemplateSettings template,
    String displayShop,
    String displayFooter,
    DateTime printTime,
  ) {
    b.text('收款收据', align: EscAlign.center, bold: true, zoom: 2);
    _customerBlock(b, order, printTime, useContactLabel: true);
    b.divider();
    b.text('今收到 ${order.customerName ?? ''} 货款');
    b.text(ChineseAmount.upper(order.totalAmount),
        align: EscAlign.center, bold: true, zoom: 2);
    b.text('¥${Formatters.printTotalMoney(order.totalAmount)}',
        align: EscAlign.center, bold: true);
    b.divider();
    b.text('此据一式两份，双方各执一份', align: EscAlign.center);
    _footer(b, displayFooter);
  }

  // ============== 公共片段 ==============

  static void _header(
    EscPosBuilder b,
    String displayShop,
    PrintTemplateSettings template,
    Order order,
    DateTime printTime, {
    String? address,
    String? phone,
    required bool showAddress,
  }) {
    if (displayShop.isNotEmpty) {
      b.text(displayShop,
          align: EscAlign.center,
          bold: true,
          zoom: template.enlargeHeaderFont ? 2 : 1);
    }
    if (showAddress && address != null && address.isNotEmpty) {
      b.text(address, align: EscAlign.center);
    }
    _customerBlock(b, order, printTime, useContactLabel: true, phone: phone);
  }

  static void _customerBlock(
    EscPosBuilder b,
    Order order,
    DateTime printTime, {
    required bool useContactLabel,
    String? phone,
  }) {
    final customer = order.customerName?.trim();
    if (customer != null && customer.isNotEmpty) {
      b.text('客户: $customer');
    }
    final contact = order.customerPhone?.trim();
    if (contact != null && contact.isNotEmpty) {
      b.text('${useContactLabel ? '联系方式' : '电话'}: $contact');
    } else if (phone != null && phone.isNotEmpty) {
      b.text('${useContactLabel ? '联系方式' : '电话'}: $phone');
    }
    b.text('时间: ${Formatters.dateTime(printTime)}');
  }

  static void _totals(EscPosBuilder b, Order order) {
    b.text(
      '合计    ${Formatters.qty(order.totalQuantity)}    ${Formatters.money(order.totalAmount)}',
    );
    b.text(
      '收款额: ¥${Formatters.printTotalMoney(order.totalAmount)}',
      bold: true,
    );
  }

  static void _footer(EscPosBuilder b, String displayFooter) {
    b.linefeed();
    if (displayFooter.isNotEmpty) {
      b.text(displayFooter, align: EscAlign.center);
    }
    b.linefeed(2);
  }

  // ============== 工具 ==============

  static int _lineWidth(int mm) => mm == 80 ? 48 : 32;

  static String _cashierItem(OrderItem it) {
    final origin = ReceiptItemHelper.originOrDash(it);
    return '${it.productName}  $origin  ${Formatters.qty(it.quantity)}  '
        '${Formatters.money(it.price)}  ${Formatters.money(it.subtotal)}';
  }

  static String _verticalItem(OrderItem it, String name) {
    return '$name  ${ReceiptItemHelper.originOrDash(it)}  '
        '${Formatters.qty(it.quantity)}${it.unit ?? ''}  '
        '${Formatters.money(it.price)}  ${Formatters.money(it.subtotal)}';
  }

  /// 按"可视列宽"裁剪（汉字算 2 列）
  static String _clip(String line, int lineWidth) {
    if (_visualWidth(line) <= lineWidth) return line;
    final sb = StringBuffer();
    var w = 0;
    for (final r in line.runes) {
      final cw = _runeWidth(r);
      if (w + cw > lineWidth) break;
      sb.writeCharCode(r);
      w += cw;
    }
    return sb.toString();
  }

  static int _visualWidth(String s) {
    var w = 0;
    for (final r in s.runes) {
      w += _runeWidth(r);
    }
    return w;
  }

  static int _runeWidth(int r) =>
      (r >= 0x4E00 && r <= 0x9FFF) || (r >= 0x3000 && r <= 0x303F) ? 2 : 1;
}
