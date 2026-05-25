import 'dart:io';

import 'package:permission_handler/permission_handler.dart';

Future<bool> requestBluetoothPermissionsImpl() async {
  if (!Platform.isAndroid) return true;

  // Android 12+（API 31+）
  final scan = await Permission.bluetoothScan.request();
  final connect = await Permission.bluetoothConnect.request();
  if (scan.isGranted && connect.isGranted) return true;

  // Android 10/11：经典蓝牙 SPP 扫描/连接仍依赖定位 + 旧蓝牙权限
  final loc = await Permission.locationWhenInUse.request();
  if (!loc.isGranted) {
    return scan.isGranted && connect.isGranted;
  }
  final legacy = await Permission.bluetooth.request();
  return legacy.isGranted || (scan.isGranted && connect.isGranted);
}

Future<bool> hasBluetoothPermissionsImpl() async {
  if (!Platform.isAndroid) return true;
  final scan = await Permission.bluetoothScan.status;
  final connect = await Permission.bluetoothConnect.status;
  if (scan.isGranted && connect.isGranted) return true;
  final loc = await Permission.locationWhenInUse.status;
  if (!loc.isGranted) return false;
  final legacy = await Permission.bluetooth.status;
  return legacy.isGranted;
}
