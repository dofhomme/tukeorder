import 'package:flutter/foundation.dart';

import '../models/customer.dart';
import '../models/order.dart';
import '../models/order_item.dart';
import '../models/product.dart';
import '../services/database_service.dart';
import '../services/user_price_memory_service.dart';
import '../utils/formatters.dart';
import 'cart_provider.dart';

/// 销售本子中的一行
class SalesRowData {
  SalesRowData();

  String productCode = '';
  String productName = '';
  String unit = '';
  String quantityText = '';
  String priceText = '';

  double? get quantity => double.tryParse(quantityText.trim());
  double? get price => double.tryParse(priceText.trim());

  double get subtotal {
    final q = quantity ?? 0;
    final p = price ?? 0;
    return q * p;
  }

  bool get hasContent =>
      productName.trim().isNotEmpty && (quantity ?? 0) > 0;

  void clear() {
    productCode = '';
    productName = '';
    unit = '';
    quantityText = '';
    priceText = '';
  }

  SalesRowData clone() {
    final c = SalesRowData();
    c.productCode = productCode;
    c.productName = productName;
    c.unit = unit;
    c.quantityText = quantityText;
    c.priceText = priceText;
    return c;
  }

  void applyProduct(Product p) {
    productCode = p.code;
    productName = p.name;
    unit = p.unit ?? '';
    priceText = _formatNum(p.price);
    if (quantityText.isEmpty) quantityText = '1';
  }

  /// 将当前行的货号与单价写入个人价表（异步，不阻塞 UI）。
  void persistUserPrice() {
    final code = productCode.trim().isNotEmpty
        ? productCode.trim()
        : productName.trim();
    final p = price;
    if (code.isEmpty || p == null || p < 0) return;
    UserPriceMemoryService.instance.savePrice(code, p);
  }

  static String _formatNum(double v) {
    if (v == v.roundToDouble()) return v.toInt().toString();
    return v.toString();
  }
}

/// 首页销售开单状态
class SalesSheetProvider extends ChangeNotifier {
  static const defaultRowCount = 8;
  static const rowAppendBatch = 8;

  final List<SalesRowData> rows =
      List.generate(defaultRowCount, (_) => SalesRowData());

  Customer? selectedCustomer;
  String? remark;
  DateTime sheetDate = DateTime.now();

  bool isPaid = false;
  bool isPickedUp = false;
  bool isDelivered = false;
  String? pickupPhotoPath;
  String? deliveryPhotoPath;

  List<SalesRowData>? _undoRows;
  Customer? _undoCustomer;
  DateTime? _undoDate;

  double get totalAmount =>
      rows.fold(0.0, (sum, r) => sum + (r.hasContent ? r.subtotal : 0));

  int get filledRowCount => rows.where((r) => r.hasContent).length;

  bool get isEmpty => filledRowCount == 0;

  bool get canRestore => _undoRows != null;

  void selectCustomer(Customer? customer) {
    selectedCustomer = customer;
    notifyListeners();
  }

  void setSheetDate(DateTime date) {
    sheetDate = Formatters.combineDateWithNow(date);
    notifyListeners();
  }

  void setIsPaid(bool v) {
    isPaid = v;
    notifyListeners();
  }

  void setIsPickedUp(bool v) {
    isPickedUp = v;
    notifyListeners();
  }

  void setIsDelivered(bool v) {
    isDelivered = v;
    notifyListeners();
  }

  void setPickupPhotoPath(String? path) {
    pickupPhotoPath = path;
    notifyListeners();
  }

  void setDeliveryPhotoPath(String? path) {
    deliveryPhotoPath = path;
    notifyListeners();
  }

  void updateRow(int index) {
    if (index >= 0 && index < rows.length) notifyListeners();
  }

