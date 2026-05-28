import 'dart:async';

import 'app_prefs_sync_service.dart';
import 'auth_service.dart';
import 'permission_service.dart';
import 'cloud_cache_refresh.dart';
import 'team_service.dart';

/// 店铺资料、打印模版等设置的云端同步（保存后自动上传；登录时由 [TeamService.pullCloudData] 拉取）。
class CloudSettingsSyncService {
  CloudSettingsSyncService._();
  static final CloudSettingsSyncService instance = CloudSettingsSyncService._();

  bool _pushing = false;

  Future<bool> get _canPush async {
    if (!await AuthService.instance.isLoggedIn) return false;
    return PermissionService.profile.isOwner;
  }

  Future<bool> get _canPushCatalog async {
    if (!await AuthService.instance.isLoggedIn) return false;
    return PermissionService.profile.isOwner ||
        PermissionService.canManageProducts;
  }

  /// 上传店铺资料（名称、地址、电话、Logo）。
  Future<({bool ok, String? error})> pushShop() async {
    if (!await _canPush) {
      return (ok: false, error: '仅老板账号可同步店铺到云端');
    }
    return TeamService.instance.uploadShopFromLocal();
  }

  /// 上传打印模版、抬头/底部、收款码、打印选项等。
  Future<({bool ok, String? error})> pushPrintPrefs() async {
    if (!await _canPush) {
      return (ok: false, error: '仅老板账号可同步打印设置到云端');
    }
    return AppPrefsSyncService.instance.pushToCloud();
  }

  /// 店铺 + 打印设置一并上传。
  Future<({bool ok, String? error})> pushAll() async {
    if (!await _canPush) {
      return (ok: false, error: '仅老板账号可同步设置到云端');
    }
    final shop = await pushShop();
    if (!shop.ok) return shop;
    return pushPrintPrefs();
  }

  /// 保存设置后后台上传（防重入）。
  void pushAllInBackground() {
    unawaited(_pushAllGuarded());
  }

  void pushShopInBackground() {
    unawaited(_pushShopGuarded());
  }

  void pushPrintPrefsInBackground() {
    unawaited(_pushPrintPrefsGuarded());
  }

  /// 商品目录上传到云端（保存/改价/删商品后应 await，确保其它端能拉到）。
  Future<({bool ok, String? error})> pushCatalog() async {
    if (!await _canPushCatalog) {
      return (ok: false, error: '当前账号无权同步商品到云端');
    }
    try {
      final r = await TeamService.instance.uploadCatalogFromLocal();
      if (r.ok) {
        CloudCacheRefresh.schedulePull();
      }
      return (ok: r.ok, error: r.error);
    } catch (e) {
      return (ok: false, error: e.toString());
    }
  }

  /// 商品库存变更后后台上传目录到云端
  void pushCatalogInBackground() {
    unawaited(_pushCatalogGuarded());
  }

  Future<void> _pushCatalogGuarded() async {
    if (!await _canPushCatalog) return;
    try {
      await TeamService.instance.uploadCatalogFromLocal();
    } catch (_) {}
  }

  Future<void> _pushAllGuarded() async {
    if (_pushing || !await _canPush) return;
    _pushing = true;
    try {
      await pushAll();
    } finally {
      _pushing = false;
    }
  }

  Future<void> _pushShopGuarded() async {
    if (_pushing || !await _canPush) return;
    _pushing = true;
    try {
      await pushShop();
    } finally {
      _pushing = false;
    }
  }

  Future<void> _pushPrintPrefsGuarded() async {
    if (_pushing || !await _canPush) return;
    _pushing = true;
    try {
      await pushPrintPrefs();
    } finally {
      _pushing = false;
    }
  }
}
