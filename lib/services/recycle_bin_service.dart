import 'dart:async';

import '../models/customer.dart';
import '../models/order.dart';
import '../models/product.dart';
import '../models/product_category.dart';
import '../models/return_package.dart';
import 'cloud_settings_sync_service.dart';
import 'customer_service.dart';
import 'data_change_notifier.dart';
import 'data_cleanup_service.dart';
import 'database_service.dart';
import 'permission_service.dart';
import 'return_package_service.dart';
import 'team_service.dart';
import '../utils/trash_key_helper.dart';

enum RecycleEntityType { order, product, category, customer, returnPackage }

class RecycleBinCounts {
  const RecycleBinCounts({
    this.orders = 0,
    this.products = 0,
    this.categories = 0,
    this.customers = 0,
    this.returnPackages = 0,
  });

  final int orders;
  final int products;
  final int categories;
  final int customers;
  final int returnPackages;

  int get total =>
      orders + products + categories + customers + returnPackages;
}

/// 回收站：软删数据的恢复与永久删除
class RecycleBinService {
  RecycleBinService._();
  static final RecycleBinService instance = RecycleBinService._();

  Future<RecycleBinCounts> counts() async {
    final db = DatabaseService.instance;
    final customers = await CustomerService.instance.loadTrash();
    return RecycleBinCounts(
      orders: await db.countTrashedOrders(
        creatorUserId: PermissionService.isTeamMember
            ? PermissionService.profile.userId
            : null,
      ),
      products: PermissionService.canManageProducts
          ? await db.countTrashedProducts()
          : 0,
      categories: PermissionService.canManageProducts
          ? await db.countTrashedCategories()
          : 0,
      customers: PermissionService.canManageCustomers ? customers.length : 0,
      returnPackages: await db.countTrashedReturnPackages(),
    );
  }

  Future<List<Order>> listOrders() => DatabaseService.instance.listTrashedOrders(
        creatorUserId: PermissionService.isTeamMember
            ? PermissionService.profile.userId
            : null,
      );

  Future<List<Product>> listProducts() =>
      DatabaseService.instance.listTrashedProducts();

  Future<List<ProductCategory>> listCategories() =>
      DatabaseService.instance.listTrashedCategories();

  Future<List<Customer>> listCustomers() =>
      CustomerService.instance.loadTrash();

  Future<List<ReturnPackage>> listReturnPackages() =>
      ReturnPackageService.instance.listTrash();

  Future<bool> restoreOrder(Order order) async {
    if (order.id == null) return false;
    if (!PermissionService.canDeleteOrder(
      createdByUserId: order.createdByUserId,
    )) {
      return false;
    }
    await DatabaseService.instance.restoreOrder(order.id!);
    // 关键修复：回收站「永久删除」时已经调过 deleteOrderFromCloud
    // 把云端硬删，恢复后必须重新把订单 upsert 回云端，否则该订单
    // 在其它设备上永远不可见、本设备下次 pull 时也会被覆盖。
    unawaited(() async {
      try {
        final full =
            await DatabaseService.instance.getOrderWithItems(order.id!);
        if (full != null) {
          await TeamService.instance.uploadOrder(full);
        }
      } catch (_) {}
    }());
    DataChangeNotifier.instance.orders.bump();
    return true;
  }

  Future<bool> restoreProduct(Product product) async {
    if (!PermissionService.canManageProducts || product.id == null) {
      return false;
    }
    await DatabaseService.instance.restoreProduct(product.id!);
    // 恢复后立刻把目录重推云端（否则其它设备拉不到这条商品）
    CloudSettingsSyncService.instance.pushCatalogInBackground();
    DataChangeNotifier.instance.products.bump();
    return true;
  }

  Future<bool> restoreCategory(ProductCategory category) async {
    if (!PermissionService.canManageProducts || category.id == null) {
      return false;
    }
    await DatabaseService.instance.restoreCategory(category.id!);
    DataChangeNotifier.instance.products.bump();
    return true;
  }

