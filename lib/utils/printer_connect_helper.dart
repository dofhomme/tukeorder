import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/printer_provider.dart';
import '../screens/printer_device_screen.dart';
import '../services/printer/printer.dart';
import '../utils/platform_helper.dart';

/// 打印前确认打印机已连接；未连接则进入「连接打印机」页（移动端会尝试自动连接上次设备）。
///
/// 返回 `true` 表示可继续发送打印数据；`false` 表示用户未连接或已取消，**不应**提示打印成功。
Future<bool> ensurePrinterConnectedBeforePrint(BuildContext context) async {
  if (!context.mounted) return false;

  final svc = Printer.instance;
  if (!PlatformHelper.isDemoMode) {
    await svc.refreshConnectionStatus();
  }

  if (!context.mounted) return false;
  if (context.read<PrinterProvider>().isConnected) {
    return true;
  }

  await Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => const PrinterDeviceScreen(fromPrintFlow: true),
    ),
  );

  if (!context.mounted) return false;

  if (!PlatformHelper.isDemoMode) {
    await svc.refreshConnectionStatus();
  }

  return context.mounted && context.read<PrinterProvider>().isConnected;
}
