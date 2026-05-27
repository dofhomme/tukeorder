import 'dart:async';

/// 商品目录（含库存）变更通知，供「我的商品」等页面实时刷新。
class ProductCatalogRefresh {
  ProductCatalogRefresh._();
  static final ProductCatalogRefresh instance = ProductCatalogRefresh._();

  final _controller = StreamController<void>.broadcast();

  Stream<void> get changes => _controller.stream;

  void notifyChanged() {
    if (_controller.isClosed) return;
    _controller.add(null);
  }
}
