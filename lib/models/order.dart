import 'order_item.dart';

/// 订单（单据）
class Order {
  final int? id;
  final String orderNo;
  final String? customerName;
  final String? customerPhone;
  final String? remark;
  final double totalAmount;
  final int totalQuantity;
  final DateTime createdAt;
  final List<OrderItem> items;
  final int? createdByUserId;
  final String? createdByPhone;
  final String? createdByName;
  final bool isPaid;
  final bool isPickedUp;
  final bool isDelivered;
  final String? pickupPhotoPath;
  final String? deliveryPhotoPath;
  final bool isReturn;
  final DateTime? returnForDate;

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
    this.createdByUserId,
    this.createdByPhone,
    this.createdByName,
    this.isPaid = false,
    this.isPickedUp = false,
    this.isDelivered = false,
    this.pickupPhotoPath,
    this.deliveryPhotoPath,
    this.isReturn = false,
    this.returnForDate,
  }) : createdAt = createdAt ?? DateTime.now();

  /// 小票标题：退单 / 销售单
  String get receiptDocTitle => isReturn ? '退  单' : '销售单';

  Map<String, dynamic> toMap() => {
        'id': id,
        'order_no': orderNo,
        'customer_name': customerName,
        'customer_phone': customerPhone,
        'remark': remark,
        'total_amount': totalAmount,
        'total_quantity': totalQuantity,
        'created_at': createdAt.millisecondsSinceEpoch,
        'created_by_user_id': createdByUserId,
        'created_by_phone': createdByPhone,
        'created_by_name': createdByName,
        'is_paid': isPaid ? 1 : 0,
        'is_picked_up': isPickedUp ? 1 : 0,
        'is_delivered': isDelivered ? 1 : 0,
        'pickup_photo_path': pickupPhotoPath,
        'delivery_photo_path': deliveryPhotoPath,
        'is_return': isReturn ? 1 : 0,
        'return_for_date': returnForDate?.millisecondsSinceEpoch,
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
        createdByUserId: map['created_by_user_id'] as int?,
        createdByPhone: map['created_by_phone'] as String?,
        createdByName: map['created_by_name'] as String?,
        isPaid: (map['is_paid'] as int? ?? 0) == 1,
        isPickedUp: (map['is_picked_up'] as int? ?? 0) == 1,
        isDelivered: (map['is_delivered'] as int? ?? 0) == 1,
        pickupPhotoPath: map['pickup_photo_path'] as String?,
        deliveryPhotoPath: map['delivery_photo_path'] as String?,
        isReturn: (map['is_return'] as int? ?? 0) == 1,
        returnForDate: map['return_for_date'] != null
            ? DateTime.fromMillisecondsSinceEpoch(map['return_for_date'] as int)
            : null,
        items: items,
      );

  Order copyWith({
    int? id,
    String? orderNo,
    String? customerName,
    String? customerPhone,
    String? remark,
    double? totalAmount,
    int? totalQuantity,
    DateTime? createdAt,
    List<OrderItem>? items,
    int? createdByUserId,
    String? createdByPhone,
    String? createdByName,
    bool? isPaid,
    bool? isPickedUp,
    bool? isDelivered,
    String? pickupPhotoPath,
    String? deliveryPhotoPath,
    bool? isReturn,
    DateTime? returnForDate,
    bool clearPickupPhoto = false,
    bool clearDeliveryPhoto = false,
  }) =>
      Order(
        id: id ?? this.id,
        orderNo: orderNo ?? this.orderNo,
        customerName: customerName ?? this.customerName,
        customerPhone: customerPhone ?? this.customerPhone,
        remark: remark ?? this.remark,
        totalAmount: totalAmount ?? this.totalAmount,
        totalQuantity: totalQuantity ?? this.totalQuantity,
        createdAt: createdAt ?? this.createdAt,
        items: items ?? this.items,
        createdByUserId: createdByUserId ?? this.createdByUserId,
        createdByPhone: createdByPhone ?? this.createdByPhone,
        createdByName: createdByName ?? this.createdByName,
        isPaid: isPaid ?? this.isPaid,
        isPickedUp: isPickedUp ?? this.isPickedUp,
        isDelivered: isDelivered ?? this.isDelivered,
        pickupPhotoPath:
            clearPickupPhoto ? null : (pickupPhotoPath ?? this.pickupPhotoPath),
        deliveryPhotoPath: clearDeliveryPhoto
            ? null
            : (deliveryPhotoPath ?? this.deliveryPhotoPath),
        isReturn: isReturn ?? this.isReturn,
        returnForDate: returnForDate ?? this.returnForDate,
      );
}
