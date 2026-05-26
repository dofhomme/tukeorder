import 'package:flutter/material.dart';
import 'logo_preview_stub.dart'
    if (dart.library.io) 'logo_preview_io.dart' as img_preview;
import '../models/order.dart';
import '../models/order_item.dart';
import '../models/print_template_settings.dart';
import '../utils/chinese_amount.dart';
import '../utils/formatters.dart';
import '../utils/receipt_item_helper.dart';

/// 打印模版预览（收银小票 / 竖向表格 / 横向表格 / 收款收据）
class ReceiptTemplatePreview extends StatelessWidget {
  const ReceiptTemplatePreview({
    super.key,
    required this.settings,
    this.sampleOrder,
    this.compact = false,
    this.mini = false,
  });

  final PrintTemplateSettings settings;
  final Order? sampleOrder;
  final bool compact;
  /// 模版选择页中的小缩略图
  final bool mini;

  static Order demoOrder() => Order(
        orderNo: 'DEMO001',
        customerName: '深圳市泰森科技有限公司',
        customerPhone: '18888888888',
        totalAmount: 362,
        totalQuantity: 10,
        createdAt: DateTime(2022, 8, 9, 11, 12, 59),
        items: [
          OrderItem(
            productCode: 'F001',
            productName: '蓝莓',
            spec: '智利',
            unit: '盒',
            price: 35,
            quantity: 2,
          ),
          OrderItem(
            productCode: 'F002',
            productName: '木瓜',
            spec: '海南',
            unit: '个',
            price: 18,
            quantity: 3,
          ),
          OrderItem(
            productCode: 'F003',
            productName: '雪梨',
            spec: '河北',
            unit: '斤',
            price: 12,
            quantity: 5,
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final order = sampleOrder ?? demoOrder();
    final timeStr = Formatters.dateTime(settings.effectiveTime);
    final header = settings.headerTitle.isNotEmpty
        ? settings.headerTitle
        : '深圳市尚炜科技有限公司';

    final body = switch (settings.template) {
      PrintTemplateType.cashierReceipt =>
        _cashierPreview(order, header, timeStr),
      PrintTemplateType.verticalTable =>
        _verticalTablePreview(order, header, timeStr),
      PrintTemplateType.horizontalTable =>
        _horizontalTablePreview(order, header, timeStr),
      PrintTemplateType.paymentReceipt =>
        _paymentReceiptPreview(order, header, timeStr),
    };

    if (mini) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: FittedBox(
          fit: BoxFit.contain,
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: 180,
            child: body,
          ),
        ),
      );
    }

