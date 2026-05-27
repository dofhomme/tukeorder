import 'dart:convert';

/// 退包登记中的一条「货号 + 件数」明细。
class ReturnPackageItem {
  ReturnPackageItem({
    required this.productCode,
    required this.quantity,
    this.productName,
  });

  /// 货号
  final String productCode;

  /// 件数（>0 整数；不限制单位，统一用整数件）
  final int quantity;

  /// 商品名（可选；用于列表展示，便于查找）
  final String? productName;

  Map<String, dynamic> toJson() => {
        'code': productCode,
        'qty': quantity,
        if (productName != null && productName!.isNotEmpty) 'name': productName,
      };

  static ReturnPackageItem fromJson(Map<String, dynamic> json) {
    final code = (json['code'] ?? json['product_code'] ?? '').toString().trim();
    final qty = json['qty'] ?? json['quantity'] ?? 0;
    final name = json['name'] ?? json['product_name'];
    int parsedQty;
    if (qty is int) {
      parsedQty = qty;
    } else if (qty is num) {
      parsedQty = qty.toInt();
    } else {
      parsedQty = int.tryParse(qty.toString()) ?? 0;
    }
    return ReturnPackageItem(
      productCode: code,
      quantity: parsedQty,
      productName: name?.toString(),
    );
  }

  ReturnPackageItem copyWith({
    String? productCode,
    int? quantity,
    String? productName,
  }) =>
      ReturnPackageItem(
        productCode: productCode ?? this.productCode,
        quantity: quantity ?? this.quantity,
        productName: productName ?? this.productName,
      );
}

/// 退包登记记录：代理代发的商品退回到本档口后做包裹登记，跟踪处理进度。
class ReturnPackage {
  ReturnPackage({
    this.id,
    this.cloudUid,
    required this.trackingNo,
    this.carrier,
    this.packageCount = 1,
    this.items = const [],
    this.remark,
    this.isHandled = false,
    this.handledAt,
    this.createdByUserId,
    this.createdByPhone,
    this.createdByName,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    this.cloudDirty = true,
  });

  final int? id;

  /// 云端唯一标识（多设备同步、跨设备识别同一条记录）。
  ///
  /// 由客户端在 create 时生成 UUID，写入云端后云端以
  /// `(owner_user_id, cloud_uid)` 唯一键 upsert；
  /// 客户端 pull 时按此 UID 匹配本地记录。
  final String? cloudUid;

  /// 快递单号（必填）
  final String trackingNo;

  /// 快递类型（顺丰 / 中通 / 圆通 / 韵达 / 极兔 / 京东 / 邮政 / 其它）
  final String? carrier;

  /// 包裹数（默认 1）
  final int packageCount;

  /// 货号 + 件数 明细
  final List<ReturnPackageItem> items;

  /// 处理备注
  final String? remark;

  /// 是否已处理。一旦置 true 后所有业务字段只读，不能再改回。
  final bool isHandled;

  /// 处理时间
  final DateTime? handledAt;

  /// 创建人（团队成员场景下用于展示）
  final int? createdByUserId;
  final String? createdByPhone;
  final String? createdByName;

  final DateTime createdAt;
  final DateTime updatedAt;

  /// 软删除时间（回收站）
  final DateTime? deletedAt;

  /// 本地是否有「未推送到云端」的修改。
  ///
  /// 所有写操作（新建/编辑/标记已处理/软删/恢复）都会置为 true；
  /// `ReturnPackageSyncService.pushOne` 推送成功后置回 false。
  /// `purge` 直接物理删除本地行，无需 dirty。
  final bool cloudDirty;

  bool get isInTrash => deletedAt != null;

  int get totalQuantity =>
      items.fold<int>(0, (sum, e) => sum + (e.quantity.isFinite ? e.quantity : 0));

