import 'order_item.dart';
import '../utils/json_coercion.dart';
import '../utils/tracking_nos_codec.dart';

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
  final bool isDelivered;
  final List<String> trackingNos;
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
    this.isDelivered = false,
    this.trackingNos = const [],
    this.deliveryPhotoPath,
    this.isReturn = false,
    this.returnForDate,
  }) : createdAt = createdAt ?? DateTime.now();

  String get receiptDocTitle => isReturn ? '退  单' : '销售单';

  String get shipStatusLabel {
    final parts = <String>[];
    if (isPaid) parts.add('已付');
    if (isShipped) parts.add('已发货');
    if (isDelivered) parts.add('已送货');
    if (trackingNos.isNotEmpty) {
      parts.add('单号${trackingNos.length}个');
    }
    if (deliveryPhotoPath != null && deliveryPhotoPath!.isNotEmpty) {
      parts.add('有送货照');
    }
    if (parts.isEmpty) return '未发货';
    return parts.join('·');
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
        'is_shipped': isShipped ? 1 : 0,
        'is_delivered': isDelivered ? 1 : 0,
        'pickup_photo_path': null,
        'ship_mode': null,
        'tracking_no': TrackingNosCodec.legacyFirst(trackingNos),
        'tracking_nos': TrackingNosCodec.toDb(trackingNos),
        'delivery_photo_path': deliveryPhotoPath,
        'is_return': isReturn ? 1 : 0,
        'return_for_date': returnForDate?.millisecondsSinceEpoch,
      };

  factory Order.fromMap(Map<String, dynamic> map,
          {List<OrderItem> items = const []}) =>
      Order(
        id: JsonCoercion.intOrNull(map['id']),
        orderNo: map['order_no'] as String,
        customerName: map['customer_name'] as String?,
        customerPhone: map['customer_phone'] as String?,
        remark: map['remark'] as String?,
        totalAmount: JsonCoercion.toDouble(map['total_amount']),
        totalQuantity: JsonCoercion.toInt(map['total_quantity']),
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          JsonCoercion.toInt(map['created_at']),
        ),
        createdByUserId: JsonCoercion.intOrNull(map['created_by_user_id']),
        createdByPhone: map['created_by_phone'] as String?,
        createdByName: map['created_by_name'] as String?,
        isPaid: JsonCoercion.toInt(map['is_paid']) == 1,
        isShipped: JsonCoercion.toInt(map['is_shipped']) == 1,
        isDelivered: JsonCoercion.toInt(map['is_delivered']) == 1,
        trackingNos: TrackingNosCodec.fromDb(map),
        deliveryPhotoPath: map['delivery_photo_path'] as String?,
        isReturn: JsonCoercion.toInt(map['is_return']) == 1,
        returnForDate: map['return_for_date'] != null
            ? DateTime.fromMillisecondsSinceEpoch(
                JsonCoercion.toInt(map['return_for_date']),
              )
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
    bool? isDelivered,
    List<String>? trackingNos,
    String? deliveryPhotoPath,
    bool? isReturn,
    DateTime? returnForDate,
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
        isDelivered: isDelivered ?? this.isDelivered,
        trackingNos: trackingNos ?? this.trackingNos,
        deliveryPhotoPath: clearDeliveryPhoto
            ? null
            : (deliveryPhotoPath ?? this.deliveryPhotoPath),
        isReturn: isReturn ?? this.isReturn,
        returnForDate: returnForDate ?? this.returnForDate,
      );
}
