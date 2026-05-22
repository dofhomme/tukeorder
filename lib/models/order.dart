import 'order_item.dart';

/// 订单（单据）
class Order {
  final int? id;
  final String orderNo; // 单号
  final String? customerName; // 客户名（可选）
  final String? customerPhone; // 客户电话（可选）
  final String? remark;
  final double totalAmount; // 合计金额
  final int totalQuantity; // 合计数量
  final DateTime createdAt;
  final List<OrderItem> items;

  Order({
    this.id,
    required this.orderNo,
    this.customerName,
    this.customerPhone,
    this.remark,
    required this.totalAmount,
    required this.totalQuantity,
    DateTime? createdAt,
    this.items = const [],
  }) : createdAt = createdAt ?? DateTime.now();

  Map<String, dynamic> toMap() => {
        'id': id,
        'order_no': orderNo,
        'customer_name': customerName,
        'customer_phone': customerPhone,
        'remark': remark,
        'total_amount': totalAmount,
        'total_quantity': totalQuantity,
        'created_at': createdAt.millisecondsSinceEpoch,
      };

  factory Order.fromMap(Map<String, dynamic> map,
          {List<OrderItem> items = const []}) =>
      Order(
        id: map['id'] as int?,
        orderNo: map['order_no'] as String,
        customerName: map['customer_name'] as String?,
        customerPhone: map['customer_phone'] as String?,
        remark: map['remark'] as String?,
        totalAmount: (map['total_amount'] as num).toDouble(),
        totalQuantity: map['total_quantity'] as int,
        createdAt:
            DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int),
        items: items,
      );
}
