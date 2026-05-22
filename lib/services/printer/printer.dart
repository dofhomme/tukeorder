import '../../utils/platform_helper.dart';
import 'bluetooth_printer_service.dart';
import 'mock_printer_service.dart';
import 'printer_service.dart';

export 'printer_service.dart' show PrinterService, PrinterDevice, PrintPreview;

/// 单例入口：UI 层只引用此文件，按平台自动路由。
///
/// - Android / iOS → [BluetoothPrinterService]（真蓝牙打印）
/// - Windows / macOS / Linux / Web → [MockPrinterService]（演示模式 + 文本小票预览）
class Printer {
  Printer._();

  static final PrinterService instance = _create();

  static PrinterService _create() {
    if (PlatformHelper.isMobile) {
      return BluetoothPrinterService();
    }
    return MockPrinterService();
  }
}
