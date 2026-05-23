import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'logo_preview_stub.dart'
    if (dart.library.io) 'logo_preview_io.dart' as img_preview;
import '../models/order.dart';
import '../models/order_item.dart';
import '../models/print_template_settings.dart';
import '../utils/formatters.dart';

/// 打印模版预览（竖向表格样式）
class ReceiptTemplatePreview extends StatelessWidget {
  const ReceiptTemplatePreview({
    super.key,
    required this.settings,
    this.sampleOrder,
    this.compact = false,
  });

  final PrintTemplateSettings settings;
  final Order? sampleOrder;
  final bool compact;

  static Order demoOrder() => Order(
        orderNo: 'DEMO001',
        customerName: '示例客户',
        totalAmount: 128.5,
        totalQuantity: 3,
        createdAt: DateTime.now(),
        items: [
          OrderItem(
            productCode: 'A001',
            productName: '示例商品A',
            unit: '件',
            price: 35,
            quantity: 2,
          ),
          OrderItem(
            productCode: 'B002',
            productName: '示例商品B',
            unit: 'kg',
            price: 58.5,
            quantity: 1,
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final order = sampleOrder ?? demoOrder();
    final timeStr =
        DateFormat('yyyy-MM-dd HH:mm:ss').format(settings.effectiveTime);
    final header = settings.headerTitle.isNotEmpty
        ? settings.headerTitle
        : 'XXXX有限公司';

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12),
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
            child: settings.template == PrintTemplateType.simpleText
                ? _simplePreview(header, timeStr)
                : _tablePreview(order, header, timeStr),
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

  Widget _simplePreview(String header, String timeStr) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          header,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: settings.enlargeHeaderFont ? 18 : 15,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 6),
        Text(timeStr, style: const TextStyle(fontSize: 11, color: Colors.grey)),
        const SizedBox(height: 8),
        const Text(
          '（自定义文本按行打印）',
          style: TextStyle(fontSize: 12, color: Color(0xFF888888)),
        ),
        if (settings.footerText.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            settings.footerText,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 11),
          ),
        ],
        ..._paymentQrSection(),
      ],
    );
  }

  Widget _tablePreview(Order order, String header, String timeStr) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          header,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: settings.enlargeHeaderFont ? 18 : 15,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          timeStr,
          style: const TextStyle(fontSize: 11, color: Color(0xFF666666)),
        ),
        const SizedBox(height: 8),
        _tableHeader(),
        ...order.items.map(_tableRow),
        const Divider(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('合计', style: TextStyle(fontWeight: FontWeight.bold)),
            Text(
              '¥${Formatters.money(order.totalAmount)}',
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                color: Colors.redAccent,
              ),
            ),
          ],
        ),
        if (settings.footerText.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            settings.footerText,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 11),
          ),
        ],
        ..._paymentQrSection(),
      ],
    );
  }

  List<Widget> _paymentQrSection() {
    if (!settings.printPaymentQr) return const [];
    final items = <Widget>[];
    if (settings.hasWechatQr) {
      items.add(_qrPreview('微信', settings.wechatQrPath!));
    }
    if (settings.hasAlipayQr) {
      items.add(_qrPreview('支付宝', settings.alipayQrPath!));
    }
    if (items.isEmpty) {
      return [
        const SizedBox(height: 10),
        Center(
          child: Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              border: Border.all(color: Colors.grey.shade400),
            ),
            child: Icon(Icons.qr_code_2, color: Colors.grey.shade500, size: 40),
          ),
        ),
      ];
    }
    return [
      const SizedBox(height: 10),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: items
            .expand((w) => [w, const SizedBox(width: 12)])
            .toList()
          ..removeLast(),
      ),
    ];
  }

  Widget _qrPreview(String label, String path) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: const TextStyle(fontSize: 10, color: Color(0xFF666666))),
        const SizedBox(height: 4),
        SizedBox(
          width: 64,
          height: 64,
          child: img_preview.buildLogoPreview(path),
        ),
      ],
    );
  }

  Widget _tableHeader() {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: Colors.grey.shade400),
        ),
      ),
      child: const Row(
        children: [
          Expanded(flex: 3, child: Text('商品', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold))),
          Expanded(child: Text('数量', textAlign: TextAlign.center, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold))),
          Expanded(child: Text('单价', textAlign: TextAlign.center, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold))),
          Expanded(child: Text('金额', textAlign: TextAlign.right, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold))),
        ],
      ),
    );
  }

  Widget _tableRow(OrderItem it) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 3,
            child: Text(it.productName, style: const TextStyle(fontSize: 11)),
          ),
          Expanded(
            child: Text(
              Formatters.qty(it.quantity),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11),
            ),
          ),
          Expanded(
            child: Text(
              Formatters.money(it.price),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11),
            ),
          ),
          Expanded(
            child: Text(
              Formatters.money(it.subtotal),
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }
}
