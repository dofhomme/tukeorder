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
    this.cloudUid,
    required this.productId,
    required this.productCode,
    required this.productName,
    required this.type,
    required this.quantity,
    this.stockBefore,
    this.stockAfter,
    this.remark,
    this.orderNo,
    this.createdByUserId,
    this.createdByPhone,
    this.createdByName,
    required this.createdAt,
    this.cloudDirty = true,
  });

  final int? id;

  /// 云端唯一标识（多设备同步、跨设备识别同一条记录）。
  ///
  /// 由客户端在插入时生成 UUID，与 `team_stock_movements.cloud_uid` 配对。
  final String? cloudUid;

  final int? productId;
  final String productCode;
  final String productName;
  final StockMovementType type;
  final int quantity;
  final int? stockBefore;
  final int? stockAfter;
  final String? remark;
  final String? orderNo;
  final int? createdByUserId;
  final String? createdByPhone;
  final String? createdByName;
  final DateTime createdAt;
  final bool cloudDirty;

  Map<String, dynamic> toMap() => {
        'id': id,
        'cloud_uid': cloudUid,
        'product_id': productId,
        'product_code': productCode,
        'product_name': productName,
        'type': type.id,
        'quantity': quantity,
        'stock_before': stockBefore,
        'stock_after': stockAfter,
        'remark': remark,
        'order_no': orderNo,
        'created_by_user_id': createdByUserId,
        'created_by_phone': createdByPhone,
        'created_by_name': createdByName,
        'created_at': createdAt.millisecondsSinceEpoch,
        'cloud_dirty': cloudDirty ? 1 : 0,
      };

  factory StockMovement.fromMap(Map<String, dynamic> map) {
    final dirtyRaw = map['cloud_dirty'];
    final dirty = dirtyRaw is int
        ? dirtyRaw == 1
        : (dirtyRaw is bool ? dirtyRaw : true);
    final uidRaw = map['cloud_uid'];
    return StockMovement(
      id: map['id'] as int?,
      cloudUid: uidRaw == null
          ? null
          : (uidRaw.toString().trim().isEmpty
              ? null
              : uidRaw.toString().trim()),
      productId: map['product_id'] as int?,
      productCode: map['product_code'] as String,
      productName: map['product_name'] as String,
      type: StockMovementType.fromId(map['type'] as String?),
      quantity: map['quantity'] as int,
      stockBefore: map['stock_before'] as int?,
      stockAfter: map['stock_after'] as int?,
      remark: map['remark'] as String?,
      orderNo: map['order_no'] as String?,
      createdByUserId: map['created_by_user_id'] as int?,
      createdByPhone: map['created_by_phone'] as String?,
      createdByName: map['created_by_name'] as String?,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        map['created_at'] as int,
      ),
      cloudDirty: dirty,
    );
  }
}
