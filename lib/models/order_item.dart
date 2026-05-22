/// 订单项（一行商品）
class OrderItem {
  final int? id;
  final int? orderId;
  final String productCode; // 货号（冗余存储，避免商品被删后丢失）
  final String productName;
  final String? spec;
  final String? unit;
  final double price; // 下单时的单价
  final double quantity; // 数量（支持小数，比如 1.5 kg）
  final double subtotal; // 小计

  OrderItem({
    this.id,
    this.orderId,
    required this.productCode,
    required this.productName,
    this.spec,
    this.unit,
    required this.price,
    required this.quantity,
    double? subtotal,
  }) : subtotal = subtotal ?? price * quantity;

  Map<String, dynamic> toMap() => {
        'id': id,
        'order_id': orderId,
        'product_code': productCode,
        'product_name': productName,
        'spec': spec,
        'unit': unit,
        'price': price,
        'quantity': quantity,
        'subtotal': subtotal,
      };

  factory OrderItem.fromMap(Map<String, dynamic> map) => OrderItem(
        id: map['id'] as int?,
        orderId: map['order_id'] as int?,
        productCode: map['product_code'] as String,
        productName: map['product_name'] as String,
        spec: map['spec'] as String?,
        unit: map['unit'] as String?,
        price: (map['price'] as num).toDouble(),
        quantity: (map['quantity'] as num).toDouble(),
        subtotal: (map['subtotal'] as num).toDouble(),
      );

  OrderItem copyWith({double? quantity}) => OrderItem(
        id: id,
        orderId: orderId,
        productCode: productCode,
        productName: productName,
        spec: spec,
        unit: unit,
        price: price,
        quantity: quantity ?? this.quantity,
      );
}
