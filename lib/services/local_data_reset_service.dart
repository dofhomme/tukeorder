import 'package:flutter/painting.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth_service.dart';
import 'category_service.dart';
import 'database_service.dart';
import 'permission_service.dart';
import 'sync_service.dart';
import 'team_service.dart';

/// 清除本地业务数据后的云端同步结果
class LocalDataResetResult {
  const LocalDataResetResult({
    required this.ok,
    this.error,
    this.syncMessage,
  });

  final bool ok;
  final String? error;
  final String? syncMessage;
}

/// 清除本地缓存/业务数据并恢复默认，再从云端拉取商品等业务数据。
class LocalDataResetService {
  LocalDataResetService._();
  static final LocalDataResetService instance = LocalDataResetService._();

  static const _keepPrefPrefixes = [
    'platform.auth.',
    'platform.client_id',
    'platform.base_url',
    'team.profile.',
    'onboarding.',
    'platform.stall_application',
    'admin.wsy_cookie',
  ];

  /// 清空 SQLite 业务表 + 用户设置类 SharedPreferences（保留登录等）
  Future<void> clearLocalBusinessData() async {
    await DatabaseService.instance.clearAllBusinessData();
    await _clearSettingsPreferences();
    PaintingBinding.instance.imageCache.clear();
  }

  /// 按当前账号角色从云端同步商品、分类、店铺信息
  Future<({bool ok, String? error, String? message})> syncBusinessDataFromCloud() async {
    if (!await AuthService.instance.isLoggedIn) {
      return (ok: false, error: '请先登录账号', message: null);
    }

    final profile = PermissionService.profile;

    if (profile.isMember) {
      final r = await TeamService.instance.syncFromBoss();
      if (!r.ok) return (ok: false, error: r.error, message: null);
      return (
        ok: true,
        error: null,
        message: '已同步老板的商品、分类与店铺信息',
      );
    }

    if (profile.isOwner) {
      final cat = await TeamService.instance.pullCatalogToLocal();
      if (!cat.ok) {
        return (ok: false, error: cat.error ?? '商品同步失败', message: null);
      }
      await CategoryService.instance.pullFromCloud();
      final shop = await TeamService.instance.pullShopToLocal();
      if (!shop.ok) {
        return (ok: false, error: shop.error ?? '店铺信息同步失败', message: null);
      }
      return (
        ok: true,
        error: null,
        message: '已从云端同步 ${cat.count} 个商品及店铺信息',
      );
    }

    final sync = await SyncService.instance.pullProducts();
    if (!sync.success) {
      return (ok: false, error: sync.error ?? '云端下载失败', message: null);
    }
    return (
      ok: true,
      error: null,
      message: sync.saved > 0
          ? '已从云端下载 ${sync.saved} 个商品'
          : '云端暂无商品，请确认档口已审核通过',
    );
  }

  /// 一键：清本地 → 云端同步业务数据
  Future<LocalDataResetResult> resetAndSyncFromCloud() async {
    try {
      await clearLocalBusinessData();
      final sync = await syncBusinessDataFromCloud();
      return LocalDataResetResult(
        ok: sync.ok,
        error: sync.error,
        syncMessage: sync.message,
      );
    } catch (e) {
      return LocalDataResetResult(ok: false, error: e.toString());
    }
  }

  Future<void> _clearSettingsPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    final toRemove = prefs.getKeys().where((k) => !_shouldKeepPref(k)).toList();
    for (final key in toRemove) {
      await prefs.remove(key);
    }
  }

  bool _shouldKeepPref(String key) {
    for (final prefix in _keepPrefPrefixes) {
      if (key.startsWith(prefix)) return true;
    }
    return false;
  }
}
