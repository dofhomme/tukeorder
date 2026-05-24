import '../models/order.dart';
import '../models/product.dart';
import '../models/stock_movement.dart';
import 'database_service.dart';

class StockAdjustResult {
  const StockAdjustResult({
    required this.ok,
    this.product,
    this.message,
  });

  final bool ok;
  final Product? product;
  final String? message;
}

class StockOrderOutResult {
  const StockOrderOutResult({
    this.deducted = 0,
    this.skipped = 0,
    this.warnings = const [],
  });

  final int deducted;
  final int skipped;
  final List<String> warnings;

  bool get hasWarnings => warnings.isNotEmpty;
}

/// 商品库存与出入库
class StockService {
  StockService._();
  static final StockService instance = StockService._();

  Future<StockAdjustResult> stockIn(
    Product product,
    int quantity, {
    String? remark,
  }) async {
    if (quantity <= 0) {
      return const StockAdjustResult(ok: false, message: '数量须大于 0');
    }
    return _apply(product, quantity, StockMovementType.stockIn, remark: remark);
  }

  Future<StockAdjustResult> stockOut(
    Product product,
    int quantity, {
    String? remark,
  }) async {
    if (quantity <= 0) {
      return const StockAdjustResult(ok: false, message: '数量须大于 0');
    }
    final before = product.stock ?? 0;
    if (before < quantity) {
      return StockAdjustResult(
        ok: false,
        message: '库存不足（当前 $before）',
      );
    }
    return _apply(product, -quantity, StockMovementType.stockOut, remark: remark);
  }

  /// 订单保存后按明细扣减库存（高级设置开启时调用）
  Future<StockOrderOutResult> stockOutForOrder(Order order) async {
    final warnings = <String>[];
    var deducted = 0;
    var skipped = 0;

    for (final it in order.items) {
      final qty = it.quantity.round();
      if (qty <= 0) {
        skipped++;
        continue;
      }

      var product = await DatabaseService.instance
          .findProductByCode(it.productCode.trim());
      product ??= await _findByName(it.productName.trim());

      if (product == null) {
        skipped++;
        continue;
      }

      final before = product.stock ?? 0;
      if (before < qty) {
        warnings.add('${product.name} 库存不足（当前 $before，需 $qty）');
        continue;
      }

      final res = await _apply(
        product,
        -qty,
        StockMovementType.orderOut,
        remark: '订单自动出库',
        orderNo: order.orderNo,
      );
      if (res.ok) {
        deducted++;
      } else {
        warnings.add('${product.name}: ${res.message ?? "出库失败"}');
      }
    }

    return StockOrderOutResult(
      deducted: deducted,
      skipped: skipped,
      warnings: warnings,
    );
  }

  Future<List<StockMovement>> recentMovements({int limit = 200}) =>
      DatabaseService.instance.listStockMovements(limit: limit);

  Future<Product?> _findByName(String name) async {
    if (name.isEmpty) return null;
    final list = await DatabaseService.instance.searchProducts(name, limit: 5);
    for (final p in list) {
      if (p.name == name) return p;
    }
    return list.isNotEmpty ? list.first : null;
  }

  Future<StockAdjustResult> _apply(
    Product product,
    int delta,
    StockMovementType type, {
    String? remark,
    String? orderNo,
  }) async {
    if (product.id == null) {
      return const StockAdjustResult(ok: false, message: '商品数据无效');
    }

    final before = product.stock ?? 0;
    final after = before + delta;
    if (after < 0) {
      return StockAdjustResult(ok: false, message: '库存不足（当前 $before）');
    }

    final updated = product.copyWith(stock: after);
    await DatabaseService.instance.updateProduct(updated);

    await DatabaseService.instance.insertStockMovement(
      StockMovement(
        productId: product.id,
        productCode: product.code,
        productName: product.name,
        type: type,
        quantity: delta.abs(),
        stockBefore: before,
        stockAfter: after,
        remark: remark,
        orderNo: orderNo,
        createdAt: DateTime.now(),
      ),
    );

    return StockAdjustResult(ok: true, product: updated);
  }
}
