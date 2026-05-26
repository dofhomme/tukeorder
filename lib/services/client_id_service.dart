import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'auth_session_store.dart';

/// 本机唯一用户标识：注册 / 登录时与 `users.client_id` 绑定，
/// 用于团队同步、管理员接口、APK 自更新等场景识别同一台设备。
class ClientIdService {
  ClientIdService._();
  static final ClientIdService instance = ClientIdService._();

  static const _kClientId = 'platform.client_id';

  Future<String> getOrCreate() async {
    final prefs = await SharedPreferences.getInstance();
    var id = prefs.getString(_kClientId)?.trim();
    if (id != null && id.isNotEmpty) return id;

    await AuthSessionStore.instance.restoreToPreferencesIfNeeded();
    id = prefs.getString(_kClientId)?.trim();
    if (id != null && id.isNotEmpty) return id;

    id = const Uuid().v4();
    await prefs.setString(_kClientId, id);
    return id;
  }
}
