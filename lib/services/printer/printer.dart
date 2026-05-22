import 'printer_factory_web.dart'
    if (dart.library.io) 'printer_factory_mobile.dart' as printer_impl;

import 'printer_service.dart';

export 'printer_service.dart' show PrinterService, PrinterDevice, PrintPreview;

/// 单例入口：UI 层只引用此文件，按平台自动路由。
///
/// - Android / iOS → 真蓝牙打印（仅移动端编译单元加载）
/// - Windows / macOS / Linux / Web → 演示模式 + 文本小票预览
class Printer {
  Printer._();

  static final PrinterService instance = printer_impl.createPrinterService();
}
