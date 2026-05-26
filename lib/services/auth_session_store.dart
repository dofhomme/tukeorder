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
  static const _kClientId = 'platform.client_id';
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
    String? clientId,
  }) async {
    final data = <String, dynamic>{
      'phone': phone,
      'isAdmin': isAdmin,
      'savedAt': DateTime.now().toIso8601String(),
    };
    if (userId != null) data['userId'] = userId;
    if (clientId != null && clientId.isNotEmpty) {
      data['clientId'] = clientId;
    }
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

  Future<Map<String, dynamic>?> _readBackupMap() async {
    for (final file in await _backupFiles()) {
      try {
        if (!await file.exists()) continue;
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is Map) {
          return Map<String, dynamic>.from(decoded);
        }
      } catch (_) {}
    }
    return null;
  }

  /// 从备份文件补全 SharedPreferences 中缺失的登录态（含 clientId）。
  Future<bool> restoreToPreferencesIfNeeded() async {
    final prefs = await SharedPreferences.getInstance();
    final map = await _readBackupMap();
    if (map == null) return false;

    var changed = false;

    final existingPhone = prefs.getString(_kPhone)?.trim() ?? '';
    if (existingPhone.isEmpty) {
      final phone = map['phone']?.toString().trim() ?? '';
      if (phone.isNotEmpty) {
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
        changed = true;
      }
    }

    final existingClientId = prefs.getString(_kClientId)?.trim() ?? '';
    if (existingClientId.isEmpty) {
      final clientId = map['clientId']?.toString().trim() ?? '';
      if (clientId.isNotEmpty) {
        await prefs.setString(_kClientId, clientId);
        changed = true;
      }
    }

    return changed;
  }

  Future<void> clear() async {
    for (final file in await _backupFiles()) {
      try {
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
  }
}
