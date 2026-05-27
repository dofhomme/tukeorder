import '../models/customer.dart';
import '../models/order.dart';
import '../models/product.dart';
import '../models/product_category.dart';
import '../models/return_package.dart';
import 'customer_service.dart';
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
    return true;
  }

  Future<bool> restoreProduct(Product product) async {
    if (!PermissionService.canManageProducts || product.id == null) {
      return false;
    }
    await DatabaseService.instance.restoreProduct(product.id!);
    return true;
  }

  Future<bool> restoreCategory(ProductCategory category) async {
    if (!PermissionService.canManageProducts || category.id == null) {
      return false;
    }
    await DatabaseService.instance.restoreCategory(category.id!);
    return true;
  }

  Future<bool> restoreCustomer(Customer customer) async {
    if (!PermissionService.canManageCustomers) return false;
    await CustomerService.instance.restore(customer.id);
    return true;
  }

  Future<bool> restoreReturnPackage(ReturnPackage pkg) async {
    if (pkg.id == null) return false;
    return ReturnPackageService.instance.restore(pkg.id!);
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
    return (ok: true, cloudError: cloud.ok ? null : cloud.error);
  }

  Future<bool> purgeProduct(Product product) async {
    if (!PermissionService.canManageProducts || product.id == null) {
      return false;
    }
    await DatabaseService.instance.purgeProduct(product.id!);
    return true;
  }

  Future<bool> purgeCategory(ProductCategory category) async {
    if (!PermissionService.canManageProducts || category.id == null) {
      return false;
    }
    await DatabaseService.instance.purgeCategory(category.id!);
    return true;
  }

  Future<bool> purgeCustomer(Customer customer) async {
    if (!PermissionService.canManageCustomers) return false;
    await CustomerService.instance.purge(customer.id);
    return true;
  }

  Future<bool> purgeReturnPackage(ReturnPackage pkg) async {
    if (pkg.id == null) return false;
    return ReturnPackageService.instance.purge(pkg.id!);
  }

  Future<void> emptyAll() async {
    final userId = PermissionService.isTeamMember
        ? PermissionService.profile.userId
        : null;
    await DatabaseService.instance.purgeAllTrashedOrders(creatorUserId: userId);
    if (PermissionService.canManageProducts) {
      await DatabaseService.instance.purgeAllTrashedCategories();
      await DatabaseService.instance.purgeAllTrashedProducts();
    }
    if (PermissionService.canManageCustomers) {
      await CustomerService.instance.purgeAllTrash();
    }
    await ReturnPackageService.instance.purgeAllTrash();
  }
}
