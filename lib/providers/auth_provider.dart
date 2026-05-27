import 'dart:async';

import 'package:flutter/foundation.dart';
import '../models/team_profile.dart';
import '../services/auth_session_store.dart';
import '../services/auth_service.dart';
import '../services/permission_service.dart';
import '../services/team_service.dart';
import '../services/cloud_sync_coordinator.dart';
import 'sales_sheet_provider.dart';
/// 全局登录状态：未登录时 App 仅显示登录页，禁止所有业务操作。
class AuthProvider extends ChangeNotifier {
  bool _checked = false;
  bool _loggedIn = false;
  String? _logoutNotice;
  SalesSheetProvider? _salesSheet;

  bool get checked => _checked;
  bool get isLoggedIn => _loggedIn;

  /// 被其它设备顶下线后，在登录页展示的提示。
  String? get logoutNotice => _logoutNotice;

  void clearLogoutNotice() => _logoutNotice = null;

  void bindSalesSheet(SalesSheetProvider sheet) => _salesSheet = sheet;

  void _clearSalesSheet() {
    _salesSheet?.clearAll(keepUndo: false);
  }

  /// [awaitCloudSync] 为 true 时等待全量云端拉取（登录/注册）；
  /// 冷启动默认 false，先进入界面再在后台同步，避免启动卡在进度条。
  Future<void> refresh({bool awaitCloudSync = false}) async {
    await AuthSessionStore.instance.restoreToPreferencesIfNeeded();
    _loggedIn = await AuthService.instance.isLoggedIn;
    if (_loggedIn) {
      await AuthService.instance.ensureSessionBackedUp();
      await TeamService.instance.restoreCachedProfile();
      if (awaitCloudSync) {
        await CloudSyncCoordinator.runAndWait();
      } else {
        CloudSyncCoordinator.runInBackground();
      }
      unawaited(TeamService.instance.refreshProfile());
    } else {
      PermissionService.clear();
    }
    _checked = true;
    notifyListeners();
  }

  Future<({bool ok, String? error})> login({
    required String phone,
    required String password,
  }) async {
    final r = await AuthService.instance.login(phone: phone, password: password);
    if (!r.ok) return r;
    _clearSalesSheet();
    final sync = await CloudSyncCoordinator.runAndWait();
    if (PermissionService.profile.role == TeamRole.none) {
      await AuthService.instance.logout();
      PermissionService.clear();
      return (
        ok: false,
        error: sync.error ?? '无法识别账号角色，请检查网络后重试',
      );
    }
    _loggedIn = true;
    notifyListeners();
    if (!sync.ok) {
      return (
        ok: true,
        error: sync.error ?? '云端同步失败，可在「我的」中重试',
      );
    }
    return r;
  }

  Future<({bool ok, String? error})> register({
    required String phone,
    required String password,
  }) async {
    final r =
        await AuthService.instance.register(phone: phone, password: password);
    if (r.ok) {
      _clearSalesSheet();
      final sync = await CloudSyncCoordinator.runAndWait();
      _loggedIn = true;
      notifyListeners();
      if (!sync.ok) {
        return (
          ok: true,
          error: sync.error ?? '云端同步失败，可在「我的」中重试',
        );
      }
    }
    return r;
  }

  Future<void> logout() async {
    _logoutNotice = null;
    _clearSalesSheet();
    await AuthService.instance.logout();
    PermissionService.clear();
    _loggedIn = false;
    notifyListeners();
  }

  /// 其它设备登录导致本机会话失效。
  Future<void> logoutDueToRemoteLogin(String message) async {
    _logoutNotice = message;
    _clearSalesSheet();
    await AuthService.instance.logout();
    PermissionService.clear();
    _loggedIn = false;
    notifyListeners();
  }
}
