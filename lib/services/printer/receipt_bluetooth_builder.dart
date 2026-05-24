import 'package:bluetooth_print_v2/bluetooth_print_model.dart' as bp;

import '../../models/order.dart';
import '../../models/order_item.dart';
import '../../models/print_template_settings.dart';
import '../../models/print_options_settings.dart';
import '../../utils/chinese_amount.dart';
import '../../utils/formatters.dart';
import '../../utils/receipt_item_helper.dart';

/// 按打印模版生成蓝牙 ESC/POS 行列表
class ReceiptBluetoothBuilder {
  ReceiptBluetoothBuilder._();

  static List<bp.LineText> build({
    required Order order,
    required PrintTemplateSettings template,
    required PrintOptionsSettings opts,
    required String displayShop,
    required String displayFooter,
    required DateTime printTime,
    required int paperWidthMm,
    String? address,
    String? phone,
  }) {
    return switch (template.template) {
      PrintTemplateType.cashierReceipt => _cashier(
          order: order,
          template: template,
          displayShop: displayShop,
          displayFooter: displayFooter,
          printTime: printTime,
          paperWidthMm: paperWidthMm,
          address: address,
          phone: phone,
          showAddress: opts.printAddress,
        ),
      PrintTemplateType.verticalTable => _verticalTable(
          order: order,
          template: template,
          opts: opts,
          displayShop: displayShop,
          displayFooter: displayFooter,
          printTime: printTime,
          paperWidthMm: paperWidthMm,
          address: address,
          phone: phone,
          showAddress: opts.printAddress,
        ),
      PrintTemplateType.horizontalTable => _horizontalTable(
          order: order,
          template: template,
          displayShop: displayShop,
          displayFooter: displayFooter,
          printTime: printTime,
          paperWidthMm: paperWidthMm,
        ),
      PrintTemplateType.paymentReceipt => _paymentReceipt(
          order: order,
          template: template,
          displayShop: displayShop,
          displayFooter: displayFooter,
          printTime: printTime,
          paperWidthMm: paperWidthMm,
        ),
    };
  }

  static List<bp.LineText> _cashier({
    required Order order,
    required PrintTemplateSettings template,
    required String displayShop,
    required String displayFooter,
    required DateTime printTime,
    required int paperWidthMm,
    String? address,
    String? phone,
    required bool showAddress,
  }) {
    final list = <bp.LineText>[];
    final lw = _lineWidth(paperWidthMm);
    _appendHeaderBlock(
      list,
      displayShop: displayShop,
      template: template,
      order: order,
      printTime: printTime,
      address: address,
      phone: phone,
      showAddress: showAddress,
      useContactLabel: true,
    );
    list.add(_divider(lw));
    list.add(_text('商品    产地  数量  单价  金额'));
    list.add(_divider(lw));
    for (final it in order.items) {
      list.add(_text(_cashierItemLine(it, lw)));
    }
    list.add(_divider(lw));
    _appendTotals(list, order, paperWidthMm);
    _appendFooter(list, displayFooter, template);
    return list;
  }

