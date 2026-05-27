import '../utils/json_coercion.dart';

/// 商品（货号即唯一编码）
class Product {
  final int? id;
  final String code; // 货号
  final String name; // 品名
  final String? spec; // 规格/型号
  final String? unit; // 单位（件/盒/kg）
  final double price; // 售价
  final double? cost; // 成本
  final String? category; // 分类
  final int? stock; // 库存（可选，远程下发时携带）
  final String? barcode; // 条码（可选）
  final String? remark; // 备注
  final DateTime updatedAt;

  Product({
    this.id,
    required this.code,
    required this.name,
    this.spec,
    this.unit,
    required this.price,
    this.cost,
    this.category,
    this.stock,
    this.barcode,
    this.remark,
    DateTime? updatedAt,
  }) : updatedAt = updatedAt ?? DateTime.now();

  Map<String, dynamic> toMap() => {
        'id': id,
        'code': code,
        'name': name,
        'spec': spec,
        'unit': unit,
        'price': price,
        'cost': cost,
        'category': category,
        'stock': stock,
        'barcode': barcode,
        'remark': remark,
        'updated_at': updatedAt.millisecondsSinceEpoch,
      };

  factory Product.fromMap(Map<String, dynamic> map) => Product(
        id: JsonCoercion.intOrNull(map['id']),
        code: map['code'] as String,
        name: map['name'] as String,
        spec: map['spec'] as String?,
        unit: map['unit'] as String?,
        price: JsonCoercion.toDouble(map['price']),
        cost: map['cost'] == null
            ? null
            : JsonCoercion.toDouble(map['cost']),
        category: map['category'] as String?,
        stock: JsonCoercion.intOrNull(map['stock']),
        barcode: map['barcode'] as String?,
        remark: map['remark'] as String?,
        updatedAt: DateTime.fromMillisecondsSinceEpoch(
          JsonCoercion.toInt(
            map['updated_at'],
            fallback: DateTime.now().millisecondsSinceEpoch,
          ),
        ),
      );

  /// 从远程接口下发的 JSON 解析（字段名可按接口实际命名调整）
  static DateTime? _parseUpdatedAt(dynamic v) {
    if (v == null) return null;
    if (v is int) return DateTime.fromMillisecondsSinceEpoch(v);
    if (v is num) return DateTime.fromMillisecondsSinceEpoch(v.round());
    final s = v.toString().trim();
    if (s.isEmpty) return null;
    final iso = DateTime.tryParse(s);
    if (iso != null) return iso;
    final n = int.tryParse(s);
    if (n != null) return DateTime.fromMillisecondsSinceEpoch(n);
    return null;
  }

  factory Product.fromJson(Map<String, dynamic> json) => Product(
        code: (json['code'] ?? json['货号'] ?? '').toString(),
        name: (json['name'] ??
                json['品名'] ??
                json['code'] ??
                json['货号'] ??
                '')
            .toString(),
        spec: (json['spec'] ?? json['规格'])?.toString(),
        unit: (json['unit'] ?? json['单位'])?.toString(),
        price: double.tryParse((json['price'] ??
                    json['价格'] ??
                    json['批价'] ??
                    json['批发价'] ??
                    0)
                .toString()) ??
            0,
        category: (json['category'] ?? json['分类'])?.toString(),
        stock: json['stock'] is int
            ? json['stock'] as int
            : json['stock'] is num
                ? (json['stock'] as num).round()
                : int.tryParse((json['stock'] ?? json['库存'] ?? '').toString()),
        barcode: (json['barcode'] ?? json['条码'])?.toString(),
        remark: (json['remark'] ?? json['备注'])?.toString(),
        updatedAt: _parseUpdatedAt(json['updated_at'] ?? json['updatedAt']) ??
            DateTime.now(),
      );

  Product copyWith({
    int? id,
    String? code,
    String? name,
    String? spec,
    String? unit,
    double? price,
    double? cost,
    String? category,
    int? stock,
    String? barcode,
    String? remark,
    DateTime? updatedAt,
  }) =>
      Product(
        id: id ?? this.id,
        code: code ?? this.code,
        name: name ?? this.name,
        spec: spec ?? this.spec,
        unit: unit ?? this.unit,
        price: price ?? this.price,
        cost: cost ?? this.cost,
        category: category ?? this.category,
        stock: stock ?? this.stock,
        barcode: barcode ?? this.barcode,
        remark: remark ?? this.remark,
        updatedAt: updatedAt ?? this.updatedAt,
      );
}
