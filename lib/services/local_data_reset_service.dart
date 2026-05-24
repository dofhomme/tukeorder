import 'package:flutter/painting.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth_service.dart';
import 'database_service.dart';
import 'permission_service.dart';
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

  /// 重置时保留的 SharedPreferences key 前缀：
  /// 登录态、平台配置、团队 profile、引导提示、店铺信息等不应被清除，
  /// 否则下次启动需要重新登录、重新设置店铺。
  static const _keepPrefPrefixes = [
    'platform.auth.',
    'platform.client_id',
    'platform.base_url',
    'team.profile.',
    'onboarding.',
    'shop.',
  ];

  /// 清空 SQLite 业务表 + 用户设置类 SharedPreferences（保留登录等）
  Future<void> clearLocalBusinessData() async {
    await DatabaseService.instance.clearAllBusinessData();
    await _clearSettingsPreferences();
    PaintingBinding.instance.imageCache.clear();
  }

  /// 按当前账号角色从云端同步商品、分类、店铺、订单
  Future<({bool ok, String? error, String? message})>
      syncBusinessDataFromCloud() async {
    if (!await AuthService.instance.isLoggedIn) {
      return (ok: false, error: '请先登录账号', message: null);
    }

    final profile = PermissionService.profile;
    if (!profile.isMember && !profile.isOwner) {
      // 既不是老板也不是成员（如未识别角色）：不再退化到旧档口下载流程，
      // 提示用户检查登录与团队归属。
      return (
        ok: false,
        error: '当前账号未识别团队角色，请稍后重试或联系店主邀请加入团队',
        message: null,
      );
    }

    final r = await TeamService.instance.pullAllFromCloud();
    if (!r.ok) return (ok: false, error: r.error, message: null);
    return (ok: true, error: null, message: r.summary);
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
    final toRemove =
        prefs.getKeys().where((k) => !_shouldKeepPref(k)).toList();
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
