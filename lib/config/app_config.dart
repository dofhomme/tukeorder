/// 应用级常�?
///
/// ⚠️ 版本号需要和 `pubspec.yaml` 中的 `version:` 保持一致；
/// 推荐使用 `tool/bump_version.ps1` 脚本同时更新两处�?
class AppConfig {
  /// 应用名称（显示给用户�?
  static const String appName = '图可开单打�?;

  /// 当前版本号（语义化版本：�?�?补丁�?
  static const String appVersion = '1.0.1';

  /// Android 构建号（version code，每次发布必须递增�?
  static const int buildNumber = 2;

  /// 完整版本展示�?V1.0.0"�?
  static String get versionDisplay => 'V$appVersion';

  /// 详细版本展示�?V1.0.0 (build 1)"�?
  static String get versionFullDisplay =>
      'V$appVersion (build $buildNumber)';

  /// 默认在小票顶部打印的店铺名（后续可做�?店铺设置"持久化）
  static const String defaultShopName = '图可';

  /// 小票底部口号
  static const String defaultFooter = '谢谢惠顾  欢迎再次光临';

  /// 数据库文件名
  static const String dbName = 'tuke_kaidan.db';

  /// 作�?/ 维护�?
  static const String author = '杭州光屿链贸�?;

  /// 默认平台 API（获取数�?/ 注册登录 / 提交档口�?
  static const String defaultPlatformApiUrl = 'https://api.imageok.cn';

  /// 平台管理员手机号（登录后显示「审核数据」）
  static const String adminPhone = '13429142148';

  /// 客服微信（「我的」页展示�?
  static const String customerServiceWechat = '15158056698';

  /// 购买打印机链接（「复制连接」）
  static const String printerPurchaseUrl =
      'https://www.wsy.com/printer299';

  /// 默认 APK 下载页（云端未返回链接时使用�?
  static const String defaultApkDownloadUrl =
      'https://github.com/dofhomme/tukeorder/releases/latest';
}
