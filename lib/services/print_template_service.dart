import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import '../models/print_template_settings.dart';
import 'cloud_settings_sync_service.dart';
import 'shop_settings_service.dart';

/// 打印模版与小票样式持久化
class PrintTemplateService {
  PrintTemplateService._();
  static final PrintTemplateService instance = PrintTemplateService._();

  static const _kTemplate = 'print.template';
  static const _kPrintTimeMs = 'print.time_ms';
  static const _kHeader = 'print.header';
  static const _kEnlargeHeader = 'print.enlarge_header';
  static const _kFooter = 'print.footer';
  static const _kPrintPaymentQr = 'print.payment_qr';
  static const _kWechatQr = 'print.wechat_qr';
  static const _kAlipayQr = 'print.alipay_qr';
  /// 兼容旧版
  static const _kShowQrLegacy = 'print.show_qr';

  Future<PrintTemplateSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    final shop = await ShopSettingsService.instance.load();
    final timeMs = prefs.getInt(_kPrintTimeMs);
    return PrintTemplateSettings(
      template: PrintTemplateType.fromId(prefs.getString(_kTemplate)),
      printTime: timeMs != null
          ? DateTime.fromMillisecondsSinceEpoch(timeMs)
          : null,
      headerTitle: prefs.getString(_kHeader) ?? shop.name,
      enlargeHeaderFont: prefs.getBool(_kEnlargeHeader) ?? false,
      footerText: prefs.getString(_kFooter) ?? shop.footer,
      printPaymentQr: prefs.getBool(_kPrintPaymentQr) ??
          prefs.getBool(_kShowQrLegacy) ??
          true,
      wechatQrPath: prefs.getString(_kWechatQr),
      alipayQrPath: prefs.getString(_kAlipayQr),
    );
  }

  Future<void> save(PrintTemplateSettings s) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kTemplate, s.template.id);
    if (s.printTime != null) {
      await prefs.setInt(_kPrintTimeMs, s.printTime!.millisecondsSinceEpoch);
    } else {
      await prefs.remove(_kPrintTimeMs);
    }
    await prefs.setString(_kHeader, s.headerTitle);
    await prefs.setBool(_kEnlargeHeader, s.enlargeHeaderFont);
    await prefs.setString(_kFooter, s.footerText);
    await prefs.setBool(_kPrintPaymentQr, s.printPaymentQr);
    if (s.wechatQrPath == null || s.wechatQrPath!.isEmpty) {
      await prefs.remove(_kWechatQr);
    } else {
      await prefs.setString(_kWechatQr, s.wechatQrPath!);
    }
    if (s.alipayQrPath == null || s.alipayQrPath!.isEmpty) {
      await prefs.remove(_kAlipayQr);
    } else {
      await prefs.setString(_kAlipayQr, s.alipayQrPath!);
    }
    CloudSettingsSyncService.instance.pushPrintPrefsInBackground();
  }

  Future<void> resetTimeToNow() async {
    final cur = await load();
    await save(cur.copyWith(printTime: DateTime.now()));
  }

  Future<void> clearCustomTime() async {
    final cur = await load();
    await save(cur.copyWith(clearPrintTime: true));
  }

  /// 首次加载默认抬头
  Future<PrintTemplateSettings> loadWithDefaults() async {
    final s = await load();
    if (s.headerTitle.isEmpty) {
      return s.copyWith(
        headerTitle: AppConfig.defaultShopName,
        footerText: s.footerText.isEmpty ? AppConfig.defaultFooter : s.footerText,
      );
    }
    return s;
  }
}
