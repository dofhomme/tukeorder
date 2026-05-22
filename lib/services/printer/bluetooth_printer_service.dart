import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bluetooth_print_v2/bluetooth_print_v2.dart';
import 'package:bluetooth_print_v2/bluetooth_print_model.dart' as bp;
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/order.dart';
import '../../utils/formatters.dart';
import '../../utils/permission_helper.dart';
import 'printer_service.dart';
import 'receipt_text_renderer.dart';

/// 真实蓝牙打印机实现（仅 Android / iOS）。
///
/// 用 `bluetooth_print_v2` 完成扫描、连接、ESC/POS 打印。
class BluetoothPrinterService implements PrinterService {
  BluetoothPrinterService() {
    _printer.state.listen((state) {
      _connected = state == BluetoothPrint.CONNECTED;
      _connectionController.add(_connected);
    });

    // 转换底层 BluetoothDevice → 中性 PrinterDevice
    _printer.scanResults.listen((list) {
      final mapped = list
          .map((d) => PrinterDevice(name: d.name, address: d.address))
          .toList();
      _scanController.add(mapped);
    });
  }

  static const _kLastDeviceAddress = 'printer.last_address';
  static const _kLastDeviceName = 'printer.last_name';
  static const _kPaperWidth = 'printer.paper_width';

  final BluetoothPrint _printer = BluetoothPrint.instance;

  final _scanController =
      StreamController<List<PrinterDevice>>.broadcast();
  final _connectionController = StreamController<bool>.broadcast();
  final _printController = StreamController<PrintPreview>.broadcast();

  bool _connected = false;
  PrinterDevice? _currentDevice;
  PrintPreview? _lastPreview;

  @override
  Stream<List<PrinterDevice>> get scanResults => _scanController.stream;

  @override
  Stream<bool> get isScanning => _printer.isScanning;

  @override
  Stream<bool> get connectionStream => _connectionController.stream;

  @override
  bool get isConnected => _connected;

  @override
  PrinterDevice? get currentDevice => _currentDevice;

  @override
  bool get isDemoMode => false;

  @override
  PrintPreview? get lastPreview => _lastPreview;

  @override
  Stream<PrintPreview> get printStream => _printController.stream;

  // ============== 扫描 / 连接 ==============

  @override
  Future<bool> startScan({Duration timeout = const Duration(seconds: 6)}) async {
    final ok = await PermissionHelper.requestBluetoothPermissions();
    if (!ok) return false;
    await _printer.startScan(timeout: timeout);
    return true;
  }

  @override
  Future<void> stopScan() => _printer.stopScan();

  @override
  Future<bool> connect(PrinterDevice device) async {
    if (device.address == null) return false;
    try {
      final native = bp.BluetoothDevice()
        ..name = device.name
        ..address = device.address!;
      await _printer.connect(native);
      _currentDevice = device;
      await _persistDevice(device);
      return true;
    } catch (e) {
      print('[Printer] connect error: $e');
      return false;
    }
  }

  @override
  Future<void> disconnect() async {
    try {
      await _printer.disconnect();
    } finally {
      _currentDevice = null;
      _connected = false;
      _connectionController.add(false);
    }
  }

  @override
  Future<bool> tryAutoReconnect() async {
    final prefs = await SharedPreferences.getInstance();
    final addr = prefs.getString(_kLastDeviceAddress);
    final name = prefs.getString(_kLastDeviceName);
    if (addr == null || addr.isEmpty) return false;

    final ok = await PermissionHelper.requestBluetoothPermissions();
    if (!ok) return false;

    final completer = Completer<bool>();
    late StreamSubscription sub;
    sub = _printer.scanResults.listen((list) async {
      for (final d in list) {
        if (d.address == addr) {
          await _printer.stopScan();
          await sub.cancel();
          final connected =
              await connect(PrinterDevice(name: d.name, address: d.address));
          if (!completer.isCompleted) completer.complete(connected);
          return;
        }
      }
    });

    await _printer.startScan(timeout: const Duration(seconds: 6));
    Future.delayed(const Duration(seconds: 7), () async {
      if (!completer.isCompleted) {
        await sub.cancel();
        completer.complete(false);
      }
    });

    print('[Printer] auto reconnect: $name ($addr)');
    return completer.future;
  }

  Future<void> _persistDevice(PrinterDevice device) async {
    final prefs = await SharedPreferences.getInstance();
    if (device.address != null) {
      await prefs.setString(_kLastDeviceAddress, device.address!);
    }
    await prefs.setString(_kLastDeviceName, device.name ?? '');
  }

  // ============== 纸张设置 ==============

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

  // ============== 打印 ==============

  @override
  Future<void> printSelfTest() => _printer.printTest();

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
    final lineWidth = mm == 80 ? 48 : 32;
    final cols = mm == 80 ? const [0, 260, 380, 500] : const [0, 180, 280, 380];

    final list = <bp.LineText>[];

    // 顶部 Logo 图（如果用户配置了）
    if (logoPath != null && logoPath.isNotEmpty) {
      try {
        final file = File(logoPath);
        if (await file.exists()) {
          final bytes = await file.readAsBytes();
          final base64Image = base64Encode(bytes);
          list.add(bp.LineText(
            type: bp.LineText.TYPE_IMAGE,
            content: base64Image,
            align: bp.LineText.ALIGN_CENTER,
            linefeed: 1,
          ));
        }
      } catch (e) {
        print('[Printer] logo error: $e');
      }
    }

