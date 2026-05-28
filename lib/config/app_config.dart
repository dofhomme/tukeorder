/// 应用级常量
///
/// 版本号需与 `pubspec.yaml` 中的 `version:` 保持一致；
/// 推荐使用 `tool/bump_version.ps1` 脚本同时更新两处。
class AppConfig {
  /// 应用名称（显示给用户）
  static const String appName = '图可开单打印';

  /// 当前版本号（语义化版本：主.次.补丁）
  static const String appVersion = '1.0.51';

  /// 兜底构建号（运行时以 [AppVersionService] 读到的安装包为准）
  static const int buildNumber = 59;

  /// 低于此 build 的客户端必须升级（发新版时同步提高，与 buildNumber 一致即可全员强更）
  static const int mandatoryUpdateBuild = 43;

  /// GitHub 仓库（用于 Releases 兜底检查更新，仓库需为 public 或开放 API）
  static const String githubRepo = 'dofhomme/tukeorder';

  /// 完整版本展示，如 "V1.0.0"
  static String get versionDisplay => 'V$appVersion';

  /// 详细版本展示，如 "V1.0.0 (build 1)"
  static String get versionFullDisplay =>
      'V$appVersion (build $buildNumber)';

  /// 默认在小票顶部打印的店铺名（后续可在「店铺设置」持久化）
  static const String defaultShopName = '图可';

  /// 小票底部口号
  static const String defaultFooter = '谢谢惠顾  欢迎再次光临';

  /// 数据库文件名
  static const String dbName = 'tuke_kaidan.db';

  /// 作者 / 版权所有
  static const String author = '杭州光屿链贸易';

  /// 默认平台 API（注册登录、云端同步、自动更新检查）
  static const String defaultPlatformApiUrl = 'https://api.imageok.cn';

  /// 平台管理员手机号（登录后显示「用户管理」等管理员入口）
  static const String adminPhone = '13429142148';

  /// 客服微信（「我的」页展示）
  static const String customerServiceWechat = '15158056698';

  /// 默认 APK 直链（API 服务器托管，App 内下载）
  static const String defaultApkDownloadUrl =
      'https://api.imageok.cn/downloads/tukorder.apk';

  /// 默认 Windows 安装包直链（Inno Setup 生成的 .exe）
  static const String defaultWindowsDownloadUrl =
      'https://api.imageok.cn/downloads/tukorder-setup.exe';
}