  Future<bool> restoreCustomer(Customer customer) async {
    if (!PermissionService.canManageCustomers) return false;
    await CustomerService.instance.restore(customer.id);
    DataChangeNotifier.instance.customers.bump();
    return true;
  }

  Future<bool> restoreReturnPackage(ReturnPackage pkg) async {
    if (pkg.id == null) return false;
    final ok = await ReturnPackageService.instance.restore(pkg.id!);
    if (ok) DataChangeNotifier.instance.returnPackages.bump();
    return ok;
  }

  Future<({bool ok, String? cloudError})> purgeOrder(Order order) async {
    if (order.id == null) return (ok: false, cloudError: null);
    if (!PermissionService.canDeleteOrder(
      createdByUserId: order.createdByUserId,
    )) {
      return (ok: false, cloudError: null);
    }
    final orderNo = TrashKeyHelper.display(order.orderNo);
    await DatabaseService.instance.purgeOrder(order.id!);
    final cloud = await TeamService.instance.deleteOrderFromCloud(orderNo);
    DataChangeNotifier.instance.orders.bump();
    return (ok: true, cloudError: cloud.ok ? null : cloud.error);
  }

  Future<bool> purgeProduct(Product product) async {
    if (!PermissionService.canManageProducts || product.id == null) {
      return false;
    }
    await DatabaseService.instance.purgeProduct(product.id!);
    DataChangeNotifier.instance.products.bump();
    return true;
  }

  Future<bool> purgeCategory(ProductCategory category) async {
    if (!PermissionService.canManageProducts || category.id == null) {
      return false;
    }
    await DatabaseService.instance.purgeCategory(category.id!);
    DataChangeNotifier.instance.products.bump();
    return true;
  }

  Future<bool> purgeCustomer(Customer customer) async {
    if (!PermissionService.canManageCustomers) return false;
    await CustomerService.instance.purge(customer.id);
    DataChangeNotifier.instance.customers.bump();
    return true;
  }

  Future<bool> purgeReturnPackage(ReturnPackage pkg) async {
    if (pkg.id == null) return false;
    final ok = await ReturnPackageService.instance.purge(pkg.id!);
    if (ok) DataChangeNotifier.instance.returnPackages.bump();
    return ok;
  }

  Future<void> emptyAll() async {
    final userId = PermissionService.isTeamMember
        ? PermissionService.profile.userId
        : null;
    // 先收集回收站订单号 → 物理删本地 → 异步通知云端硬删。
    // 否则云端会一直保留这些 soft-deleted 行，"清空回收站"不彻底。
    final trashed = await DatabaseService.instance
        .listTrashedOrdersMeta(creatorUserId: userId);
    await DatabaseService.instance.purgeAllTrashedOrders(creatorUserId: userId);
    if (trashed.isNotEmpty) {
      // fire-and-forget：本地已删，云端失败由下次同步兜底（云端仍保留
      // soft-deleted 不会影响本地，最差只是云端冗余）。
      unawaited(
        DataCleanupService.instance
            .deleteOrdersFromCloud(trashed.map((t) => t.orderNo)),
      );
      DataChangeNotifier.instance.orders.bump();
    }
    if (PermissionService.canManageProducts) {
      await DatabaseService.instance.purgeAllTrashedCategories();
      await DatabaseService.instance.purgeAllTrashedProducts();
      // 商品/分类是全量覆盖式同步：本地清空后下次 pushCatalog 即可
      // 让云端对应行消失；这里立即触发一次后台 push 加速生效。
      CloudSettingsSyncService.instance.pushCatalogInBackground();
      DataChangeNotifier.instance.products.bump();
    }
    if (PermissionService.canManageCustomers) {
      await CustomerService.instance.purgeAllTrash();
      DataChangeNotifier.instance.customers.bump();
    }
    await ReturnPackageService.instance.purgeAllTrash();
    DataChangeNotifier.instance.returnPackages.bump();
  }
}
