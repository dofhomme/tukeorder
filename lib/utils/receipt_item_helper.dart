import '../models/order_item.dart';
import 'formatters.dart';

/// 小票行项辅助：货号、单位等展示字段
class ReceiptItemHelper {
  ReceiptItemHelper._();

  /// 热敏纸表格表头（货号 / 单位 / 数量 / 单价 / 金额）
  static const String tableHeaderLine = '货号    单位  数量  单价  金额';

  static const List<String> tableColumns = [
    '货号',
    '单位',
    '数量',
    '单价',
    '金额',
  ];

  /// 打印列展示用货号（无货号时回退品名）
  static String codeDisplay(OrderItem item) {
    final code = item.productCode.trim();
    if (code.isNotEmpty) return code;
    return item.productName;
  }

  static String unitOrDash(OrderItem item) {
    final u = item.unit?.trim();
    return (u == null || u.isEmpty) ? '-' : u;
  }

  /// 产地：优先规格字段，无则空（旧数据兼容）
  static String origin(OrderItem item) {
    final spec = item.spec?.trim();
    if (spec != null && spec.isNotEmpty) return spec;
    return '';
  }

  static String originOrDash(OrderItem item) {
    final o = origin(item);
    return o.isEmpty ? '-' : o;
  }

  /// 表格行文本：货号 单位 数量 单价 金额
  static String tableRowLine(OrderItem item, {String? nameOverride}) {
    final code = nameOverride ?? codeDisplay(item);
    return '$code  ${unitOrDash(item)}  ${Formatters.qty(item.quantity)}  '
        '${Formatters.money(item.price)}  ${Formatters.money(item.subtotal)}';
  }
}
