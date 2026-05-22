import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import '../../models/order.dart';
import 'printer_service.dart';
import 'receipt_text_renderer.dart';

/// 桌面 / Web 演示模式下使用的"模拟打印机"。
///
/// 它会：
/// - 立即返回 1~2 台假设备（演示打印机A、演示打印机B）
/// - "连接"瞬间完成
/// - "打印"把订单渲染成文本小票，触发 [printStream]，UI 弹窗预览
class MockPrinterService implements PrinterService {
  MockPrinterService() {
    _scanController.add(_demoDevices);
  }

  static const _kPaperWidth = 'printer.paper_width';

  static const List<PrinterDevice> _demoDevices = [
    PrinterDevice(name: '演示热敏打印机 (58mm)', address: 'DEMO-58-AA:BB:CC:01'),
    PrinterDevice(name: '演示热敏打印机 (80mm)', address: 'DEMO-80-AA:BB:CC:02'),
  ];

  final _scanController =
      StreamController<List<PrinterDevice>>.broadcast();
  final _scanningController = StreamController<bool>.broadcast();
  final _connectionController = StreamController<bool>.broadcast();
  final _printController = StreamController<PrintPreview>.broadcast();

  bool _scanning = false;
  bool _connected = false;
  PrinterDevice? _currentDevice;
  PrintPreview? _lastPreview;

  @override
  Stream<List<PrinterDevice>> get scanResults => _scanController.stream;

  @override
  Stream<bool> get isScanning => _scanningController.stream;

  @override
  Stream<bool> get connectionStream => _connectionController.stream;

  @override
  bool get isConnected => _connected;

  @override
  PrinterDevice? get currentDevice => _currentDevice;

  @override
  bool get isDemoMode => true;

  @override
  PrintPreview? get lastPreview => _lastPreview;

  @override
  Stream<PrintPreview> get printStream => _printController.stream;

  @override
  Future<bool> startScan({Duration timeout = const Duration(seconds: 6)}) async {
    _scanning = true;
    _scanningController.add(true);
    // 模拟"扫描中" 1 秒后返回设备
    await Future<void>.delayed(const Duration(milliseconds: 500));
    _scanController.add(_demoDevices);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    _scanning = false;
    _scanningController.add(false);
    return true;
  }

  @override
  Future<void> stopScan() async {
    _scanning = false;
    _scanningController.add(false);
  }

  @override
  Future<bool> connect(PrinterDevice device) async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    _currentDevice = device;
    _connected = true;
    _connectionController.add(true);
    return true;
  }

  @override
  Future<void> disconnect() async {
    _connected = false;
    _currentDevice = null;
    _connectionController.add(false);
  }

  @override
  Future<bool> tryAutoReconnect() async {
    // 演示模式启动后自动连上第一台
    await Future<void>.delayed(const Duration(milliseconds: 100));
    return connect(_demoDevices.first);
  }

  @override
  Future<int> paperWidth() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_kPaperWidth) ?? 58;
  }

  @override
  Future<void> setPaperWidth(int mm) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_kPaperWidth, mm);
  }

  @override
  Future<void> printSelfTest() async {
    // 模拟一个空白预览
    final mm = await paperWidth();
    final text = '${'=' * (mm == 80 ? 48 : 32)}\n'
        '${' ' * 4}打 印 机 自 检 OK\n'
        '${'=' * (mm == 80 ? 48 : 32)}\n';
    _lastPreview = PrintPreview(
      order: _emptyOrder(),
      paperWidth: mm,
      text: text,
    );
    _printController.add(_lastPreview!);
  }

  @override
  Future<bool> printOrder(
    Order order, {
    String? shopName,
    String? footer,
    String? logoPath,
    String? address,
    String? phone,
  }) async {
    if (!_connected) return false;
    final mm = await paperWidth();
    final text = ReceiptTextRenderer.render(
      order,
      shopName: shopName,
      footer: footer,
      logoPath: logoPath,
      address: address,
      phone: phone,
      paperWidth: mm,
    );
    _lastPreview = PrintPreview(
      order: order,
      shopName: shopName,
      footer: footer,
      paperWidth: mm,
      text: text,
    );
    _printController.add(_lastPreview!);
    return true;
  }

  Order _emptyOrder() => Order(
        orderNo: 'SELFTEST',
        totalAmount: 0,
        totalQuantity: 0,
      );
}