  static List<bp.LineText> _verticalTable({
    required Order order,
    required PrintTemplateSettings template,
    required PrintOptionsSettings opts,
    required String displayShop,
    required String displayFooter,
    required DateTime printTime,
    required int paperWidthMm,
    String? address,
    String? phone,
    required bool showAddress,
  }) {
    final list = <bp.LineText>[];
    final lw = _lineWidth(paperWidthMm);
    final cols = paperWidthMm == 80
        ? const [0, 140, 220, 300, 380, 460]
        : const [0, 80, 130, 180, 230, 290];

    _appendHeaderBlock(
      list,
      displayShop: displayShop,
      template: template,
      order: order,
      printTime: printTime,
      address: address,
      phone: phone,
      showAddress: showAddress,
      useContactLabel: true,
    );
    if (order.isReturn) {
      list.add(_text('★ 退 单 ★', center: true, bold: true, zoom: 2));
    }
    list.add(_divider(lw));
    list.addAll(_row(cols, ['商品', '产地', '数量', '单价', '金额']));
    list.add(_divider(lw));

    for (var i = 0; i < order.items.length; i++) {
      final it = order.items[i];
      var name = it.productName;
      if (opts.printLineNumber) name = '${i + 1}.$name';
      if (name.length > 6) {
        list.add(_text(name));
        list.addAll(_row(cols, [
          '',
          ReceiptItemHelper.originOrDash(it),
          '${Formatters.qty(it.quantity)}${it.unit ?? ''}',
          Formatters.money(it.price),
          Formatters.money(it.subtotal),
        ]));
      } else {
        list.addAll(_row(cols, [
          name,
          ReceiptItemHelper.originOrDash(it),
          '${Formatters.qty(it.quantity)}${it.unit ?? ''}',
          Formatters.money(it.price),
          Formatters.money(it.subtotal),
        ]));
      }
    }

    list.add(_divider(lw));
    list.add(_text(
      '合计    ${Formatters.qty(order.totalQuantity)}    ${Formatters.money(order.totalAmount)}',
    ));
    list.add(_text(
      '收款额: ¥${Formatters.printTotalMoney(order.totalAmount)}',
      bold: true,
      zoom: 2,
      alignRight: true,
    ));
    if ((order.remark ?? '').isNotEmpty) {
      list.add(_text('备注: ${order.remark}'));
    }
    _appendFooter(list, displayFooter, template);
    return list;
  }

  static List<bp.LineText> _horizontalTable({
    required Order order,
    required PrintTemplateSettings template,
    required String displayShop,
    required String displayFooter,
    required DateTime printTime,
    required int paperWidthMm,
  }) {
    final list = <bp.LineText>[];
    final lw = _lineWidth(paperWidthMm);
    if (displayShop.isNotEmpty) {
      list.add(_text(
        displayShop,
        center: true,
        bold: true,
        zoom: template.enlargeHeaderFont ? 2 : 1,
      ));
    }
    _appendCustomerBlock(list, order, printTime, useContactLabel: true);
    list.add(_divider(lw));
    list.add(_text('商品  单位  数量  单价  金额'));
    list.add(_divider(lw));
    for (final it in order.items) {
      list.add(_text(
        '${it.productName}  ${it.unit ?? '-'}  '
        '${Formatters.qty(it.quantity)}  ${Formatters.money(it.price)}  '
        '${Formatters.money(it.subtotal)}',
      ));
    }
    list.add(_divider(lw));
    list.add(_text('总计大写: ${ChineseAmount.upper(order.totalAmount)}'));
    list.add(_text(
      '总计小写: ¥${Formatters.printTotalMoney(order.totalAmount)}',
      bold: true,
    ));
    _appendFooter(list, displayFooter, template);
    return list;
  }

  static List<bp.LineText> _paymentReceipt({
    required Order order,
    required PrintTemplateSettings template,
    required String displayShop,
    required String displayFooter,
    required DateTime printTime,
    required int paperWidthMm,
  }) {
    final list = <bp.LineText>[];
    final lw = _lineWidth(paperWidthMm);
    list.add(_text('收款收据', center: true, bold: true, zoom: 2));
    _appendCustomerBlock(list, order, printTime, useContactLabel: true);
    list.add(_divider(lw));
    list.add(_text('今收到 ${order.customerName ?? ''} 货款'));
    list.add(_text(ChineseAmount.upper(order.totalAmount), center: true, bold: true, zoom: 2));
    list.add(_text(
      '¥${Formatters.printTotalMoney(order.totalAmount)}',
      center: true,
      bold: true,
    ));
    list.add(_divider(lw));
    list.add(_text('此据一式两份，双方各执一份', center: true));
    _appendFooter(list, displayFooter, template);
    return list;
  }

