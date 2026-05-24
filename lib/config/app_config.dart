/// 搴旂敤绾у父閲?///
/// 鐗堟湰鍙烽渶涓?`pubspec.yaml` 涓殑 `version:` 淇濇寔涓€鑷达紱
/// 鎺ㄨ崘浣跨敤 `tool/bump_version.ps1` 鑴氭湰鍚屾椂鏇存柊涓ゅ銆?class AppConfig {
  /// 搴旂敤鍚嶇О锛堟樉绀虹粰鐢ㄦ埛锛?  static const String appName = '鍥惧彲寮€鍗曟墦鍗?;

  /// 褰撳墠鐗堟湰鍙凤紙璇箟鍖栫増鏈細涓?娆?琛ヤ竵锛?  static const String appVersion = '1.0.4';

  /// Android 鏋勫缓鍙凤紙version code锛屾瘡娆″彂甯冨繀椤婚€掑锛?  static const int buildNumber = 5;

  /// 瀹屾暣鐗堟湰灞曠ず锛屽 "V1.0.0"
  static String get versionDisplay => 'V$appVersion';

  /// 璇︾粏鐗堟湰灞曠ず锛屽 "V1.0.0 (build 1)"
  static String get versionFullDisplay =>
      'V$appVersion (build $buildNumber)';

  /// 榛樿鍦ㄥ皬绁ㄩ《閮ㄦ墦鍗扮殑搴楅摵鍚嶏紙鍚庣画鍙湪銆屽簵閾鸿缃€嶆寔涔呭寲锛?  static const String defaultShopName = '鍥惧彲';

  /// 灏忕エ搴曢儴鍙ｅ彿
  static const String defaultFooter = '璋㈣阿鎯犻【  娆㈣繋鍐嶆鍏変复';

  /// 鏁版嵁搴撴枃浠跺悕
  static const String dbName = 'tuke_kaidan.db';

  /// 浣滆€?/ 鐗堟潈鎵€鏈?  static const String author = '鏉窞鍏夊笨閾捐锤鏄?;

  /// 榛樿骞冲彴 API锛堣幏鍙栨暟鎹?/ 娉ㄥ唽鐧诲綍 / 鎻愪氦妗ｅ彛锛?  static const String defaultPlatformApiUrl = 'https://api.imageok.cn';

  /// 骞冲彴绠＄悊鍛樻墜鏈哄彿锛堢櫥褰曞悗鏄剧ず銆屽鏍告暟鎹€嶏級
  static const String adminPhone = '13429142148';

  /// 瀹㈡湇寰俊锛堛€屾垜鐨勩€嶉〉灞曠ず锛?  static const String customerServiceWechat = '15158056698';

  /// 璐拱鎵撳嵃鏈洪摼鎺ワ紙銆屽鍒惰繛鎺ャ€嶏級
  static const String printerPurchaseUrl =
      'https://www.wsy.com/printer299';

  /// 榛樿 APK 涓嬭浇椤碉紙浜戠鏈繑鍥為摼鎺ユ椂浣跨敤锛?  static const String defaultApkDownloadUrl =
      'https://github.com/dofhomme/tukeorder/releases/latest';
}