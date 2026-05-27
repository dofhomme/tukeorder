import '../models/order.dart';
import '../models/product.dart';
import '../models/stock_movement.dart';
import 'cloud_settings_sync_service.dart';
import 'database_service.dart';
import 'permission_service.dart';
import 'product_catalog_refresh.dart';
import 'stock_movement_sync_service.dart';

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

/// 开单/另存时展示的库存行
class StockOutboundPreviewLine {
  const StockOutboundPreviewLine({
    required this.name,
    required this.code,
    required this.quantity,
    required this.isReturn,
  });

  final String name;
  final String code;
  final int quantity;
  final bool isReturn;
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
///
/// 关键改动：所有库存增减都通过 `DatabaseService.adjustStockAtomic` 在单一事务
/// 内完成（条件 UPDATE + 流水写入），避免并发开单/快速点击导致超卖。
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
    return _apply(product, -quantity, StockMovementType.stockOut, remark: remark);
  }

  /// 手动设置绝对库存（写入出入库流水，与列表/入库数量保持一致）
  Future<StockAdjustResult> setStock(
    Product product,
    int newStock, {
    String? remark,
  }) async {
    if (product.id == null) {
      return const StockAdjustResult(ok: false, message: '商品数据无效');
    }
    if (newStock < 0) {
      return const StockAdjustResult(ok: false, message: '库存不能为负数');
    }
    final current = product.stock ?? 0;
    if (product.stock == null && newStock == 0) {
      return StockAdjustResult(ok: true, product: product);
    }
    final delta = newStock - current;
    if (delta == 0) {
      return StockAdjustResult(ok: true, product: product.copyWith(stock: newStock));
    }
    final type =
        delta > 0 ? StockMovementType.stockIn : StockMovementType.stockOut;
    return _apply(
      product,
      delta,
      type,
      remark: remark ?? '手动调整库存',
    );
  }

  /// 该单号是否已做过「订单自动出库/退单入库」
  Future<bool> hasAutoStockForOrderNo(String orderNo) async {
    final no = orderNo.trim();
    if (no.isEmpty) return false;
    final movements =
        await DatabaseService.instance.listStockMovementsByOrderNo(no);
    return movements.any(
      (m) =>
          m.type == StockMovementType.orderOut ||
          m.type == StockMovementType.orderReturn,
    );
  }

  /// 预览将参与自动库存的商品行（仅统计已启用库存的商品）
  Future<List<StockOutboundPreviewLine>> previewAutoStockLines(
    Order order,
  ) async {
    final lines = <StockOutboundPreviewLine>[];
    for (final it in order.items) {
      final qty = it.quantity.round();
      if (qty == 0) continue;
      var product = await DatabaseService.instance
          .findProductByCode(it.productCode.trim());
      product ??= await _findByName(it.productName.trim());
      if (product == null || product.stock == null) continue;
      lines.add(
        StockOutboundPreviewLine(
          name: product.name,
          code: product.code,
          quantity: qty.abs(),
          isReturn: qty < 0,
        ),
      );
    }
    return lines;
  }

  /// 开单扣减库存、退单增加库存（高级设置开启时，首次打印后调用）。
  ///
  /// [replaceExisting]：覆盖保存同一单号时，先冲销该单号已有自动库存流水再重算。
  Future<StockOrderAdjustResult> applyStockForOrder(
    Order order, {
    bool replaceExisting = false,
  }) async {
    if (replaceExisting && order.orderNo.trim().isNotEmpty) {
      await _revertStockForOrderNo(order.orderNo.trim());
    }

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

      final type = qty > 0
          ? StockMovementType.orderOut
          : StockMovementType.orderReturn;
      final remark = qty > 0
          ? '订单自动出库'
          : (order.isReturn ? '退单自动入库' : '退货自动入库');

      final res = await _apply(
        product,
        -qty, // 卖出为正数量 → 库存 -qty；退货为负数量 → 库存 +qty
        type,
        remark: remark,
        orderNo: order.orderNo,
      );
      if (res.ok) {
        adjusted++;
      } else {
        warnings.add('${product.name}: ${res.message ?? "调整失败"}');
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

  Future<void> _revertStockForOrderNo(String orderNo) async {
    final movements =
        await DatabaseService.instance.listStockMovementsByOrderNo(orderNo);
    for (final m in movements) {
      if (m.productId == null) continue;
      if (m.type != StockMovementType.orderOut &&
          m.type != StockMovementType.orderReturn) {
        continue;
      }
      final delta = m.type == StockMovementType.orderOut
          ? m.quantity
          : -m.quantity;
      await DatabaseService.instance.adjustStockAtomic(
        productId: m.productId!,
        delta: delta,
        type: StockMovementType.stockIn,
        remark: '订单修改冲销',
        orderNo: orderNo,
      );
    }
  }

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
    if (delta == 0) {
      return StockAdjustResult(ok: true, product: product);
    }
    final profile = PermissionService.profile;
    final res = await DatabaseService.instance.adjustStockAtomic(
      productId: product.id!,
      delta: delta,
      type: type,
      remark: remark,
      orderNo: orderNo,
      createdByUserId: profile.userId,
      createdByPhone: profile.phone,
      createdByName:
          profile.displayName.isNotEmpty ? profile.displayName : (profile.phone ?? ''),
    );
    if (!res.ok) {
      return StockAdjustResult(ok: false, message: res.message);
    }
    ProductCatalogRefresh.instance.notifyChanged();
    CloudSettingsSyncService.instance.pushCatalogInBackground();
    // 库存流水也是团队共享数据，写完后异步推送（失败也无所谓，下次
    // pull 时由 dirty 标记兜底重试）
    StockMovementSyncService.instance.pushAsync();
    return StockAdjustResult(
      ok: true,
      product: product.copyWith(stock: res.after),
    );
  }
}