  static void _appendHeaderBlock(
    List<bp.LineText> list, {
    required String displayShop,
    required PrintTemplateSettings template,
    required Order order,
    required DateTime printTime,
    String? address,
    String? phone,
    required bool showAddress,
    required bool useContactLabel,
  }) {
    if (displayShop.isNotEmpty) {
      list.add(_text(
        displayShop,
        center: true,
        bold: true,
        zoom: template.enlargeHeaderFont ? 2 : 1,
      ));
    }
    if (showAddress && address != null && address.isNotEmpty) {
      list.add(_text(address, center: true));
    }
    _appendCustomerBlock(
      list,
      order,
      printTime,
      useContactLabel: useContactLabel,
      phone: phone,
    );
  }

  static void _appendCustomerBlock(
    List<bp.LineText> list,
    Order order,
    DateTime printTime, {
    required bool useContactLabel,
    String? phone,
  }) {
    final customer = order.customerName?.trim();
    if (customer != null && customer.isNotEmpty) {
      list.add(_text('客户: $customer'));
    }
    final contact = order.customerPhone?.trim();
    if (contact != null && contact.isNotEmpty) {
      list.add(_text('${useContactLabel ? '联系方式' : '电话'}: $contact'));
    } else if (phone != null && phone.isNotEmpty) {
      list.add(_text('${useContactLabel ? '联系方式' : '电话'}: $phone'));
    }
    list.add(_text('时间: ${Formatters.dateTime(printTime)}'));
  }

  static void _appendTotals(List<bp.LineText> list, Order order, int mm) {
    list.add(_text(
      '合计    ${Formatters.qty(order.totalQuantity)}    ${Formatters.money(order.totalAmount)}',
    ));
    list.add(_text(
      '收款额: ¥${Formatters.printTotalMoney(order.totalAmount)}',
      bold: true,
      zoom: 2,
      alignRight: true,
    ));
  }

  static void _appendFooter(
    List<bp.LineText> list,
    String displayFooter,
    PrintTemplateSettings template,
  ) {
    list.add(bp.LineText(linefeed: 1));
    if (displayFooter.isNotEmpty) {
      list.add(_text(displayFooter, center: true));
    }
    list.add(bp.LineText(linefeed: 1));
    list.add(bp.LineText(linefeed: 1));
    list.add(bp.LineText(linefeed: 1));
  }

  static String _cashierItemLine(OrderItem it, int lw) {
    final origin = ReceiptItemHelper.originOrDash(it);
    final line =
        '${it.productName}  $origin  ${Formatters.qty(it.quantity)}  '
        '${Formatters.money(it.price)}  ${Formatters.money(it.subtotal)}';
    return line.length > lw ? line.substring(0, lw) : line;
  }

  static int _lineWidth(int mm) => mm == 80 ? 48 : 32;

  static bp.LineText _divider(int lw) => _text('-' * lw, center: true);

  static bp.LineText _text(
    String content, {
    bool center = false,
    bool alignRight = false,
    bool bold = false,
    int zoom = 1,
  }) =>
      bp.LineText(
        type: bp.LineText.TYPE_TEXT,
        content: content,
        weight: bold ? 1 : 0,
        fontZoom: zoom,
        align: center
            ? bp.LineText.ALIGN_CENTER
            : alignRight
                ? bp.LineText.ALIGN_RIGHT
                : bp.LineText.ALIGN_LEFT,
        linefeed: 1,
      );

  static List<bp.LineText> _row(List<int> cols, List<String> values) {
    final out = <bp.LineText>[];
    for (var i = 0; i < values.length; i++) {
      out.add(bp.LineText(
        type: bp.LineText.TYPE_TEXT,
        content: values[i],
        align: bp.LineText.ALIGN_LEFT,
        absolutePos: cols[i],
        relativePos: 0,
        linefeed: i == values.length - 1 ? 1 : 0,
      ));
    }
    return out;
  }
}
