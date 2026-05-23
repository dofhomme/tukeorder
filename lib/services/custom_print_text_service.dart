import 'package:shared_preferences/shared_preferences.dart';

/// 自定义打印文本（底部栏「自定义打印」）
class CustomPrintTextService {
  CustomPrintTextService._();
  static final CustomPrintTextService instance = CustomPrintTextService._();

  static const _kText = 'custom_print.text';

  Future<String> load() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_kText) ?? '';
  }

  Future<void> save(String text) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kText, text);
  }
}
