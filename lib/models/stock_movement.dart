/// 出入库类型
enum StockMovementType {
  stockIn('in', '入库'),
  stockOut('out', '出库'),
  orderOut('order_out', '销售出库'),
  orderReturn('order_return', '退单入库');

  const StockMovementType(this.id, this.label);
  final String id;
  final String label;

  static StockMovementType fromId(String? id) {
    return StockMovementType.values.firstWhere(
      (e) => e.id == id,
      orElse: () => StockMovementType.stockIn,
    );
  }
}

/// 出入库记录
class StockMovement {
  const StockMovement({
    this.id,
    required this.productId,
    required this.productCode,
    required this.productName,
    required this.type,
    required this.quantity,
    this.stockBefore,
    this.stockAfter,
    this.remark,
    this.orderNo,
    required this.createdAt,
  });

  final int? id;
  final int? productId;
  final String productCode;
  final String productName;
  final StockMovementType type;
  final int quantity;
  final int? stockBefore;
  final int? stockAfter;
  final String? remark;
  final String? orderNo;
  final DateTime createdAt;

  Map<String, dynamic> toMap() => {
        'id': id,
        'product_id': productId,
        'product_code': productCode,
        'product_name': productName,
        'type': type.id,
        'quantity': quantity,
        'stock_before': stockBefore,
        'stock_after': stockAfter,
        'remark': remark,
        'order_no': orderNo,
        'created_at': createdAt.millisecondsSinceEpoch,
      };

  factory StockMovement.fromMap(Map<String, dynamic> map) => StockMovement(
        id: map['id'] as int?,
        productId: map['product_id'] as int?,
        productCode: map['product_code'] as String,
        productName: map['product_name'] as String,
        type: StockMovementType.fromId(map['type'] as String?),
        quantity: map['quantity'] as int,
        stockBefore: map['stock_before'] as int?,
        stockAfter: map['stock_after'] as int?,
        remark: map['remark'] as String?,
        orderNo: map['order_no'] as String?,
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          map['created_at'] as int,
        ),
      );
}
