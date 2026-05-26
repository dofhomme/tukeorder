import 'dart:async';

import 'package:flutter/foundation.dart';
import '../services/auth_session_store.dart';
import '../services/auth_service.dart';
import '../services/permission_service.dart';
import '../services/team_service.dart';
import '../widgets/cloud_sync_action.dart';
import 'sales_sheet_provider.dart';
/// 全局登录状态：未登录时 App 仅显示登录页，禁止所有业务操作。
class AuthProvider extends ChangeNotifier {
  bool _checked = false;
  bool _loggedIn = false;
  SalesSheetProvider? _salesSheet;

  bool get checked => _checked;
  bool get isLoggedIn => _loggedIn;

  void bindSalesSheet(SalesSheetProvider sheet) => _salesSheet = sheet;

  void _clearSalesSheet() {
    _salesSheet?.clearAll(keepUndo: false);
  }

  Future<void> refresh() async {
    await AuthSessionStore.instance.restoreToPreferencesIfNeeded();
    _loggedIn = await AuthService.instance.isLoggedIn;
    if (_loggedIn) {
      await AuthService.instance.ensureSessionBackedUp();
      await TeamService.instance.restoreCachedProfile();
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
    if (r.ok) {
      _clearSalesSheet();
      _loggedIn = true;
      notifyListeners();
      scheduleCloudSyncAfterLogin();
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
      _loggedIn = true;
      notifyListeners();
      scheduleCloudSyncAfterLogin();
    }
    return r;
  }

  Future<void> logout() async {
    _clearSalesSheet();
    await AuthService.instance.logout();
    PermissionService.clear();
    _loggedIn = false;
    notifyListeners();
  }
}
