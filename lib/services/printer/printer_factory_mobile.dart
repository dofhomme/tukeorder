import '../../../utils/platform_helper.dart';
import 'bluetooth_printer_service.dart';
import 'mock_printer_service.dart';
import 'printer_service.dart';

PrinterService createPrinterService() {
  if (PlatformHelper.isMobile) {
    return BluetoothPrinterService();
  }
  return MockPrinterService();
}
