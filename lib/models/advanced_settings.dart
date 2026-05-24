/// 币种符号
enum AppCurrency {
  cny('cny', '¥', '人民币 ¥'),
  usd('usd', r'$', '美元 \$'),
  hkd('hkd', r'HK$', '港币 HK\$'),
  eur('eur', '€', 'EUR €'),
  gbp('gbp', '£', 'GBP £'),
  twd('twd', r'NT$', '新台币 NT\$'),
  none('none', '', '无');

  const AppCurrency(this.id, this.symbol, this.label);
  final String id;
  final String symbol;
  final String label;

  static AppCurrency fromId(String? id) {
    return AppCurrency.values.firstWhere(
      (e) => e.id == id,
      orElse: () => AppCurrency.cny,
    );
  }
}

/// 高级设置
class AdvancedSettings {
  const AdvancedSettings({
    this.showCostOnInput = false,
    this.autoStockOutOnSave = true,
    this.printTime = true,
    this.printBarcode = true,
    this.productNameSuggestions = true,
    this.currency = AppCurrency.cny,
  });

  final bool showCostOnInput;
  final bool autoStockOutOnSave;
  final bool printTime;
  final bool printBarcode;
  final bool productNameSuggestions;
  final AppCurrency currency;

  AdvancedSettings copyWith({
    bool? showCostOnInput,
    bool? autoStockOutOnSave,
    bool? printTime,
    bool? printBarcode,
    bool? productNameSuggestions,
    AppCurrency? currency,
  }) =>
      AdvancedSettings(
        showCostOnInput: showCostOnInput ?? this.showCostOnInput,
        autoStockOutOnSave: autoStockOutOnSave ?? this.autoStockOutOnSave,
        printTime: printTime ?? this.printTime,
        printBarcode: printBarcode ?? this.printBarcode,
        productNameSuggestions:
            productNameSuggestions ?? this.productNameSuggestions,
        currency: currency ?? this.currency,
      );

  static const defaults = AdvancedSettings();
}
