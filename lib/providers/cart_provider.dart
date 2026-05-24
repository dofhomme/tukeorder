import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../models/order.dart';
import '../models/order_item.dart';
import '../models/product.dart';
import '../services/user_price_memory_service.dart';

/// 当前开单中的购物车（State）
class CartProvider extends ChangeNotifier {
  final List<OrderItem> _items = [];
  String? customerName;
  String? customerPhone;
  String? remark;

  List<OrderItem> get items => List.unmodifiable(_items);
  int get itemCount => _items.length;

  double get totalAmount =>
      _items.fold(0.0, (sum, it) => sum + it.subtotal);

  int get totalQuantity =>
      _items.fold(0, (sum, it) => sum + it.quantity.ceil());

  bool get isEmpty => _items.isEmpty;

  /// 添加一个商品（同货号则数量累加，单价优先用本用户历史价）
  Future<void> addProduct(Product p, {double quantity = 1}) async {
    p = await UserPriceMemoryService.instance.withUserPrice(p);
    final idx = _items.indexWhere((e) => e.productCode == p.code);
    if (idx >= 0) {
      _items[idx] = _items[idx]
          .copyWith(quantity: _items[idx].quantity + quantity);
    } else {
      _items.add(OrderItem(
        productCode: p.code,
        productName: p.name,
        spec: p.spec,
        unit: p.unit,
        price: p.price,
        quantity: quantity,
      ));
    }
    notifyListeners();
  }

  void updateQuantity(int index, double quantity) {
    if (index < 0 || index >= _items.length) return;
    if (quantity <= 0) {
      _items.removeAt(index);
    } else {
      _items[index] = _items[index].copyWith(quantity: quantity);
    }
    notifyListeners();
  }

  void removeAt(int index) {
    if (index < 0 || index >= _items.length) return;
    _items.removeAt(index);
    notifyListeners();
  }

  void clear() {
    _items.clear();
    customerName = null;
    customerPhone = null;
    remark = null;
    notifyListeners();
  }

  /// 生成订单（仅生成对象，落库由调用方负责）
  Order buildOrder() {
    return Order(
      orderNo: generateOrderNo(),
      customerName: customerName,
      customerPhone: customerPhone,
      remark: remark,
      totalAmount: totalAmount,
      totalQuantity: totalQuantity,
      items: List.of(_items),
    );
  }

  static String generateOrderNo() {
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final prefix =
        '${now.year % 100}${two(now.month)}${two(now.day)}${two(now.hour)}${two(now.minute)}${two(now.second)}';
    final suffix = const Uuid().v4().substring(0, 4).toUpperCase();
    return '$prefix-$suffix';
  }
}
