import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../providers/sales_sheet_provider.dart';
import '../services/printer/receipt_text_renderer.dart';
import '../services/shop_settings_service.dart';
import '../utils/formatters.dart';

/// 底部栏：打印文本预览（当前单子小票样式）
class PrintTextTabScreen extends StatelessWidget {
  const PrintTextTabScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('打印文本')),
      body: Consumer<SalesSheetProvider>(
        builder: (_, sheet, __) {
          final order = sheet.buildOrder();
          if (order == null) {
            return const Center(
              child: Text(
                '请先在「首页」填写商品行\n保存或打印后会显示对应文本',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey),
              ),
            );
          }
          return FutureBuilder<ShopSettings>(
            future: ShopSettingsService.instance.load(),
            builder: (context, snap) {
              final shop = snap.data;
              final text = ReceiptTextRenderer.render(
                order,
                shopName: shop?.name ?? '图可',
                footer: shop?.footer,
                address: shop?.address,
                phone: shop?.phone,
              );
              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        Text(
                          '合计 ¥${Formatters.money(sheet.totalAmount)}',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          icon: const Icon(Icons.copy),
                          tooltip: '复制',
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: text));
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('已复制到剪贴板')),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Container(
                      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                      padding: const EdgeInsets.all(12),
                      color: Colors.grey.shade100,
                      child: SingleChildScrollView(
                        child: SelectableText(
                          text,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 13,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}
