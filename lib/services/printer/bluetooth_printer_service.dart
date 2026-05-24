import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bluetooth_print_v2/bluetooth_print_v2.dart';
import 'package:bluetooth_print_v2/bluetooth_print_model.dart' as bp;
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/order.dart';
import '../../models/print_template_settings.dart';
import '../../utils/formatters.dart';
import '../../utils/permission_helper.dart';
import '../../utils/thermal_image_utils.dart';
import '../advanced_settings_service.dart';
import '../print_options_service.dart';
import '../print_template_service.dart';
import 'printer_service.dart';
import 'receipt_bluetooth_builder.dart';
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
  String? _scanHint;

  @override
  String? get scanHint => _scanHint;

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
  Future<bool> startScan({Duration timeout = const Duration(seconds: 12)}) async {
    _scanHint = null;
    final perm = await PermissionHelper.requestBluetoothPermissions();
    if (!perm) {
      _scanHint = '未获得蓝牙权限。请到 设置→应用→图可开单打印→权限，打开「附近设备/蓝牙」';
      return false;
    }
    try {
      final available = await _printer.isAvailable;
      if (available != true) {
        _scanHint = '本手机不支持蓝牙';
        return false;
      }
      final on = await _printer.isOn;
      if (on != true) {
        _scanHint = '请先打开手机蓝牙开关';
        return false;
      }
      await _printer.startScan(timeout: timeout);
      _scanHint = '若列表仍为空：请先在手机「设置→蓝牙」里配对打印机（PIN 常见 0000），再点右上角刷新';
      return true;
    } catch (e) {
      _scanHint = '扫描失败: $e';
      return false;
    }
  }

  @override
  Future<void> stopScan() => _printer.stopScan();

  @override
  Future<bool> connect(PrinterDevice device) async {
    if (device.address == null || device.address!.isEmpty) {
      _scanHint = '设备地址无效';
      return false;
    }
    try {
      await stopScan();
      final native = bp.BluetoothDevice()
        ..name = device.name
        ..address = device.address!;
      await _printer.connect(native);

      // 等待真正连上（插件 connect 立即返回，状态异步更新）
      final ok = await _waitConnected(const Duration(seconds: 12));
      if (ok) {
        _currentDevice = device;
        await _persistDevice(device);
        _scanHint = null;
        return true;
      }
      _scanHint = '连接超时。请确认：①已在系统蓝牙里配对 ②打印机已开机 ③PIN 试 0000/1234';
      return false;
    } catch (e) {
      _scanHint = '连接失败: $e';
      print('[Printer] connect error: $e');
      return false;
    }
  }

  Future<bool> _waitConnected(Duration timeout) async {
    if (_connected) return true;
    final completer = Completer<bool>();
    late StreamSubscription<int> sub;
    sub = _printer.state.listen((state) {
      if (state == BluetoothPrint.CONNECTED) {
        _connected = true;
        _connectionController.add(true);
        if (!completer.isCompleted) completer.complete(true);
      }
    });
    try {
      final connected = await _printer.isConnected;
      if (connected == true) {
        _connected = true;
        _connectionController.add(true);
        return true;
      }
      return await completer.future.timeout(
        timeout,
        onTimeout: () => false,
      );
    } finally {
      await sub.cancel();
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

  int _lineWidthForPaper(int mm) => mm == 80 ? 48 : 32;

  /// 按纸宽折行，避免单行过长导致热敏机乱码或不换行
  Iterable<String> _wrapTextLines(String text, int lineWidth) sync* {
    for (final raw in text.split('\n')) {
      final line = raw.replaceAll('\r', '');
      if (line.isEmpty) {
        yield '';
        continue;
      }
      var i = 0;
      while (i < line.length) {
        final end = i + lineWidth < line.length ? i + lineWidth : line.length;
        yield line.substring(i, end);
        i = end;
      }
    }
  }

  bp.LineText _textLine(
    String content, {
    bool center = false,
    bool bold = false,
    int zoom = 1,
    int linefeed = 1,
  }) =>
      bp.LineText(
        type: bp.LineText.TYPE_TEXT,
        content: content,
        weight: bold ? 1 : 0,
        fontZoom: zoom,
        align: center ? bp.LineText.ALIGN_CENTER : bp.LineText.ALIGN_LEFT,
        linefeed: linefeed,
      );

  /// 单次 printReceipt（插件每次调用都会初始化+切纸，不可分批）
  Future<void> _printReceiptOnce(List<bp.LineText> lines) async {
    if (lines.isEmpty) return;
    const config = <String, dynamic>{};
    await _printer.printReceipt(config, lines);
    // 插件 fire-and-forget，按行数等待 native 线程发完数据
    final waitMs = (900 + lines.length * 120).clamp(1200, 15000);
    await Future<void>.delayed(Duration(milliseconds: waitMs));
  }

  Future<void> _ensureReadyToPrint() async {
    final pluginConnected = await _printer.isConnected;
    if (pluginConnected == true) {
      _connected = true;
      _connectionController.add(true);
      return;
    }
    if (_currentDevice != null) {
      final ok = await connect(_currentDevice!);
      if (ok) {
        await Future<void>.delayed(const Duration(milliseconds: 400));
        return;
      }
    }
    _connected = false;
    _connectionController.add(false);
    throw StateError('打印机未连接，请重新点「连接」后再试');
  }

  @override
  Future<void> printSelfTest() async {
    await _ensureReadyToPrint();
    final mm = await paperWidth();
    final lineWidth = _lineWidthForPaper(mm);
    final now = Formatters.dateTime(DateTime.now());

    final list = <bp.LineText>[
      _textLine('图可开单打印', center: true, bold: true, zoom: 2),
      _textLine('打印机测试页', center: true, bold: true),
      _textLine('-' * lineWidth, center: true),
      _textLine(now, center: true),
      _textLine('纸宽: ${mm}mm', center: true),
      _textLine('若看到此行，说明中文打印正常', center: true),
      _textLine('ABCDEFG 1234567890', center: true),
      bp.LineText(linefeed: 3),
    ];
    await _printReceiptOnce(list);
  }

  @override
  Future<bool> printRawText(String text) async {
    if (text.trim().isEmpty) return false;
    await _ensureReadyToPrint();
    final template = await PrintTemplateService.instance.loadWithDefaults();
    final mm = await paperWidth();
    final lineWidth = _lineWidthForPaper(mm);
    final list = <bp.LineText>[];

    if (template.headerTitle.isNotEmpty) {
      list.add(_textLine(
        template.headerTitle,
        center: true,
        bold: true,
        zoom: template.enlargeHeaderFont ? 2 : 1,
      ));
    }
    final timeStr = Formatters.dateTime(template.effectiveTime);
    list.add(_textLine(timeStr, center: true));
    list.add(_textLine('-' * lineWidth, center: true));

    for (final line in _wrapTextLines(text, lineWidth)) {
      list.add(_textLine(line));
    }

    if (template.footerText.isNotEmpty) {
      list.add(bp.LineText(linefeed: 1));
      list.add(_textLine(template.footerText, center: true));
    }
    list.add(bp.LineText(linefeed: 2));

    try {
      await _printReceiptOnce(list);
      _lastPreview = PrintPreview(
        order: Order(orderNo: 'CUSTOM', totalAmount: 0, totalQuantity: 0),
        shopName: template.headerTitle,
        footer: template.footerText,
        paperWidth: mm,
        text: text,
      );
      _printController.add(_lastPreview!);
      return true;
    } catch (e) {
      print('[Printer] printRawText error: $e');
      return false;
    }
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
    await _ensureReadyToPrint();

    final template = await PrintTemplateService.instance.loadWithDefaults();
    await PrintOptionsService.instance.load();
    await AdvancedSettingsService.instance.load();
    final opts = PrintOptionsService.instance.current;
    final adv = AdvancedSettingsService.instance.current;
    final displayShop = template.headerTitle.isNotEmpty
        ? template.headerTitle
        : (shopName?.trim() ?? '');
    final displayFooter = template.footerText.isNotEmpty
        ? template.footerText
        : (footer?.trim() ?? '');
    final printTime = Formatters.receiptPrintTime(
      orderCreatedAt: order.createdAt,
      templatePrintTime: template.printTime,
      useTemplateTimeOption: adv.printTime,
    );
    final mm = await paperWidth();

    var list = ReceiptBluetoothBuilder.build(
      order: order,
      template: template,
      opts: opts,
      displayShop: displayShop,
      displayFooter: displayFooter,
      printTime: printTime,
      paperWidthMm: mm,
      address: address,
      phone: phone,
    );

    try {
      await _printReceiptOnce(list);

      if (template.printPaymentQr) {
        final qrLines = await _buildPaymentQrLines(template, mm);
        if (qrLines.isNotEmpty) {
          await Future<void>.delayed(const Duration(milliseconds: 800));
          await _printReceiptOnce(qrLines);
        }
      }

      final text = ReceiptTextRenderer.render(
        order,
        template: template.template,
        shopName: displayShop,
        footer: displayFooter,
        address: address,
        phone: phone,
        paperWidth: mm,
        printTime: printTime,
        enlargeHeader: template.enlargeHeaderFont,
        printPaymentQr: template.printPaymentQr,
        hasWechatQr: template.hasWechatQr,
        hasAlipayQr: template.hasAlipayQr,
      );
      _lastPreview = PrintPreview(
        order: order,
        shopName: displayShop,
        footer: displayFooter,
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

  Future<List<bp.LineText>> _buildPaymentQrLines(
    PrintTemplateSettings template,
    int paperWidthMm,
  ) async {
    final list = <bp.LineText>[];

    Future<void> addOne(String? path, String label) async {
      if (path == null || path.isEmpty) return;
      try {
        final file = File(path);
        if (!file.existsSync()) return;
        final raw = file.readAsBytesSync();
        final prepared = ThermalImageUtils.prepareQrForPrint(
          raw,
          paperWidthMm: paperWidthMm,
        );
        if (prepared == null || prepared.isEmpty) return;
        list.add(bp.LineText(linefeed: 1));
        list.add(bp.LineText(
          type: bp.LineText.TYPE_TEXT,
          content: label,
          align: bp.LineText.ALIGN_CENTER,
          linefeed: 1,
        ));
        list.add(bp.LineText(
          type: bp.LineText.TYPE_IMAGE,
          content: base64Encode(prepared),
          align: bp.LineText.ALIGN_CENTER,
          linefeed: 2,
        ));
      } catch (e) {
        print('[Printer] payment qr error ($label): $e');
      }
    }

    await addOne(template.wechatQrPath, '微信收款');
    await addOne(template.alipayQrPath, '支付宝收款');
    if (list.isNotEmpty) {
      list.add(bp.LineText(linefeed: 2));
    }
    return list;
  }
}
