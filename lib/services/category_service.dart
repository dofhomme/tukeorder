import 'package:dio/dio.dart';

import '../models/product_category.dart';
import 'auth_service.dart';
import 'client_id_service.dart';
import 'database_service.dart';
import 'permission_service.dart';
import 'platform_api.dart';
import 'platform_config_service.dart';

/// 商品分类：本地 SQLite + 云端同步（老板上传，成员拉取）
class CategoryService {
  CategoryService._();
  static final CategoryService instance = CategoryService._();

  final Dio _dio = PlatformApi.dio();

  Future<String?> _baseUrl() async {
    var base = await PlatformConfigService.instance.getPlatformBaseUrl();
    if (base == null || base.isEmpty) {
      base = PlatformApi.defaultBaseUrl;
    }
    return base;
  }

  Future<List<ProductCategory>> listLocal() =>
      DatabaseService.instance.listCategories();

  Future<List<String>> listNames() async {
    final list = await listLocal();
    return list.map((c) => c.name).toList();
  }

  /// 从商品表补充分类名（兼容旧数据）
  Future<void> ensureImportedFromProducts() async {
    await DatabaseService.instance.importCategoriesFromProducts();
  }

  Future<({bool ok, String? error, ProductCategory? category})> add(
    String name, {
    bool syncCloud = true,
  }) async {
    final n = name.trim();
    if (n.isEmpty) return (ok: false, error: '分类名不能为空', category: null);
    try {
      final cat = await DatabaseService.instance.insertCategory(n);
      if (syncCloud && PermissionService.canManageProducts) {
        await uploadToCloud();
      }
      return (ok: true, error: null, category: cat);
    } catch (e) {
      final msg = e.toString();
      if (msg.contains('UNIQUE')) {
        return (ok: false, error: '分类已存在', category: null);
      }
      return (ok: false, error: msg, category: null);
    }
  }

  Future<({bool ok, String? error})> update(
    ProductCategory cat,
    String newName, {
    bool syncCloud = true,
  }) async {
    final n = newName.trim();
    if (n.isEmpty) return (ok: false, error: '分类名不能为空');
    if (cat.id == null) return (ok: false, error: '无效分类');
    try {
      await DatabaseService.instance.renameCategory(cat.id!, cat.name, n);
      if (syncCloud && PermissionService.canManageProducts) {
        await uploadToCloud();
      }
      return (ok: true, error: null);
    } catch (e) {
      final msg = e.toString();
      if (msg.contains('UNIQUE')) {
        return (ok: false, error: '分类名已存在');
      }
      return (ok: false, error: msg);
    }
  }

  Future<({bool ok, String? error, int productCount})> delete(
    ProductCategory cat, {
    bool syncCloud = true,
  }) async {
    if (cat.id == null) return (ok: false, error: '无效分类', productCount: 0);
    final count =
        await DatabaseService.instance.countProductsInCategory(cat.name);
    await DatabaseService.instance.deleteCategory(cat.id!, cat.name);
    if (syncCloud && PermissionService.canManageProducts) {
      final upload = await uploadToCloud();
      if (!upload.ok) {
        return (ok: true, error: '已移入回收站；云端同步失败：${upload.error}', productCount: count);
      }
    }
    return (ok: true, error: null, productCount: count);
  }

  Future<({bool ok, String? error, int count})> uploadToCloud({
    bool pullAfterUpload = true,
  }) async {
    if (!await AuthService.instance.isLoggedIn) {
      return (ok: false, error: '请先登录', count: 0);
    }
    if (!PermissionService.canManageProducts) {
      return (ok: false, error: '无商品管理权限，无法上传分类', count: 0);
    }
    final categories = await listLocal();
    final base = await _baseUrl();
    final clientId = await ClientIdService.instance.getOrCreate();
    try {
      final resp = await _dio.post<Map<String, dynamic>>(
        '$base/api/v1/team/categories/upload',
        data: {
          'clientId': clientId,
          'categories': categories
              .asMap()
              .entries
              .map((e) => {
                    'name': e.value.name,
                    'sortOrder': e.key,
                  })
              .toList(),
        },
      );
      final parsed = PlatformApi.parse(resp.data);
      final body = PlatformApi.asMap(parsed.data);
      final count = body?['count'] is int
          ? body!['count'] as int
          : int.tryParse('${body?['count']}') ?? categories.length;
      if (parsed.ok) {
        // 上传成功才清 dirty；pull 会保留 dirty=1 的本地行不被覆盖。
        await DatabaseService.instance.markAllCategoriesSynced();
      }
      if (parsed.ok && pullAfterUpload) {
        await pullFromCloud();
      }
      return (ok: parsed.ok, error: parsed.ok ? null : parsed.message, count: count);
    } catch (e) {
      return (ok: false, error: PlatformApi.errorMessage(e), count: 0);
    }
  }

  Future<({bool ok, String? error, int count})> pullFromCloud() async {
    if (!await AuthService.instance.isLoggedIn) {
      return (ok: false, error: '请先登录', count: 0);
    }
    final base = await _baseUrl();
    final clientId = await ClientIdService.instance.getOrCreate();
    try {
      final resp = await _dio.get<Map<String, dynamic>>(
        '$base/api/v1/team/categories',
        queryParameters: {'clientId': clientId},
      );
      final parsed = PlatformApi.parse(resp.data);
      if (!parsed.ok) {
        return (ok: false, error: parsed.message, count: 0);
      }
      final list = PlatformApi.asList(parsed.data)
          .whereType<Map>()
          .map((e) => ProductCategory.fromJson(Map<String, dynamic>.from(e)))
          .where((c) => c.name.isNotEmpty)
          .toList();
      await DatabaseService.instance.replaceCategoriesFromCloud(list);
      return (ok: true, error: null, count: list.length);
    } catch (e) {
      return (ok: false, error: PlatformApi.errorMessage(e), count: 0);
    }
  }
}
