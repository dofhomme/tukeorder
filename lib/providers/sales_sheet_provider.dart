import 'package:flutter/foundation.dart';

import '../models/customer.dart';
import '../models/order.dart';
import '../models/order_item.dart';
import '../models/product.dart';
import '../services/customer_service.dart';
import '../services/database_service.dart';
import '../services/user_price_memory_service.dart';
import '../services/auth_service.dart';
import '../services/permission_service.dart';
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
      productName.trim().isNotEmpty && (quantity ?? 0) != 0;

  /// 退单模式下数量输入自动带负号
  static String normalizeReturnQtyText(String raw) {
    final t = raw.trim();
    if (t.isEmpty || t == '-') return raw;
    if (t.startsWith('-')) return raw;
    return '-$t';
  }

  void ensureReturnQuantity() {
    final q = quantity;
    if (q == null || q == 0) {
      quantityText = '-1';
    } else if (q > 0) {
      quantityText = '-${q.abs()}';
    }
  }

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

  void applyProduct(Product p, {bool resetQuantity = false, bool returnMode = false}) {
    productCode = p.code;
    // 首页商品名列实际录入货号；选库商品时填入货号便于开单
    productName = p.code.isNotEmpty ? p.code : p.name;
    unit = p.unit ?? '';
    priceText = _formatNum(p.price);
    if (resetQuantity || quantityText.trim().isEmpty) {
      quantityText = returnMode ? '-1' : '1';
    } else if (returnMode) {
      ensureReturnQuantity();
    }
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
  bool isShipped = false;
  bool isDelivered = false;
  List<String> trackingNos = [];
  String? deliveryPhotoPath;

  bool isReturnMode = false;
  DateTime? returnForDate;

  /// 当前本子已落库的订单（未点「另存」前再次保存/打印会覆盖同一条）。
  int? activeOrderId;
  String? activeOrderNo;
  int? activeCreatedByUserId;
  String? activeCreatedByPhone;
  String? activeCreatedByName;

  List<SalesRowData>? _undoRows;
  Customer? _undoCustomer;
  DateTime? _undoDate;

  double get totalAmount =>
      rows.fold(0.0, (sum, r) => sum + (r.hasContent ? r.subtotal : 0));

  int get filledRowCount => rows.where((r) => r.hasContent).length;

  bool get isEmpty => filledRowCount == 0;

  bool get canRestore => _undoRows != null;

  /// 开启退单模式：选择退单日期，同步开单日期，自动写入备注，数量变负
  Future<void> startReturnMode(DateTime returnDate) async {
    isReturnMode = true;
    returnForDate =
        DateTime(returnDate.year, returnDate.month, returnDate.day);
    sheetDate = Formatters.combineDateWithNow(returnForDate!);
    remark = await _buildReturnRemark(returnForDate!);
    for (final row in rows) {
      if (row.productName.trim().isNotEmpty) {
        row.ensureReturnQuantity();
      }
    }
    notifyListeners();
  }

  void exitReturnMode() {
    if (!isReturnMode) return;
    isReturnMode = false;
    returnForDate = null;
    for (final row in rows) {
      final q = row.quantity;
      if (q != null && q < 0) {
        final abs = q.abs();
        row.quantityText = abs == abs.roundToDouble()
            ? abs.toInt().toString()
            : abs.toString();
      }
    }
    notifyListeners();
  }

  Future<String> _buildReturnRemark(DateTime d) async {
    final phone = await AuthService.instance.loggedInPhone ?? '';
    final name = PermissionService.profile.displayName;
    final dateLabel = Formatters.date(d);
    final userPart = [name, phone].where((s) => s.isNotEmpty).join(' ');
    return userPart.isEmpty
        ? '【$dateLabel退单】'
        : '【$dateLabel退单】经办：$userPart';
  }

  Future<void> _refreshReturnRemark() async {
    if (!isReturnMode || returnForDate == null) return;
    remark = await _buildReturnRemark(returnForDate!);
    notifyListeners();
  }

  void selectCustomer(Customer? customer) {
    selectedCustomer = customer;
    notifyListeners();
  }

  void setSheetDate(DateTime date) {
    sheetDate = Formatters.combineDateWithNow(date);
    if (isReturnMode) {
      returnForDate = DateTime(date.year, date.month, date.day);
      _refreshReturnRemark();
    }
    notifyListeners();
  }

  void setIsPaid(bool v) {
    isPaid = v;
    notifyListeners();
  }

  void setIsShipped(bool v) {
    isShipped = v;
    if (!v) {
      trackingNos = [];
    }
    notifyListeners();
  }

  void setIsDelivered(bool v) {
    isDelivered = v;
    if (!v) {
      deliveryPhotoPath = null;
    }
    notifyListeners();
  }

  void setTrackingNos(List<String> nos) {
    trackingNos = nos
        .map((e) => e.trim())
        .where((s) => s.isNotEmpty)
        .toList();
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
      final next = SalesRowData()
        ..applyProduct(p, returnMode: isReturnMode);
      rows[index] = next;
      notifyListeners();
    }
  }

  Future<void> applyProductToRow(int index, Product p) async {
    if (index < 0 || index >= rows.length) return;
    p = await UserPriceMemoryService.instance.withUserPrice(p);
    final next = SalesRowData()
      ..applyProduct(p, resetQuantity: true, returnMode: isReturnMode);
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
    isShipped = false;
    isDelivered = false;
    trackingNos = [];
    deliveryPhotoPath = null;
    isReturnMode = false;
    returnForDate = null;
    clearActiveOrder();
    notifyListeners();
  }

  void clearActiveOrder() {
    activeOrderId = null;
    activeOrderNo = null;
    activeCreatedByUserId = null;
    activeCreatedByPhone = null;
    activeCreatedByName = null;
  }

  void bindActiveOrder(int id, String orderNo) {
    activeOrderId = id;
    activeOrderNo = orderNo;
  }

  /// 从已有订单加载到首页本子（修改模式：保存时覆盖原单号）
  Future<void> loadFromOrder(Order order) async {
    snapshotForUndo();

    selectedCustomer = null;
    if (order.customerName != null && order.customerName!.trim().isNotEmpty) {
      final all = await CustomerService.instance.loadAll();
      final info = RecentOrderCustomerInfo(
        name: order.customerName!.trim(),
        phone: order.customerPhone?.trim(),
        lastOrderAt: order.createdAt,
      );
      selectedCustomer = CustomerService.instance.resolveFromOrderInfo(info, all);
    }

    remark = order.remark;
    sheetDate = order.createdAt;
    isPaid = order.isPaid;
    isShipped = order.isShipped;
    isDelivered = order.isDelivered;
    trackingNos = List<String>.from(order.trackingNos);
    deliveryPhotoPath = order.deliveryPhotoPath;
    isReturnMode = order.isReturn;
    returnForDate = order.returnForDate;

    rows
      ..clear()
      ..addAll(List.generate(defaultRowCount, (_) => SalesRowData()));

    var i = 0;
    for (final it in order.items) {
      while (i >= rows.length) {
        rows.add(SalesRowData());
      }
      _applyOrderItemToRow(rows[i], it);
      i++;
    }
    while (rows.length < defaultRowCount) {
      rows.add(SalesRowData());
    }

    if (order.id != null) {
      bindActiveOrder(order.id!, order.orderNo);
      activeCreatedByUserId = order.createdByUserId;
      activeCreatedByPhone = order.createdByPhone;
      activeCreatedByName = order.createdByName;
    } else {
      clearActiveOrder();
    }
    notifyListeners();
  }

  void _applyOrderItemToRow(SalesRowData row, OrderItem it) {
    row.productCode = it.productCode;
    final name = it.productName.trim();
    final code = it.productCode.trim();
    row.productName = name.isNotEmpty ? name : code;
    row.unit = it.unit ?? '';
    row.quantityText = _formatNum(it.quantity);
    row.priceText = _formatNum(it.price);
  }

  static String _formatNum(double v) {
    if (v == v.roundToDouble()) return v.toInt().toString();
    return v.toString();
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

  Future<Order?> buildOrder({bool forceNewOrder = false}) async {
    final items = <OrderItem>[];
    for (final r in rows) {
      if (!r.hasContent) continue;
      final q = r.quantity ?? 0;
      final p = r.price ?? 0;
      if (q == 0) continue;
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

    final reuseNo = !forceNewOrder &&
        activeOrderNo != null &&
        activeOrderNo!.trim().isNotEmpty;
    final orderNo = reuseNo
        ? activeOrderNo!.trim()
        : (isReturnMode
            ? 'R${CartProvider.generateOrderNo()}'
            : CartProvider.generateOrderNo());

    final order = Order(
      id: reuseNo ? activeOrderId : null,
      orderNo: orderNo,
      customerName: selectedCustomer?.name,
      customerPhone: selectedCustomer?.phone,
      remark: remark,
      totalAmount: totalAmount,
      totalQuantity: totalQty,
      createdAt: Formatters.combineDateWithNow(sheetDate),
      items: items,
      isPaid: isPaid,
      isShipped: isShipped,
      isDelivered: isDelivered,
      trackingNos: List<String>.from(trackingNos),
      deliveryPhotoPath: deliveryPhotoPath,
      isReturn: isReturnMode,
      returnForDate: isReturnMode ? returnForDate : null,
    );
    await UserPriceMemoryService.instance.saveFromOrder(order);
    return order;
  }
}
