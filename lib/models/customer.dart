import '../utils/json_coercion.dart';

/// 客户（开单时选择）
class Customer {
  const Customer({
    required this.id,
    required this.name,
    this.phone,
    this.deletedAt,
  });

  final String id;
  final String name;
  final String? phone;
  final DateTime? deletedAt;

  bool get isDeleted => deletedAt != null;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'phone': phone,
        if (deletedAt != null) 'deletedAt': deletedAt!.millisecondsSinceEpoch,
      };

  factory Customer.fromJson(Map<String, dynamic> json) => Customer(
        id: json['id'] as String,
        name: json['name'] as String,
        phone: json['phone'] as String?,
        deletedAt: json['deletedAt'] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(
                JsonCoercion.toInt(json['deletedAt']),
              ),
      );

  Customer copyWith({
    String? id,
    String? name,
    String? phone,
    DateTime? deletedAt,
    bool clearDeletedAt = false,
  }) =>
      Customer(
        id: id ?? this.id,
        name: name ?? this.name,
        phone: phone ?? this.phone,
        deletedAt: clearDeletedAt ? null : (deletedAt ?? this.deletedAt),
      );
}