    if (shopName != null && shopName.isNotEmpty) {
      list.add(bp.LineText(
        type: bp.LineText.TYPE_TEXT,
        content: shopName,
        weight: 1,
        fontZoom: 2,
        align: bp.LineText.ALIGN_CENTER,
        linefeed: 1,
      ));
    }
    if (address != null && address.isNotEmpty) {
      list.add(bp.LineText(
        type: bp.LineText.TYPE_TEXT,
        content: address,
        align: bp.LineText.ALIGN_CENTER,
        linefeed: 1,
      ));
    }
    if (phone != null && phone.isNotEmpty) {
      list.add(bp.LineText(
        type: bp.LineText.TYPE_TEXT,
        content: 'TEL: $phone',
        align: bp.LineText.ALIGN_CENTER,
        linefeed: 1,
      ));
    }
    list.add(bp.LineText(
      type: bp.LineText.TYPE_TEXT,
      content: '销售单',
      weight: 1,
      align: bp.LineText.ALIGN_CENTER,
      linefeed: 1,
    ));
    list.add(bp.LineText(
      type: bp.LineText.TYPE_TEXT,
      content: '-' * lineWidth,
      align: bp.LineText.ALIGN_CENTER,
      linefeed: 1,
    ));

    list.add(bp.LineText(
      type: bp.LineText.TYPE_TEXT,
      content: '单号: ${order.orderNo}',
      align: bp.LineText.ALIGN_LEFT,
      linefeed: 1,
    ));
    list.add(bp.LineText(
      type: bp.LineText.TYPE_TEXT,
      content: '时间: ${Formatters.dateTime(order.createdAt)}',
      align: bp.LineText.ALIGN_LEFT,
      linefeed: 1,
    ));
    if ((order.customerName ?? '').isNotEmpty) {
      list.add(bp.LineText(
        type: bp.LineText.TYPE_TEXT,
        content: '客户: ${order.customerName}',
        align: bp.LineText.ALIGN_LEFT,
        linefeed: 1,
      ));
    }
    if ((order.customerPhone ?? '').isNotEmpty) {
      list.add(bp.LineText(
        type: bp.LineText.TYPE_TEXT,
        content: '电话: ${order.customerPhone}',
        align: bp.LineText.ALIGN_LEFT,
        linefeed: 1,
      ));
    }

    list.add(bp.LineText(
      type: bp.LineText.TYPE_TEXT,
      content: '-' * lineWidth,
      align: bp.LineText.ALIGN_CENTER,
      linefeed: 1,
    ));

    list.addAll(_row(cols, ['品名', '数量', '单价', '小计']));
    list.add(bp.LineText(
      type: bp.LineText.TYPE_TEXT,
      content: '-' * lineWidth,
      align: bp.LineText.ALIGN_CENTER,
      linefeed: 1,
    ));

    for (final it in order.items) {
      final title = (it.spec ?? '').isEmpty
          ? it.productName
          : '${it.productName} ${it.spec}';
      list.add(bp.LineText(
        type: bp.LineText.TYPE_TEXT,
        content: title,
        align: bp.LineText.ALIGN_LEFT,
        linefeed: 1,
      ));
      list.addAll(_row(cols, [
        '',
        '${Formatters.qty(it.quantity)}${it.unit ?? ''}',
        Formatters.money(it.price),
        Formatters.money(it.subtotal),
      ]));
    }

    list.add(bp.LineText(
      type: bp.LineText.TYPE_TEXT,
      content: '-' * lineWidth,
      align: bp.LineText.ALIGN_CENTER,
      linefeed: 1,
    ));
    list.add(bp.LineText(
      type: bp.LineText.TYPE_TEXT,
      content: '合计数量: ${order.totalQuantity}',
      align: bp.LineText.ALIGN_LEFT,
      linefeed: 1,
    ));
    list.add(bp.LineText(
      type: bp.LineText.TYPE_TEXT,
      content: '合计金额: ¥${Formatters.money(order.totalAmount)}',
      weight: 1,
      fontZoom: 2,
      align: bp.LineText.ALIGN_RIGHT,
      linefeed: 1,
    ));

    if ((order.remark ?? '').isNotEmpty) {
      list.add(bp.LineText(
        type: bp.LineText.TYPE_TEXT,
        content: '备注: ${order.remark}',
        align: bp.LineText.ALIGN_LEFT,
        linefeed: 1,
      ));
    }

    list.add(bp.LineText(linefeed: 1));
    if (footer != null && footer.isNotEmpty) {
      list.add(bp.LineText(
        type: bp.LineText.TYPE_TEXT,
        content: footer,
        align: bp.LineText.ALIGN_CENTER,
        linefeed: 1,
      ));
    }
    list.add(bp.LineText(linefeed: 1));
    list.add(bp.LineText(linefeed: 1));
    list.add(bp.LineText(linefeed: 1));

    try {
      await _printer.printReceipt(<String, dynamic>{}, list);
      // 同步发一份预览给监听者（移动端 UI 也可以选择展示）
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
    } catch (e) {
      print('[Printer] print error: $e');
      return false;
    }
  }

  List<bp.LineText> _row(List<int> cols, List<String> values) {
    final out = <bp.LineText>[];
    for (var i = 0; i < values.length; i++) {
      out.add(bp.LineText(
        type: bp.LineText.TYPE_TEXT,
        content: values[i],
        align: bp.LineText.ALIGN_LEFT,
        absolutePos: cols[i],
        relativePos: 0,
        linefeed: i == values.length - 1 ? 1 : 0,
      ));
    }
    return out;
  }
}
