import 'package:shared_preferences/shared_preferences.dart';

import '../models/advanced_settings.dart';

class AdvancedSettingsService {
  AdvancedSettingsService._();
  static final AdvancedSettingsService instance = AdvancedSettingsService._();

  static const _kShowCost = 'adv.show_cost';
  static const _kAutoStockOut = 'adv.auto_stock_out';
  static const _kPrintTime = 'adv.print_time';
  static const _kRoundTotal = 'adv.round_total';
  static const _kPrintBarcode = 'adv.print_barcode';
  static const _kSuggestions = 'adv.suggestions';
  static const _kCostProfitHome = 'adv.cost_profit_home';
  static const _kCurrency = 'adv.currency';

  AdvancedSettings _cached = AdvancedSettings.defaults;

  AdvancedSettings get current => _cached;

  Future<AdvancedSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    _cached = AdvancedSettings(
      showCostOnInput: prefs.getBool(_kShowCost) ?? false,
      autoStockOutOnSave: prefs.getBool(_kAutoStockOut) ?? true,
      printTime: prefs.getBool(_kPrintTime) ?? true,
      roundTotalAmount: prefs.getBool(_kRoundTotal) ?? true,
      printBarcode: prefs.getBool(_kPrintBarcode) ?? true,
      productNameSuggestions: prefs.getBool(_kSuggestions) ?? true,
      showCostProfitOnHome: prefs.getBool(_kCostProfitHome) ?? true,
      currency: AppCurrency.fromId(prefs.getString(_kCurrency)),
    );
    return _cached;
  }

  Future<void> save(AdvancedSettings s) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kShowCost, s.showCostOnInput);
    await prefs.setBool(_kAutoStockOut, s.autoStockOutOnSave);
    await prefs.setBool(_kPrintTime, s.printTime);
    await prefs.setBool(_kRoundTotal, s.roundTotalAmount);
    await prefs.setBool(_kPrintBarcode, s.printBarcode);
    await prefs.setBool(_kSuggestions, s.productNameSuggestions);
    await prefs.setBool(_kCostProfitHome, s.showCostProfitOnHome);
    await prefs.setString(_kCurrency, s.currency.id);
    _cached = s;
  }

  Future<void> resetDefaults() => save(AdvancedSettings.defaults);
}