  Future<void> lookupProductAtRow(int index) async {
    if (index < 0 || index >= rows.length) return;
    final row = rows[index];
    final name = row.productName.trim();
    if (name.isEmpty) return;

    Product? p = await DatabaseService.instance.findProductByCode(name);
    if (p == null) {
      final list =
          await DatabaseService.instance.searchProducts(name, limit: 8);
      for (final item in list) {
        if (item.name == name || item.code == name) {
          p = item;
          break;
        }
      }
      p ??= list.isNotEmpty ? list.first : null;
    }
    if (p != null) {
      p = await UserPriceMemoryService.instance.withUserPrice(p);
      final next = SalesRowData()..applyProduct(p);
      if (row.quantityText.trim().isNotEmpty) {
        next.quantityText = row.quantityText;
      }
      rows[index] = next;
      notifyListeners();
    }
  }

  Future<void> applyProductToRow(int index, Product p) async {
    if (index < 0 || index >= rows.length) return;
    p = await UserPriceMemoryService.instance.withUserPrice(p);
    final next = SalesRowData()..applyProduct(p);
    rows[index] = next;
    notifyListeners();
  }

  void snapshotForUndo() {
    _undoRows = rows.map((r) => r.clone()).toList();
    _undoCustomer = selectedCustomer;
    _undoDate = sheetDate;
  }

  void restoreUndo() {
    if (_undoRows == null) return;
    for (var i = 0; i < rows.length; i++) {
      rows[i] = i < _undoRows!.length
          ? _undoRows![i].clone()
          : SalesRowData();
    }
    selectedCustomer = _undoCustomer;
    if (_undoDate != null) sheetDate = _undoDate!;
    notifyListeners();
  }

  void clearAll({bool keepUndo = false}) {
    if (!keepUndo) snapshotForUndo();
    for (var i = 0; i < rows.length; i++) {
      rows[i] = SalesRowData();
    }
    selectedCustomer = null;
    remark = null;
    isPaid = false;
    isPickedUp = false;
    isDelivered = false;
    pickupPhotoPath = null;
    deliveryPhotoPath = null;
    notifyListeners();
  }

  void addRow() {
    rows.add(SalesRowData());
    notifyListeners();
  }

  /// 至少保持 [min] 行（用于铺满可视区域）。
  void ensureMinRows(int min) {
    if (min <= rows.length) return;
    while (rows.length < min) {
      rows.add(SalesRowData());
    }
    notifyListeners();
  }

  /// 滚动到底部时追加行。
  void appendRows([int count = rowAppendBatch]) {
    if (count <= 0) return;
    for (var i = 0; i < count; i++) {
      rows.add(SalesRowData());
    }
    notifyListeners();
  }

  Future<Order?> buildOrder() async {
    final items = <OrderItem>[];
    for (final r in rows) {
      if (!r.hasContent) continue;
      final q = r.quantity ?? 0;
      final p = r.price ?? 0;
      if (q <= 0) continue;
      // 货号即用户输入（商品名列）；选库商品时 applyProduct 会写入 code
      final code = r.productCode.trim().isNotEmpty
          ? r.productCode.trim()
          : r.productName.trim();
      items.add(OrderItem(
        productCode: code,
        productName: r.productName.trim(),
        unit: r.unit.trim().isEmpty ? null : r.unit.trim(),
        price: p,
        quantity: q,
      ));
    }
    if (items.isEmpty) return null;

    final totalQty =
        items.fold(0, (sum, it) => sum + it.quantity.ceil());

    final order = Order(
      orderNo: CartProvider.generateOrderNo(),
      customerName: selectedCustomer?.name,
      customerPhone: selectedCustomer?.phone,
      remark: remark,
      totalAmount: totalAmount,
      totalQuantity: totalQty,
      createdAt: Formatters.combineDateWithNow(sheetDate),
      items: items,
      isPaid: isPaid,
      isPickedUp: isPickedUp,
      isDelivered: isDelivered,
      pickupPhotoPath: pickupPhotoPath,
      deliveryPhotoPath: deliveryPhotoPath,
    );
    await UserPriceMemoryService.instance.saveFromOrder(order);
    return order;
  }
}