    return Container(
      margin: EdgeInsets.symmetric(horizontal: compact ? 8 : 12),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: Colors.grey.shade300),
        borderRadius: BorderRadius.circular(4),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: EdgeInsets.all(compact ? 10 : 14),
            child: body,
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 6),
            decoration: BoxDecoration(
              color: Colors.grey.shade200,
              borderRadius: const BorderRadius.vertical(
                bottom: Radius.circular(3),
              ),
            ),
            child: Text(
              settings.template.label,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
            ),
          ),
        ],
      ),
    );
  }

  double get _fs => mini ? 8 : (compact ? 10 : 11);
  double get _headerFs => mini ? 9 : (compact ? 14 : 15);

  Widget _headerText(String header) => Text(
        header,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: settings.enlargeHeaderFont ? _headerFs + 3 : _headerFs,
          fontWeight: FontWeight.bold,
        ),
      );

  Widget _infoLine(String label, String value) => Padding(
        padding: EdgeInsets.only(bottom: mini ? 1 : 2),
        child: Text(
          '$label: $value',
          style: TextStyle(fontSize: _fs, color: const Color(0xFF333333)),
        ),
      );

  Widget _cashierPreview(Order order, String header, String timeStr) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _headerText(header),
        SizedBox(height: mini ? 2 : 6),
        _infoLine('客户', order.customerName ?? '散客'),
        if ((order.customerPhone ?? '').isNotEmpty)
          _infoLine('联系方式', order.customerPhone!),
        _infoLine('时间', timeStr),
        SizedBox(height: mini ? 4 : 8),
        _plainTableHeader(ReceiptItemHelper.tableColumns),
        ...order.items.map(_plainTableRow),
        SizedBox(height: mini ? 4 : 8),
        _totalRow(order),
        _receivedRow(order),
        if (settings.footerText.isNotEmpty) ...[
          SizedBox(height: mini ? 4 : 8),
          Text(
            settings.footerText,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: _fs),
          ),
        ],
        ..._paymentQrSection(),
      ],
    );
  }

  Widget _verticalTablePreview(Order order, String header, String timeStr) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _headerText(header),
        SizedBox(height: mini ? 2 : 6),
        _infoLine('客户', order.customerName ?? '散客'),
        if ((order.customerPhone ?? '').isNotEmpty)
          _infoLine('联系方式', order.customerPhone!),
        _infoLine('时间', timeStr),
        SizedBox(height: mini ? 4 : 8),
        _borderedTable(order),
        SizedBox(height: mini ? 4 : 8),
        _totalRow(order),
        _receivedRow(order),
        if (settings.footerText.isNotEmpty) ...[
          SizedBox(height: mini ? 4 : 8),
          Text(
            settings.footerText,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: _fs),
          ),
        ],
        ..._paymentQrSection(),
      ],
    );
  }

  Widget _horizontalTablePreview(Order order, String header, String timeStr) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                header,
                style: TextStyle(
                  fontSize: _headerFs,
                  fontWeight: FontWeight.bold,
                ),
              ),
              SizedBox(height: mini ? 2 : 4),
              _infoLine('客户', order.customerName ?? '散客'),
              if ((order.customerPhone ?? '').isNotEmpty)
                _infoLine('联系方式', order.customerPhone!),
              _infoLine('时间', timeStr),
            ],
          ),
        ),
        SizedBox(height: mini ? 4 : 8),
        _borderedTable(
          order,
          columns: ReceiptItemHelper.tableColumns,
          cellBuilder: (it) => [
            ReceiptItemHelper.codeDisplay(it),
            ReceiptItemHelper.unitOrDash(it),
            Formatters.qty(it.quantity),
            Formatters.money(it.price),
            Formatters.money(it.subtotal),
          ],
        ),
        SizedBox(height: mini ? 4 : 8),
        Text(
          '总计大写: ${ChineseAmount.upper(order.totalAmount)}',
          style: TextStyle(fontSize: _fs),
        ),
        Text(
          '总计小写: ¥${Formatters.printTotalMoney(order.totalAmount)}',
          style: TextStyle(fontSize: _fs, fontWeight: FontWeight.bold),
        ),
      ],
    );
  }

  Widget _paymentReceiptPreview(Order order, String header, String timeStr) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '收款收据',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: _headerFs + 2,
            fontWeight: FontWeight.bold,
          ),
        ),
        SizedBox(height: mini ? 2 : 6),
        _infoLine('客户', order.customerName ?? '散客'),
        if ((order.customerPhone ?? '').isNotEmpty)
          _infoLine('联系方式', order.customerPhone!),
        _infoLine('时间', timeStr),
        SizedBox(height: mini ? 4 : 8),
        Container(
          decoration: BoxDecoration(
            border: Border.all(color: Colors.grey.shade400),
          ),
          child: Column(
            children: [
              Container(
                padding: EdgeInsets.all(mini ? 2 : 4),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: Colors.grey.shade400)),
                ),
                child: Text(
                  '今收到 ${order.customerName ?? ''} 货款',
                  style: TextStyle(fontSize: _fs),
                ),
              ),
              Padding(
                padding: EdgeInsets.all(mini ? 4 : 8),
                child: Text(
                  ChineseAmount.upper(order.totalAmount),
                  style: TextStyle(
                    fontSize: _fs + 1,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Container(
                padding: EdgeInsets.all(mini ? 2 : 4),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: Colors.grey.shade400)),
                ),
                child: Text(
                  '¥${Formatters.printTotalMoney(order.totalAmount)}',
                  style: TextStyle(fontSize: _fs, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: mini ? 4 : 8),
        Text(
          '此据一式两份，双方各执一份',
          style: TextStyle(fontSize: _fs - 1, color: Colors.grey.shade600),
        ),
      ],
    );
  }

  Widget _borderedTable(
    Order order, {
    List<String>? columns,
    List<String> Function(OrderItem)? cellBuilder,
  }) {
    final cols = columns ?? ReceiptItemHelper.tableColumns;
    final border = BorderSide(color: Colors.grey.shade400, width: 0.8);
    return Table(
      border: TableBorder(
        top: border,
        left: border,
        right: border,
        bottom: border,
        horizontalInside: border,
        verticalInside: border,
      ),
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      columnWidths: {
        for (var i = 0; i < cols.length; i++)
          i: FlexColumnWidth(cols[i] == '货号' ? 2 : 1),
      },
      children: [
        TableRow(
          children: cols
              .map(
                (c) => Padding(
                  padding: EdgeInsets.all(mini ? 1 : 3),
                  child: Text(
                    c,
                    style: TextStyle(
                      fontSize: _fs,
                      fontWeight: FontWeight.bold,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              )
              .toList(),
        ),
        ...order.items.map((it) {
          final cells = cellBuilder?.call(it) ??
              [
                ReceiptItemHelper.codeDisplay(it),
                ReceiptItemHelper.unitOrDash(it),
                Formatters.qty(it.quantity),
                Formatters.money(it.price),
                Formatters.money(it.subtotal),
              ];
          return TableRow(
            children: cells
                .map(
                  (c) => Padding(
                    padding: EdgeInsets.all(mini ? 1 : 3),
                    child: Text(
                      c,
                      style: TextStyle(fontSize: _fs),
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
                .toList(),
          );
        }),
        TableRow(
          children: [
            Padding(
              padding: EdgeInsets.all(mini ? 1 : 3),
              child: Text('合计', style: TextStyle(fontSize: _fs, fontWeight: FontWeight.bold)),
            ),
            const SizedBox.shrink(),
            Padding(
              padding: EdgeInsets.all(mini ? 1 : 3),
              child: Text(
                Formatters.qty(order.totalQuantity),
                style: TextStyle(fontSize: _fs, fontWeight: FontWeight.bold),
                textAlign: TextAlign.center,
              ),
            ),
            const SizedBox.shrink(),
            Padding(
              padding: EdgeInsets.all(mini ? 1 : 3),
              child: Text(
                Formatters.money(order.totalAmount),
                style: TextStyle(fontSize: _fs, fontWeight: FontWeight.bold),
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _plainTableHeader(List<String> cols) {
    return Row(
      children: cols
          .map(
            (c) => Expanded(
              flex: c == '货号' ? 2 : 1,
              child: Text(
                c,
                style: TextStyle(fontSize: _fs, fontWeight: FontWeight.bold),
                textAlign: TextAlign.center,
              ),
            ),
          )
          .toList(),
    );
  }

  Widget _plainTableRow(OrderItem it) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: mini ? 1 : 2),
      child: Row(
        children: [
          Expanded(
            flex: 2,
            child: Text(
              ReceiptItemHelper.codeDisplay(it),
              style: TextStyle(fontSize: _fs),
            ),
          ),
          Expanded(
            child: Text(
              ReceiptItemHelper.unitOrDash(it),
              style: TextStyle(fontSize: _fs),
              textAlign: TextAlign.center,
            ),
          ),
          Expanded(
            child: Text(
              Formatters.qty(it.quantity),
              style: TextStyle(fontSize: _fs),
              textAlign: TextAlign.center,
            ),
          ),
          Expanded(
            child: Text(
              Formatters.money(it.price),
              style: TextStyle(fontSize: _fs),
              textAlign: TextAlign.center,
            ),
          ),
          Expanded(
            child: Text(
              Formatters.money(it.subtotal),
              style: TextStyle(fontSize: _fs),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }

  Widget _totalRow(Order order) => Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text('合计', style: TextStyle(fontSize: _fs, fontWeight: FontWeight.bold)),
          Text(
            '${Formatters.qty(order.totalQuantity)}    ${Formatters.money(order.totalAmount)}',
            style: TextStyle(fontSize: _fs, fontWeight: FontWeight.bold),
          ),
        ],
      );

  Widget _receivedRow(Order order) => Padding(
        padding: EdgeInsets.only(top: mini ? 2 : 4),
        child: Text(
          '收款额: ¥${Formatters.printTotalMoney(order.totalAmount)}',
          style: TextStyle(
            fontSize: _fs + 1,
            fontWeight: FontWeight.bold,
            color: Colors.redAccent,
          ),
        ),
      );

  List<Widget> _paymentQrSection() {
    if (!settings.printPaymentQr) return const [];
    if (settings.hasWechatQr) {
      return [
        SizedBox(height: mini ? 4 : 10),
        Center(
          child: SizedBox(
            width: mini ? 36 : 64,
            height: mini ? 36 : 64,
            child: img_preview.buildLogoPreview(settings.wechatQrPath!),
          ),
        ),
      ];
    }
    if (settings.hasAlipayQr) {
      return [
        SizedBox(height: mini ? 4 : 10),
        Center(
          child: SizedBox(
            width: mini ? 36 : 64,
            height: mini ? 36 : 64,
            child: img_preview.buildLogoPreview(settings.alipayQrPath!),
          ),
        ),
      ];
    }
    return [
      SizedBox(height: mini ? 4 : 10),
      Center(
        child: Container(
          width: mini ? 36 : 56,
          height: mini ? 36 : 56,
          decoration: BoxDecoration(
            border: Border.all(color: Colors.grey.shade400),
          ),
          child: Icon(
            Icons.qr_code_2,
            color: Colors.grey.shade500,
            size: mini ? 24 : 40,
          ),
        ),
      ),
    ];
  }
}
