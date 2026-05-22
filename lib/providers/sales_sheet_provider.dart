import 'package:flutter/foundation.dart';

import '../models/order.dart';
import '../models/order_item.dart';
import '../models/customer.dart';
import '../services/database_service.dart';
import 'cart_provider.dart';

/// 销售本子中的一行
class SalesRowData {
  SalesRowData();

  String productCode = '';
  String unit = '';
  String quantityText = '';
  String priceText = '';
  String productName = '';

  double? get quantity => double.tryParse(quantityText.trim());
  double? get price => double.tryParse(priceText.trim());

  double get subtotal {
    final q = quantity ?? 0;
    final p = price ?? 0;
    return q * p;
  }

  bool get hasContent =>
      productCode.trim().isNotEmpty && (quantity ?? 0) > 0;

  void clear() {
    productCode = '';
    unit = '';
    quantityText = '';
    priceText = '';
    productName = '';
  }

  void applyProduct({
    required String code,
    required String name,
    String? unitValue,
    required double priceValue,
  }) {
    productCode = code;
    productName = name;
    unit = unitValue ?? '';
    priceText = _formatNum(priceValue);
    if (quantityText.isEmpty) quantityText = '1';
  }

  static String _formatNum(double v) {
    if (v == v.roundToDouble()) return v.toInt().toString();
    return v.toString();
  }
}

/// 首页销售开单状态
class SalesSheetProvider extends ChangeNotifier {
  static const defaultRowCount = 12;

  final List<SalesRowData> rows =
      List.generate(defaultRowCount, (_) => SalesRowData());

  Customer? selectedCustomer;
  String? remark;

  double get totalAmount =>
      rows.fold(0.0, (sum, r) => sum + (r.hasContent ? r.subtotal : 0));

  int get filledRowCount => rows.where((r) => r.hasContent).length;

  bool get isEmpty => filledRowCount == 0;

  void selectCustomer(Customer? customer) {
    selectedCustomer = customer;
    notifyListeners();
  }

  void updateRow(int index) {
    if (index >= 0 && index < rows.length) notifyListeners();
  }

  Future<void> lookupProductCode(int index) async {
    if (index < 0 || index >= rows.length) return;
    final code = rows[index].productCode.trim();
    if (code.isEmpty) return;
    final p = await DatabaseService.instance.findProductByCode(code);
    if (p != null) {
      rows[index].applyProduct(
        code: p.code,
        name: p.name,
        unitValue: p.unit,
        priceValue: p.price,
      );
      notifyListeners();
    }
  }

  void clearAll() {
    for (final r in rows) {
      r.clear();
    }
    selectedCustomer = null;
    remark = null;
    notifyListeners();
  }

  void addRow() {
    rows.add(SalesRowData());
    notifyListeners();
  }

  Order? buildOrder() {
    final items = <OrderItem>[];
    for (final r in rows) {
      if (!r.hasContent) continue;
      final q = r.quantity ?? 0;
      final p = r.price ?? 0;
      if (q <= 0) continue;
      items.add(OrderItem(
        productCode: r.productCode.trim(),
        productName: r.productName.isNotEmpty
            ? r.productName
            : r.productCode.trim(),
        unit: r.unit.trim().isEmpty ? null : r.unit.trim(),
        price: p,
        quantity: q,
      ));
    }
    if (items.isEmpty) return null;

    final totalQty =
        items.fold(0, (sum, it) => sum + it.quantity.ceil());

    return Order(
      orderNo: CartProvider.generateOrderNo(),
      customerName: selectedCustomer?.name,
      customerPhone: selectedCustomer?.phone,
      remark: remark,
      totalAmount: totalAmount,
      totalQuantity: totalQty,
      items: items,
    );
  }
}
