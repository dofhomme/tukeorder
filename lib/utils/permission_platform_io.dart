import 'dart:io';

import 'package:permission_handler/permission_handler.dart';

Future<bool> requestBluetoothPermissionsImpl() async {
  if (!Platform.isAndroid) return true;

  final statuses = await [
    Permission.bluetooth,
    Permission.bluetoothScan,
    Permission.bluetoothConnect,
    Permission.locationWhenInUse,
  ].request();

  return statuses.values.every(
    (s) => s.isGranted || s.isLimited || s.isProvisional,
  );
}

Future<bool> hasBluetoothPermissionsImpl() async {
  if (!Platform.isAndroid) return true;
  final scan = await Permission.bluetoothScan.status;
  final connect = await Permission.bluetoothConnect.status;
  final loc = await Permission.locationWhenInUse.status;
  return (scan.isGranted || connect.isGranted) || loc.isGranted;
}
