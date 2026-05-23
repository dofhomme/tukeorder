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
        id: map['id'] as int?,
        name: map['name'] as String,
        sortOrder: map['sort_order'] as int? ?? 0,
        serverId: map['server_id'] as int?,
        updatedAt: DateTime.fromMillisecondsSinceEpoch(
          map['updated_at'] as int? ?? DateTime.now().millisecondsSinceEpoch,
        ),
      );

  factory ProductCategory.fromJson(Map<String, dynamic> json) => ProductCategory(
        serverId: json['id'] is int
            ? json['id'] as int
            : int.tryParse('${json['id']}'),
        name: (json['name'] as String?) ?? '',
        sortOrder: json['sortOrder'] is int
            ? json['sortOrder'] as int
            : int.tryParse('${json['sortOrder']}') ?? 0,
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
