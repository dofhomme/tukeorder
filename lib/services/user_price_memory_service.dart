import '../models/order.dart';
import '../models/order_item.dart';
import '../models/product.dart';
import 'auth_service.dart';
import 'client_id_service.dart';
import 'database_service.dart';
import 'user_price_sync_service.dart';

/// 每位开单用户记住自己对各货号使用过的单价，下次开单自动带出。
class UserPriceMemoryService {
  UserPriceMemoryService._();
  static final UserPriceMemoryService instance = UserPriceMemoryService._();

  Future<String> currentUserKey() async {
    final userId = await AuthService.instance.userId;
    if (userId != null) return 'uid:$userId';
    final phone = await AuthService.instance.loggedInPhone;
    if (phone != null && phone.isNotEmpty) return 'phone:$phone';
    final clientId = await ClientIdService.instance.getOrCreate();
    return 'client:$clientId';
  }

  Future<double?> priceForCode(String productCode) async {
    final code = productCode.trim();
    if (code.isEmpty) return null;
    final key = await currentUserKey();
    return DatabaseService.instance.getUserProductPrice(key, code);
  }

  Future<void> savePrice(String productCode, double price) async {
    final code = productCode.trim();
    if (code.isEmpty || price < 0) return;
    final key = await currentUserKey();
    await DatabaseService.instance.setUserProductPrice(
      userKey: key,
      productCode: code,
      price: price,
    );
    // 已登录用户的 uid:* key 才上云；client:* 不传
    if (key.startsWith('uid:')) {
      UserPriceSyncService.instance.pushAsync();
    }
  }

  Future<void> saveFromOrderItems(List<OrderItem> items) async {
    if (items.isEmpty) return;
    final key = await currentUserKey();
    await DatabaseService.instance.setUserProductPricesBatch(
      userKey: key,
      items: items
          .map((it) => (
                code: it.productCode.trim(),
                price: it.price,
              ))
          .where((e) => e.code.isNotEmpty && e.price >= 0)
          .toList(),
    );
    if (key.startsWith('uid:')) {
      UserPriceSyncService.instance.pushAsync();
    }
  }

  Future<void> saveFromOrder(Order order) =>
      saveFromOrderItems(order.items);

  /// 若该用户曾对该货号开过价，则覆盖商品库默认价。
  Future<Product> withUserPrice(Product product) async {
    final custom = await priceForCode(product.code);
    if (custom == null) return product;
    return product.copyWith(price: custom);
  }
}