  ReturnPackage copyWith({
    int? id,
    String? cloudUid,
    String? trackingNo,
    String? carrier,
    int? packageCount,
    List<ReturnPackageItem>? items,
    String? remark,
    bool? isHandled,
    DateTime? handledAt,
    int? createdByUserId,
    String? createdByPhone,
    String? createdByName,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? deletedAt,
    bool? cloudDirty,
    bool clearHandledAt = false,
    bool clearDeletedAt = false,
  }) =>
      ReturnPackage(
        id: id ?? this.id,
        cloudUid: cloudUid ?? this.cloudUid,
        trackingNo: trackingNo ?? this.trackingNo,
        carrier: carrier ?? this.carrier,
        packageCount: packageCount ?? this.packageCount,
        items: items ?? this.items,
        remark: remark ?? this.remark,
        isHandled: isHandled ?? this.isHandled,
        handledAt: clearHandledAt ? null : (handledAt ?? this.handledAt),
        createdByUserId: createdByUserId ?? this.createdByUserId,
        createdByPhone: createdByPhone ?? this.createdByPhone,
        createdByName: createdByName ?? this.createdByName,
        createdAt: createdAt ?? this.createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        deletedAt: clearDeletedAt ? null : (deletedAt ?? this.deletedAt),
        cloudDirty: cloudDirty ?? this.cloudDirty,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'cloud_uid': cloudUid,
        'tracking_no': trackingNo.trim(),
        'carrier': carrier?.trim(),
        'package_count': packageCount,
        'items_json': jsonEncode(items.map((e) => e.toJson()).toList()),
        'remark': remark,
        'is_handled': isHandled ? 1 : 0,
        'handled_at': handledAt?.millisecondsSinceEpoch,
        'created_by_user_id': createdByUserId,
        'created_by_phone': createdByPhone,
        'created_by_name': createdByName,
        'created_at': createdAt.millisecondsSinceEpoch,
        'updated_at': updatedAt.millisecondsSinceEpoch,
        'deleted_at': deletedAt?.millisecondsSinceEpoch,
        'cloud_dirty': cloudDirty ? 1 : 0,
      };

  static ReturnPackage fromMap(Map<String, Object?> map) {
    final rawItems = (map['items_json'] as String?)?.trim() ?? '';
    List<ReturnPackageItem> parsedItems = const [];
    if (rawItems.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawItems);
        if (decoded is List) {
          parsedItems = decoded
              .whereType<Map>()
              .map((e) =>
                  ReturnPackageItem.fromJson(Map<String, dynamic>.from(e)))
              .where((e) => e.productCode.isNotEmpty)
              .toList();
        }
      } catch (_) {
        parsedItems = const [];
      }
    }
    final handledRaw = map['is_handled'];
    final handledBool =
        handledRaw is int ? handledRaw == 1 : handledRaw == true;
    final dirtyRaw = map['cloud_dirty'];
    final dirtyBool = dirtyRaw is int
        ? dirtyRaw == 1
        : (dirtyRaw is bool ? dirtyRaw : true);
    final cloudUidRaw = map['cloud_uid'];
    return ReturnPackage(
      id: map['id'] as int?,
      cloudUid: cloudUidRaw == null
          ? null
          : (cloudUidRaw.toString().trim().isEmpty
              ? null
              : cloudUidRaw.toString().trim()),
      trackingNo: (map['tracking_no'] ?? '').toString(),
      carrier: map['carrier'] as String?,
      packageCount:
          map['package_count'] is int ? map['package_count'] as int : 1,
      items: parsedItems,
      remark: map['remark'] as String?,
      isHandled: handledBool,
      handledAt: _toDateTime(map['handled_at']),
      createdByUserId: map['created_by_user_id'] as int?,
      createdByPhone: map['created_by_phone'] as String?,
      createdByName: map['created_by_name'] as String?,
      createdAt: _toDateTime(map['created_at']) ?? DateTime.now(),
      updatedAt: _toDateTime(map['updated_at']) ?? DateTime.now(),
      deletedAt: _toDateTime(map['deleted_at']),
      cloudDirty: dirtyBool,
    );
  }

  static DateTime? _toDateTime(Object? raw) {
    if (raw == null) return null;
    if (raw is int) return DateTime.fromMillisecondsSinceEpoch(raw);
    final s = raw.toString().trim();
    if (s.isEmpty) return null;
    final n = int.tryParse(s);
    if (n != null) return DateTime.fromMillisecondsSinceEpoch(n);
    return DateTime.tryParse(s);
  }
}

/// 列表筛选状态
enum ReturnPackageFilter { all, pending, handled }
