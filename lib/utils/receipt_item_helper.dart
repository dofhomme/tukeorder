import '../models/order_item.dart';

/// 小票行项辅助：产地等展示字段
class ReceiptItemHelper {
  ReceiptItemHelper._();

  /// 产地：优先规格字段，无则空
  static String origin(OrderItem item) {
    final spec = item.spec?.trim();
    if (spec != null && spec.isNotEmpty) return spec;
    return '';
  }

  static String originOrDash(OrderItem item) {
    final o = origin(item);
    return o.isEmpty ? '-' : o;
  }
}
