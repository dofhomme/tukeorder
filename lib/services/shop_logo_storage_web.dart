import 'dart:convert';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';

/// 店铺 Logo 持久化（Web 预览：SharedPreferences，不依赖 path_provider）
class ShopLogoStorage {
  ShopLogoStorage._();
  static final ShopLogoStorage instance = ShopLogoStorage._();

  static const webPath = 'web://shop_logo.jpg';
  static const _kLogoB64 = 'shop.logo.base64';
  static const _maxUploadBytes = 512 * 1024;

  Future<String?> get persistentPath async => resolvePath(null);

  Future<String?> persistFrom(String sourcePath) async => null;

  Future<String?> persistFromBytes(Uint8List bytes) async {
    if (bytes.isEmpty || bytes.length > _maxUploadBytes) return null;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kLogoB64, base64Encode(bytes));
      return webPath;
    } catch (_) {
      return null;
    }
  }

  Future<void> delete() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kLogoB64);
  }

  Future<String?> toBase64FromPath(String? path) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_kLogoB64);
  }

  Future<String?> saveFromBase64(String base64) async {
    final raw = base64.trim();
    if (raw.isEmpty) return null;
    try {
      final bytes = base64Decode(raw);
      if (bytes.isEmpty || bytes.length > _maxUploadBytes) return null;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kLogoB64, raw);
      return webPath;
    } catch (_) {
      return null;
    }
  }

  Future<String?> resolvePath(String? storedPath) async {
    final prefs = await SharedPreferences.getInstance();
    final b64 = prefs.getString(_kLogoB64);
    if (b64 != null && b64.isNotEmpty) return webPath;
    if (storedPath == webPath) return webPath;
    return null;
  }
}
