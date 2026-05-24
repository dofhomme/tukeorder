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

class StockOrderAdjustResult {
  const StockOrderAdjustResult({
    this.adjusted = 0,
    this.skipped = 0,
    this.warnings = const [],
  });

  final int adjusted;
  final int skipped;
  final List<String> warnings;

  bool get hasWarnings => warnings.isNotEmpty;
}

/// 兼容旧调用
typedef StockOrderOutResult = StockOrderAdjustResult;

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

  /// 开单扣减库存、退单增加库存（高级设置开启时调用）
  Future<StockOrderAdjustResult> applyStockForOrder(Order order) async {
    final warnings = <String>[];
    var adjusted = 0;
    var skipped = 0;

    for (final it in order.items) {
      final qty = it.quantity.round();
      if (qty == 0) {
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

      if (product.stock == null) {
        skipped++;
        continue;
      }

      if (qty > 0) {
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
          adjusted++;
          product = res.product ?? product;
        } else {
          warnings.add('${product.name}: ${res.message ?? "出库失败"}');
        }
      } else {
        final inQty = qty.abs();
        final res = await _apply(
          product,
          inQty,
          StockMovementType.orderReturn,
          remark: order.isReturn ? '退单自动入库' : '退货自动入库',
          orderNo: order.orderNo,
        );
        if (res.ok) {
          adjusted++;
        } else {
          warnings.add('${product.name}: ${res.message ?? "入库失败"}');
        }
      }
    }

    return StockOrderAdjustResult(
      adjusted: adjusted,
      skipped: skipped,
      warnings: warnings,
    );
  }

  /// 兼容旧方法名
  Future<StockOrderAdjustResult> stockOutForOrder(Order order) =>
      applyStockForOrder(order);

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
