import '../../../utils/platform_helper.dart';
import 'bluetooth_printer_service.dart';
import 'mock_printer_service.dart';
import 'printer_service.dart';
import 'windows_bluetooth_printer_service.dart';

/// 按平台选打印实现：
/// - Android / iOS → 经典蓝牙 SPP（`print_bluetooth_thermal`）
/// - Windows → 经典蓝牙 SPP（`flutter_thermal_printer_windows`，
///   需先在 Windows 设置中配对打印机）
/// - macOS / Linux → 演示模式（暂无桌面 SPP 通道，后续按需扩展）
PrinterService createPrinterService() {
  if (PlatformHelper.isMobile) {
    return BluetoothPrinterService();
  }
  if (PlatformHelper.isWindows) {
    return WindowsBluetoothPrinterService();
  }
  return MockPrinterService();
}
