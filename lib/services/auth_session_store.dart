import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 登录态文件备份：与 SharedPreferences 双写，避免系统更新/重装安装器后 prefs 丢失需重新登录。
class AuthSessionStore {
  AuthSessionStore._();
  static final AuthSessionStore instance = AuthSessionStore._();

  static const _fileName = 'auth_session.v1.json';
  static const _kPhone = 'platform.auth.phone';
  static const _kUserId = 'platform.auth.user_id';
  static const _kIsAdmin = 'platform.auth.is_admin';

  Future<File> _sessionFile() async {
    final dir = await getApplicationSupportDirectory();
    return File(p.join(dir.path, _fileName));
  }

  Future<void> saveSession({
    required String phone,
    int? userId,
    bool isAdmin = false,
  }) async {
    final data = <String, dynamic>{
      'phone': phone,
      'isAdmin': isAdmin,
      'savedAt': DateTime.now().toIso8601String(),
    };
    if (userId != null) data['userId'] = userId;

    try {
      final file = await _sessionFile();
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode(data), flush: true);
    } catch (_) {
      // 文件写入失败不阻断登录
    }
  }

  /// 若 SharedPreferences 中无登录手机号，则从备份文件恢复。
  Future<void> restoreToPreferencesIfNeeded() async {
    final prefs = await SharedPreferences.getInstance();
    final existing = prefs.getString(_kPhone)?.trim();
    if (existing != null && existing.isNotEmpty) return;

    try {
      final file = await _sessionFile();
      if (!await file.exists()) return;
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final map = Map<String, dynamic>.from(decoded);
      final phone = map['phone']?.toString().trim() ?? '';
      if (phone.isEmpty) return;

      await prefs.setString(_kPhone, phone);
      final isAdmin = map['isAdmin'] == true;
      await prefs.setBool(_kIsAdmin, isAdmin);
      final userId = map['userId'];
      if (userId is int) {
        await prefs.setInt(_kUserId, userId);
      } else {
        final parsed = int.tryParse('$userId');
        if (parsed != null) await prefs.setInt(_kUserId, parsed);
      }
    } catch (_) {}
  }

  Future<void> clear() async {
    try {
      final file = await _sessionFile();
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }
}
