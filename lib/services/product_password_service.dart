import 'package:shared_preferences/shared_preferences.dart';

/// 价格单查看密码（本地存储）
class ProductPasswordService {
  ProductPasswordService._();
  static final ProductPasswordService instance = ProductPasswordService._();

  static const _kPassword = 'product.price_list_password';

  /// 当前会话是否已通过密码验证
  bool sessionUnlocked = false;

  Future<bool> hasPassword() async {
    final prefs = await SharedPreferences.getInstance();
    final p = prefs.getString(_kPassword);
    return p != null && p.isNotEmpty;
  }

  Future<String?> getPassword() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_kPassword);
  }

  Future<void> setPassword(String password) async {
    final prefs = await SharedPreferences.getInstance();
    final trimmed = password.trim();
    if (trimmed.isEmpty) {
      await prefs.remove(_kPassword);
    } else {
      await prefs.setString(_kPassword, trimmed);
    }
  }

  Future<bool> verify(String input) async {
    final saved = await getPassword();
    if (saved == null || saved.isEmpty) return true;
    return saved == input.trim();
  }

  void unlockSession() => sessionUnlocked = true;

  void lockSession() => sessionUnlocked = false;

  Future<bool> needsUnlock() async {
    if (sessionUnlocked) return false;
    return hasPassword();
  }
}
