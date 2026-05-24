import 'package:shared_preferences/shared_preferences.dart';

/// 首页销售表格列标题（用户可自定义显示文字）
class SalesSheetColumnLabels {
  const SalesSheetColumnLabels({
    this.productName = '商品名',
    this.unit = '单位',
    this.quantity = '数量',
    this.price = '单价',
    this.total = '总价',
  });

  final String productName;
  final String unit;
  final String quantity;
  final String price;
  final String total;

  static const defaults = SalesSheetColumnLabels();

  SalesSheetColumnLabels copyWith({
    String? productName,
    String? unit,
    String? quantity,
    String? price,
    String? total,
  }) =>
      SalesSheetColumnLabels(
        productName: productName ?? this.productName,
        unit: unit ?? this.unit,
        quantity: quantity ?? this.quantity,
        price: price ?? this.price,
        total: total ?? this.total,
      );
}

class SalesSheetColumnService {
  SalesSheetColumnService._();
  static final SalesSheetColumnService instance = SalesSheetColumnService._();

  static const _kProductName = 'sheet.column.product_name';
  static const _kUnit = 'sheet.column.unit';
  static const _kQuantity = 'sheet.column.quantity';
  static const _kPrice = 'sheet.column.price';
  static const _kTotal = 'sheet.column.total';

  Future<SalesSheetColumnLabels> load() async {
    final prefs = await SharedPreferences.getInstance();
    return SalesSheetColumnLabels(
      productName:
          prefs.getString(_kProductName) ?? SalesSheetColumnLabels.defaults.productName,
      unit: prefs.getString(_kUnit) ?? SalesSheetColumnLabels.defaults.unit,
      quantity:
          prefs.getString(_kQuantity) ?? SalesSheetColumnLabels.defaults.quantity,
      price: prefs.getString(_kPrice) ?? SalesSheetColumnLabels.defaults.price,
      total: prefs.getString(_kTotal) ?? SalesSheetColumnLabels.defaults.total,
    );
  }

  Future<void> save(SalesSheetColumnLabels labels) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kProductName,
      labels.productName.trim().isEmpty
          ? SalesSheetColumnLabels.defaults.productName
          : labels.productName.trim(),
    );
    await prefs.setString(
      _kUnit,
      labels.unit.trim().isEmpty
          ? SalesSheetColumnLabels.defaults.unit
          : labels.unit.trim(),
    );
    await prefs.setString(
      _kQuantity,
      labels.quantity.trim().isEmpty
          ? SalesSheetColumnLabels.defaults.quantity
          : labels.quantity.trim(),
    );
    await prefs.setString(
      _kPrice,
      labels.price.trim().isEmpty
          ? SalesSheetColumnLabels.defaults.price
          : labels.price.trim(),
    );
    await prefs.setString(
      _kTotal,
      labels.total.trim().isEmpty
          ? SalesSheetColumnLabels.defaults.total
          : labels.total.trim(),
    );
  }
}
