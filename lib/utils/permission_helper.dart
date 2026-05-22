import 'permission_platform_stub.dart'
    if (dart.library.io) 'permission_platform_io.dart' as platform;

/// 蓝牙 & 定位运行时权限处理（Android 适配）
class PermissionHelper {
  /// 一次性申请蓝牙打印所需的全部权限。
  static Future<bool> requestBluetoothPermissions() =>
      platform.requestBluetoothPermissionsImpl();

  /// 检查是否已具备打印必需权限（不弹框）
  static Future<bool> hasBluetoothPermissions() =>
      platform.hasBluetoothPermissionsImpl();
}
