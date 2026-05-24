import 'order_item.dart';
import 'ship_mode.dart';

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
  final bool isShipped;
  final ShipMode? shipMode;
  final String? trackingNo;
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
    this.isShipped = false,
    this.shipMode,
    this.trackingNo,
    this.deliveryPhotoPath,
    this.isReturn = false,
    this.returnForDate,
  }) : createdAt = createdAt ?? DateTime.now();

  /// 小票标题：退单 / 销售单
  String get receiptDocTitle => isReturn ? '退  单' : '销售单';

  String get shipStatusLabel {
    if (!isShipped) return '未发货';
    final mode = shipMode?.label ?? '';
    if (trackingNo != null && trackingNo!.isNotEmpty) {
      return mode.isEmpty ? '已发货·单号$trackingNo' : '$mode·$trackingNo';
    }
    if (deliveryPhotoPath != null && deliveryPhotoPath!.isNotEmpty) {
      return mode.isEmpty ? '已发货·有送货照' : '$mode·有送货照';
    }
    return mode.isEmpty ? '已发货' : '已发货·$mode';
  }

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
        'is_picked_up': 0,
        'is_delivered': isShipped ? 1 : 0,
        'pickup_photo_path': null,
        'ship_mode': shipMode?.dbValue,
        'tracking_no': trackingNo,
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
        isShipped: (map['is_delivered'] as int? ?? 0) == 1,
        shipMode: ShipMode.fromDb(map['ship_mode'] as String?),
        trackingNo: map['tracking_no'] as String?,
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
    bool? isShipped,
    ShipMode? shipMode,
    String? trackingNo,
    String? deliveryPhotoPath,
    bool? isReturn,
    DateTime? returnForDate,
    bool clearShipMode = false,
    bool clearTrackingNo = false,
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
        isShipped: isShipped ?? this.isShipped,
        shipMode: clearShipMode ? null : (shipMode ?? this.shipMode),
        trackingNo:
            clearTrackingNo ? null : (trackingNo ?? this.trackingNo),
        deliveryPhotoPath: clearDeliveryPhoto
            ? null
            : (deliveryPhotoPath ?? this.deliveryPhotoPath),
        isReturn: isReturn ?? this.isReturn,
        returnForDate: returnForDate ?? this.returnForDate,
      );
}
