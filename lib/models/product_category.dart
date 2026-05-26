import '../utils/json_coercion.dart';

/// 商品自定义分类
class ProductCategory {
  final int? id;
  final String name;
  final int sortOrder;
  final int? serverId;
  final DateTime updatedAt;

  const ProductCategory({
    this.id,
    required this.name,
    this.sortOrder = 0,
    this.serverId,
    required this.updatedAt,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'sort_order': sortOrder,
        'server_id': serverId,
        'updated_at': updatedAt.millisecondsSinceEpoch,
      };

  factory ProductCategory.fromMap(Map<String, dynamic> map) => ProductCategory(
        id: JsonCoercion.intOrNull(map['id']),
        name: map['name'] as String,
        sortOrder: JsonCoercion.toInt(map['sort_order']),
        serverId: JsonCoercion.intOrNull(map['server_id']),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(
          JsonCoercion.toInt(
            map['updated_at'],
            fallback: DateTime.now().millisecondsSinceEpoch,
          ),
        ),
      );

  factory ProductCategory.fromJson(Map<String, dynamic> json) => ProductCategory(
        serverId: JsonCoercion.intOrNull(json['id']),
        name: (json['name'] as String?) ?? '',
        sortOrder: JsonCoercion.toInt(json['sortOrder']),
        updatedAt: DateTime.now(),
      );

  Map<String, dynamic> toJson() => {
        if (serverId != null) 'id': serverId,
        'name': name,
        'sortOrder': sortOrder,
      };

  ProductCategory copyWith({
    int? id,
    String? name,
    int? sortOrder,
    int? serverId,
    DateTime? updatedAt,
  }) =>
      ProductCategory(
        id: id ?? this.id,
        name: name ?? this.name,
        sortOrder: sortOrder ?? this.sortOrder,
        serverId: serverId ?? this.serverId,
        updatedAt: updatedAt ?? this.updatedAt,
      );
}
