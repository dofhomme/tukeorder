import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/platform_helper.dart';

/// 登录态文件备份：与 SharedPreferences 双写。
///
/// - 手机端在「应用支持目录 + 文档目录」各存一份，降低覆盖安装后 prefs 丢失概率。
/// - 电脑端仅存应用支持目录。
class AuthSessionStore {
  AuthSessionStore._();
  static final AuthSessionStore instance = AuthSessionStore._();

  static const _fileName = 'auth_session.v1.json';
  static const _kPhone = 'platform.auth.phone';
  static const _kUserId = 'platform.auth.user_id';
  static const _kIsAdmin = 'platform.auth.is_admin';
  static const _kTeamJson = 'team.profile.json';

  Future<List<File>> _backupFiles() async {
    final files = <File>[];
    final support = await getApplicationSupportDirectory();
    files.add(File(p.join(support.path, _fileName)));
    if (PlatformHelper.isMobile) {
      try {
        final docs = await getApplicationDocumentsDirectory();
        files.add(File(p.join(docs.path, _fileName)));
      } catch (_) {}
    }
    return files;
  }

  Future<void> saveSession({
    required String phone,
    int? userId,
    bool isAdmin = false,
    String? teamProfileJson,
  }) async {
    final data = <String, dynamic>{
      'phone': phone,
      'isAdmin': isAdmin,
      'savedAt': DateTime.now().toIso8601String(),
    };
    if (userId != null) data['userId'] = userId;
    if (teamProfileJson != null && teamProfileJson.isNotEmpty) {
      data['teamProfile'] = teamProfileJson;
    }

    final payload = jsonEncode(data);
    for (final file in await _backupFiles()) {
      try {
        await file.parent.create(recursive: true);
        await file.writeAsString(payload, flush: true);
      } catch (_) {}
    }
  }

  /// 若 SharedPreferences 中无登录手机号，则从备份文件恢复（含团队角色缓存）。
  Future<bool> restoreToPreferencesIfNeeded() async {
    final prefs = await SharedPreferences.getInstance();
    final existing = prefs.getString(_kPhone)?.trim();
    if (existing != null && existing.isNotEmpty) {
      return false;
    }

    Map<String, dynamic>? map;
    for (final file in await _backupFiles()) {
      try {
        if (!await file.exists()) continue;
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is Map) {
          map = Map<String, dynamic>.from(decoded);
          break;
        }
      } catch (_) {}
    }
    if (map == null) return false;

    final phone = map['phone']?.toString().trim() ?? '';
    if (phone.isEmpty) return false;

    await prefs.setString(_kPhone, phone);
    await prefs.setBool(_kIsAdmin, map['isAdmin'] == true);
    final userId = map['userId'];
    if (userId is int) {
      await prefs.setInt(_kUserId, userId);
    } else {
      final parsed = int.tryParse('$userId');
      if (parsed != null) await prefs.setInt(_kUserId, parsed);
    }

    final teamRaw = map['teamProfile']?.toString();
    if (teamRaw != null && teamRaw.isNotEmpty) {
      await prefs.setString(_kTeamJson, teamRaw);
    }
    return true;
  }

  Future<void> clear() async {
    for (final file in await _backupFiles()) {
      try {
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
  }
}
