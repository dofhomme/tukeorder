import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';

/// 店铺信息（打印小票时使用）
class ShopSettings {
  final String name;
  final String? address;
  final String? phone;
  final String footer;
  /// Logo 图片本地路径（用户从相册选的图）
  final String? logoPath;

  const ShopSettings({
    required this.name,
    this.address,
    this.phone,
    required this.footer,
    this.logoPath,
  });

  ShopSettings copyWith({
    String? name,
    String? address,
    String? phone,
    String? footer,
    String? logoPath,
    bool clearLogo = false,
  }) =>
      ShopSettings(
        name: name ?? this.name,
        address: address ?? this.address,
        phone: phone ?? this.phone,
        footer: footer ?? this.footer,
        logoPath: clearLogo ? null : (logoPath ?? this.logoPath),
      );
}

/// 店铺设置持久化服务
class ShopSettingsService {
  ShopSettingsService._();
  static final ShopSettingsService instance = ShopSettingsService._();

  static const _kName = 'shop.name';
  static const _kAddress = 'shop.address';
  static const _kPhone = 'shop.phone';
  static const _kFooter = 'shop.footer';
  static const _kLogo = 'shop.logo';

  Future<ShopSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    return ShopSettings(
      name: prefs.getString(_kName) ?? AppConfig.defaultShopName,
      address: prefs.getString(_kAddress),
      phone: prefs.getString(_kPhone),
      footer: prefs.getString(_kFooter) ?? AppConfig.defaultFooter,
      logoPath: prefs.getString(_kLogo),
    );
  }

  Future<void> save(ShopSettings s) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kName, s.name);
    if (s.address == null || s.address!.isEmpty) {
      await prefs.remove(_kAddress);
    } else {
      await prefs.setString(_kAddress, s.address!);
    }
    if (s.phone == null || s.phone!.isEmpty) {
      await prefs.remove(_kPhone);
    } else {
      await prefs.setString(_kPhone, s.phone!);
    }
    await prefs.setString(_kFooter, s.footer);
    if (s.logoPath == null || s.logoPath!.isEmpty) {
      await prefs.remove(_kLogo);
    } else {
      await prefs.setString(_kLogo, s.logoPath!);
    }
  }
}
