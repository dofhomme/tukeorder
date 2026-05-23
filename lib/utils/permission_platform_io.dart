import 'dart:io';

import 'package:permission_handler/permission_handler.dart';

Future<bool> requestBluetoothPermissionsImpl() async {
  if (!Platform.isAndroid) return true;

  final scan = await Permission.bluetoothScan.request();
  final connect = await Permission.bluetoothConnect.request();
  if (scan.isGranted && connect.isGranted) return true;

  // Android 11 及以下：BLE 扫描仍依赖定位权限
  final loc = await Permission.locationWhenInUse.request();
  if (loc.isGranted) return true;

  return scan.isGranted && connect.isGranted;
}

Future<bool> hasBluetoothPermissionsImpl() async {
  if (!Platform.isAndroid) return true;
  final scan = await Permission.bluetoothScan.status;
  final connect = await Permission.bluetoothConnect.status;
  if (scan.isGranted && connect.isGranted) return true;
  final loc = await Permission.locationWhenInUse.status;
  return loc.isGranted;
}
