import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/order.dart';
import '../models/order_item.dart';
import '../services/shop_settings_service.dart';
import '../utils/formatters.dart';

/// 销售单图片卡片（用于预览与导出）
class ReceiptImageCard extends StatelessWidget {
  const ReceiptImageCard({
    super.key,
    required this.order,
    required this.shopName,
    this.address,
    this.phone,
    this.footer,
    this.sheetDate,
    this.width = 360,
  });

  final Order order;
  final String shopName;
  final String? address;
  final String? phone;
  final String? footer;
  final DateTime? sheetDate;
  final double width;

  @override
  Widget build(BuildContext context) {
    final date = sheetDate ?? order.createdAt;
    final dateStr = DateFormat('yyyy-MM-dd').format(date);

    return Container(
      width: width,
      color: Colors.white,
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            shopName,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          if (address != null && address!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(address!, textAlign: TextAlign.center, style: _sub),
          ],
          if (phone != null && phone!.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text('电话: $phone', textAlign: TextAlign.center, style: _sub),
          ],
          const SizedBox(height: 8),
          const Text(
            '销售单',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          const Divider(height: 20),
          _infoRow('单号', order.orderNo),
          _infoRow('日期', dateStr),
          if ((order.customerName ?? '').isNotEmpty)
            _infoRow('客户', order.customerName!),
          if ((order.customerPhone ?? '').isNotEmpty)
            _infoRow('电话', order.customerPhone!),
          const SizedBox(height: 8),
          Container(
            decoration: BoxDecoration(
              border: Border.all(color: const Color(0xFFD0D7DE)),
            ),
            child: Column(
              children: [
                _tableHeader(),
                ...order.items.map(_tableRow),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('合计数量: ${order.totalQuantity}',
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              Text(
                '合计: ¥${Formatters.money(order.totalAmount)}',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                  color: Colors.redAccent,
                ),
              ),
            ],
          ),
          if ((order.remark ?? '').isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('备注: ${order.remark}', style: _sub),
          ],
          if (footer != null && footer!.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(footer!, textAlign: TextAlign.center, style: _sub),
          ],
        ],
      ),
    );
  }

  static const _sub = TextStyle(fontSize: 12, color: Color(0xFF666666));

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          SizedBox(
            width: 48,
            child: Text(label, style: const TextStyle(color: Color(0xFF888888))),
          ),
          Expanded(child: Text(value)),
        ],
      ),
    );
  }

  Widget _tableHeader() {
    return Container(
      color: const Color(0xFFE8EEF4),
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
      child: const Row(
        children: [
          Expanded(flex: 4, child: Text('商品名', style: TextStyle(fontWeight: FontWeight.bold))),
          Expanded(flex: 2, child: Text('数量', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.bold))),
          Expanded(flex: 2, child: Text('单价', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.bold))),
          Expanded(flex: 2, child: Text('小计', textAlign: TextAlign.right, style: TextStyle(fontWeight: FontWeight.bold))),
        ],
      ),
    );
  }

  Widget _tableRow(OrderItem item) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Color(0xFFD0D7DE))),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 4,
            child: Text(item.productName, style: const TextStyle(fontSize: 13)),
          ),
          Expanded(
            flex: 2,
            child: Text(
              '${Formatters.qty(item.quantity)}${item.unit ?? ''}',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13),
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              Formatters.money(item.price),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13),
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              Formatters.money(item.subtotal),
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

/// 将 RepaintBoundary 渲染为 PNG 并保存到本地
class OrderImageExportService {
  static Future<String> savePng(GlobalKey boundaryKey, String fileName) async {
    final bytes = await capturePng(boundaryKey);
    final dir = await _exportDir();
    final path = p.join(dir.path, fileName);
    await File(path).writeAsBytes(bytes, flush: true);
    return path;
  }

  static Future<Uint8List> capturePng(GlobalKey boundaryKey) async {
    final boundary = boundaryKey.currentContext?.findRenderObject()
        as RenderRepaintBoundary?;
    if (boundary == null) {
      throw StateError('无法捕获图片，请稍后重试');
    }
    final image = await boundary.toImage(pixelRatio: 3.0);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    if (byteData == null) {
      throw StateError('图片编码失败');
    }
    return byteData.buffer.asUint8List();
  }

  static Future<Directory> _exportDir() async {
    Directory? dir;
    try {
      dir = await getDownloadsDirectory();
    } catch (_) {}
    dir ??= await getApplicationDocumentsDirectory();
    final out = Directory(p.join(dir.path, 'tukorder_exports'));
    if (!out.existsSync()) {
      await out.create(recursive: true);
    }
    return out;
  }

  static String defaultFileName(Order order) {
    final ts = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
    return '销售单_${order.orderNo}_$ts.png';
  }
}

/// 导出图片预览弹窗
class OrderImageExportDialog extends StatefulWidget {
  const OrderImageExportDialog({
    super.key,
    required this.order,
    this.sheetDate,
  });

  final Order order;
  final DateTime? sheetDate;

  static Future<void> show(
    BuildContext context, {
    required Order order,
    DateTime? sheetDate,
  }) {
    return showDialog<void>(
      context: context,
      builder: (_) => OrderImageExportDialog(
        order: order,
        sheetDate: sheetDate,
      ),
    );
  }

  @override
  State<OrderImageExportDialog> createState() => _OrderImageExportDialogState();
}

class _OrderImageExportDialogState extends State<OrderImageExportDialog> {
  final _boundaryKey = GlobalKey();
  bool _saving = false;
  String? _savedPath;
  late Future<ShopSettings> _shopFuture;

  @override
  void initState() {
    super.initState();
    _shopFuture = ShopSettingsService.instance.load();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _savedPath = null;
    });
    await Future<void>.delayed(const Duration(milliseconds: 100));
    try {
      final path = await OrderImageExportService.savePng(
        _boundaryKey,
        OrderImageExportService.defaultFileName(widget.order),
      );
      if (mounted) {
        setState(() {
          _savedPath = path;
          _saving = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('保存失败: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('导出销售单图片'),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              RepaintBoundary(
                key: _boundaryKey,
                child: FutureBuilder<ShopSettings>(
                  future: _shopFuture,
                  builder: (context, snap) {
                    final shop = snap.data;
                    return ReceiptImageCard(
                      order: widget.order,
                      shopName: shop?.name ?? '图可开单',
                      address: shop?.address,
                      phone: shop?.phone,
                      footer: shop?.footer,
                      sheetDate: widget.sheetDate,
                    );
                  },
                ),
              ),
              if (_savedPath != null) ...[
                const SizedBox(height: 12),
                SelectableText(
                  '已保存至:\n$_savedPath',
                  style: const TextStyle(fontSize: 12, color: Colors.green),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('保存图片'),
        ),
      ],
    );
  }
}
