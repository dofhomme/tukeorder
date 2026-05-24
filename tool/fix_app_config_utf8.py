# ASCII-only script: writes UTF-8 app_config.dart
from pathlib import Path

content = """/// \u5e94\u7528\u7ea7\u5e38\u91cf
///
/// \u7248\u672c\u53f7\u9700\u4e0e `pubspec.yaml` \u4e2d\u7684 `version:` \u4fdd\u6301\u4e00\u81f4\uff1b
/// \u63a8\u8350\u4f7f\u7528 `tool/bump_version.ps1` \u811a\u672c\u540c\u65f6\u66f4\u65b0\u4e24\u5904\u3002
class AppConfig {
  /// \u5e94\u7528\u540d\u79f0\uff08\u663e\u793a\u7ed9\u7528\u6237\uff09
  static const String appName = '\u56fe\u53ef\u5f00\u5355\u6253\u5370';

  /// \u5f53\u524d\u7248\u672c\u53f7\uff08\u8bed\u4e49\u5316\u7248\u672c\uff1a\u4e3b.\u6b21.\u8865\u4e01\uff09
  static const String appVersion = '1.0.5';

  /// Android \u6784\u5efa\u53f7\uff08version code\uff0c\u6bcf\u6b21\u53d1\u5e03\u5fc5\u987b\u9012\u589e\uff09
  static const int buildNumber = 6;

  /// \u5b8c\u6574\u7248\u672c\u5c55\u793a\uff0c\u5982 "V1.0.0"
  static String get versionDisplay => 'V$appVersion';

  /// \u8be6\u7ec6\u7248\u672c\u5c55\u793a\uff0c\u5982 "V1.0.0 (build 1)"
  static String get versionFullDisplay =>
      'V$appVersion (build $buildNumber)';

  /// \u9ed8\u8ba4\u5728\u5c0f\u7968\u9876\u90e8\u6253\u5370\u7684\u5e97\u94fa\u540d\uff08\u540e\u7eed\u53ef\u5728\u300c\u5e97\u94fa\u8bbe\u7f6e\u300d\u6301\u4e45\u5316\uff09
  static const String defaultShopName = '\u56fe\u53ef';

  /// \u5c0f\u7968\u5e95\u90e8\u53e3\u53f7
  static const String defaultFooter = '\u8c22\u8c22\u60e0\u987e  \u6b22\u8fce\u518d\u6b21\u5149\u4e34';

  /// \u6570\u636e\u5e93\u6587\u4ef6\u540d
  static const String dbName = 'tuke_kaidan.db';

  /// \u4f5c\u8005 / \u7248\u6743\u6240\u6709
  static const String author = '\u676d\u5dde\u5149\u5ced\u94fe\u8d38\u6613';

  /// \u9ed8\u8ba4\u5e73\u53f0 API\uff08\u83b7\u53d6\u6570\u636e / \u6ce8\u518c\u767b\u5f55 / \u63d0\u4ea4\u6863\u53e3\uff09
  static const String defaultPlatformApiUrl = 'https://api.imageok.cn';

  /// \u5e73\u53f0\u7ba1\u7406\u5458\u624b\u673a\u53f7\uff08\u767b\u5f55\u540e\u663e\u793a\u300c\u5ba1\u6838\u6570\u636e\u300d\uff09
  static const String adminPhone = '13429142148';

  /// \u5ba2\u670d\u5fae\u4fe1\uff08\u300c\u6211\u7684\u300d\u9875\u5c55\u793a\uff09
  static const String customerServiceWechat = '15158056698';

  /// \u8d2d\u4e70\u6253\u5370\u673a\u94fe\u63a5\uff08\u300c\u590d\u5236\u94fe\u63a5\u300d\uff09
  static const String printerPurchaseUrl =
      'https://www.wsy.com/printer299';

  /// \u9ed8\u8ba4 APK \u4e0b\u8f7d\u9875\uff08\u4e91\u7aef\u672a\u8fd4\u56de\u94fe\u63a5\u65f6\u4f7f\u7528\uff09
  static const String defaultApkDownloadUrl =
      'https://github.com/dofhomme/tukeorder/releases/latest';
}
"""

Path(__file__).resolve().parents[1].joinpath("lib/config/app_config.dart").write_text(
    content, encoding="utf-8", newline="\n"
)
print("app_config UTF-8 OK")
name = content.split("appName = '")[1].split("'")[0]
assert name == "\u56fe\u53ef\u5f00\u5355\u6253\u5370", repr(name)
print("verified:", name)
