import 'package:shared_preferences/shared_preferences.dart';

import '../models/advanced_settings.dart';
import 'cloud_settings_sync_service.dart';

class AdvancedSettingsService {
  AdvancedSettingsService._();
  static final AdvancedSettingsService instance = AdvancedSettingsService._();

  static const _kShowCost = 'adv.show_cost';
  static const _kAutoStockOut = 'adv.auto_stock_out';
  static const _kPrintTime = 'adv.print_time';
  static const _kPrintBarcode = 'adv.print_barcode';
  static const _kSuggestions = 'adv.suggestions';
  static const _kCurrency = 'adv.currency';

  AdvancedSettings _cached = AdvancedSettings.defaults;

  AdvancedSettings get current => _cached;

  Future<AdvancedSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    _cached = AdvancedSettings(
      showCostOnInput: prefs.getBool(_kShowCost) ?? false,
      autoStockOutOnSave: prefs.getBool(_kAutoStockOut) ?? true,
      printTime: prefs.getBool(_kPrintTime) ?? true,
      printBarcode: prefs.getBool(_kPrintBarcode) ?? true,
      productNameSuggestions: prefs.getBool(_kSuggestions) ?? true,
      currency: AppCurrency.fromId(prefs.getString(_kCurrency)),
    );
    return _cached;
  }

  Future<void> save(AdvancedSettings s) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kShowCost, s.showCostOnInput);
    await prefs.setBool(_kAutoStockOut, s.autoStockOutOnSave);
    await prefs.setBool(_kPrintTime, s.printTime);
    await prefs.setBool(_kPrintBarcode, s.printBarcode);
    await prefs.setBool(_kSuggestions, s.productNameSuggestions);
    await prefs.setString(_kCurrency, s.currency.id);
    _cached = s;
    CloudSettingsSyncService.instance.pushPrintPrefsInBackground();
  }

  Future<void> resetDefaults() => save(AdvancedSettings.defaults);
}
