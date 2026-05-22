import 'dart:io';

import 'package:permission_handler/permission_handler.dart';

/// 蓝牙 & 定位运行时权限处理（Android 适配）
class PermissionHelper {
  /// 一次性申请蓝牙打印所需的全部权限。
  ///
  /// - Android 12+（API 31+）：BLUETOOTH_SCAN、BLUETOOTH_CONNECT
  /// - Android 11 及以下：BLUETOOTH、BLUETOOTH_ADMIN + 定位
  static Future<bool> requestBluetoothPermissions() async {
    if (!Platform.isAndroid) return true;

    // permission_handler 会根据 SDK 版本自动映射，新旧权限同时申请，
    // 系统会忽略不适用的项。
    final statuses = await [
      Permission.bluetooth,
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.locationWhenInUse,
    ].request();

    // 任一关键权限被拒绝则视为失败
    final granted = statuses.values.every(
      (s) => s.isGranted || s.isLimited || s.isProvisional,
    );

    return granted;
  }

  /// 检查是否已具备打印必需权限（不弹框）
  static Future<bool> hasBluetoothPermissions() async {
    if (!Platform.isAndroid) return true;
    final scan = await Permission.bluetoothScan.status;
    final connect = await Permission.bluetoothConnect.status;
    final loc = await Permission.locationWhenInUse.status;
    // 任一可用即可（新旧系统差异）
    return (scan.isGranted || connect.isGranted) || loc.isGranted;
  }
}
