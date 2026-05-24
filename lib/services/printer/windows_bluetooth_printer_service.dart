import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_thermal_printer_windows/flutter_thermal_printer_windows.dart'
    as winp;
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/order.dart';
import '../../models/print_template_settings.dart';
import '../../utils/formatters.dart';
import '../../utils/printer_name_detector.dart';
import '../advanced_settings_service.dart';
import '../print_options_service.dart';
import '../print_template_service.dart';
import 'esc_pos_builder.dart';
import 'printer_service.dart';
import 'receipt_bluetooth_builder.dart';
import 'receipt_text_renderer.dart';

/// Windows 桌面端蓝牙热敏打印实现。
///
/// 依赖 `flutter_thermal_printer_windows`（Win32 SPP / Bluetooth Classic），
/// 适用于 GP-58、XP-58、佳博、芯烨等市售经典蓝牙热敏机。
///
/// 关键约束：
/// - 打印机必须先在 **Windows 设置 → 蓝牙** 中完成系统级配对，
///   插件随后才能通过 SPP UUID 发现并连接。
/// - ESC/POS 字节流通过 [EscPosBuilder] / [ReceiptBluetoothBuilder] 生成，
///   与 Android 端 [BluetoothPrinterService] 共用同一套打印模板。
class WindowsBluetoothPrinterService implements PrinterService {
  WindowsBluetoothPrinterService();

  static const _kLastDeviceId = 'printer.win.last_id';
  static const _kLastDeviceName = 'printer.win.last_name';
  static const _kLastDeviceMac = 'printer.win.last_mac';
  static const _kPaperWidth = 'printer.paper_width';

  final winp.ThermalPrinterWindows _api = winp.ThermalPrinterWindows.instance;

  final _scanController = StreamController<List<PrinterDevice>>.broadcast();
  final _scanningController = StreamController<bool>.broadcast();
  final _connectionController = StreamController<bool>.broadcast();
  final _printController = StreamController<PrintPreview>.broadcast();

  /// 缓存最近扫描结果，便于 [connect] 通过 [PrinterDevice.address]（= BT id）
  /// 反查底层 [winp.BluetoothPrinter] 完整对象。
  final Map<String, winp.BluetoothPrinter> _knownPrinters = {};

  bool _connected = false;
  PrinterDevice? _currentDevice;
  winp.BluetoothPrinter? _connectedPrinter;
  PrintPreview? _lastPreview;
  String? _scanHint;
  StreamSubscription<winp.ConnectionState>? _stateSub;

  // 串行化所有蓝牙写操作，避免并发 connect/print 互相打断 ESC/POS 字节流。
  Future<void> _opChain = Future<void>.value();
  Future<T> _runExclusive<T>(Future<T> Function() task) {
    final completer = Completer<T>();
    _opChain = _opChain.then((_) async {
      try {
        completer.complete(await task());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  @override
  String? get scanHint => _scanHint;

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
  bool get isDemoMode => false;

  @override
  PrintPreview? get lastPreview => _lastPreview;

  @override
  Stream<PrintPreview> get printStream => _printController.stream;

  // ============== 扫描 ==============

  @override
  Future<bool> startScan({
    Duration timeout = const Duration(seconds: 12),
  }) async {
    _scanHint = null;
    _scanningController.add(true);
    try {
      // 先优先列出系统已配对设备（多数用户期望的体验是「我在 Windows 设置
      // 里配对过了，App 里直接看到」），再追加附近未配对的发现结果。
      final paired = await _safePaired();
      final discovered = await _safeScan(timeout);

      final merged = <String, winp.BluetoothPrinter>{};
      for (final p in paired) {
        merged[p.id] = p;
      }
      for (final p in discovered) {
        merged.putIfAbsent(p.id, () => p);
      }
      _knownPrinters
        ..clear()
        ..addAll(merged);

      final devices = merged.values
          .map((p) => PrinterDevice(
                name: p.name.isNotEmpty ? p.name : p.macAddress,
                address: p.id,
                isLikelyPrinter: PrinterNameDetector.isLikelyPrinter(p.name),
              ))
          .toList();
      devices.sort((a, b) {
        if (a.isLikelyPrinter != b.isLikelyPrinter) {
          return a.isLikelyPrinter ? -1 : 1;
        }
        return (a.name ?? '').compareTo(b.name ?? '');
      });
      _scanController.add(devices);
      final printerCount = devices.where((d) => d.isLikelyPrinter).length;
      if (devices.isEmpty) {
        _scanHint =
            '未找到蓝牙热敏打印机。请先在「Windows 设置 → 蓝牙和其它设备」中配对，'
            '然后回到本页面点「扫描」刷新。';
      } else if (printerCount == 0) {
        _scanHint = '已配对 ${devices.length} 个设备但未识别到打印机。'
            '若型号特殊可直接选中尝试连接，或在 Windows 设置中重新配对。';
      }
      _scanningController.add(false);
      return true;
    } catch (e) {
      _scanHint = '扫描失败：${_friendly(e)}';
      _scanController.add(const []);
      _scanningController.add(false);
      return false;
    }
  }

  Future<List<winp.BluetoothPrinter>> _safePaired() async {
    try {
      return await _api.getPairedPrinters();
    } catch (e) {
      if (kDebugMode) debugPrint('[WinPrinter] paired failed: $e');
      return const [];
    }
  }

  Future<List<winp.BluetoothPrinter>> _safeScan(Duration timeout) async {
    try {
      return await _api.scanForPrinters(timeout: timeout);
    } catch (e) {
      if (kDebugMode) debugPrint('[WinPrinter] scan failed: $e');
      return const [];
    }
  }

  @override
  Future<void> stopScan() async {
    // 当前插件不暴露中止扫描接口，只更新 UI 状态。
    _scanningController.add(false);
  }

  // ============== 连接 / 断开 ==============

  @override
  Future<bool> connect(PrinterDevice device) => _runExclusive(() async {
        final id = device.address;
        if (id == null || id.isEmpty) {
          _scanHint = '设备 ID 无效';
          return false;
        }
        var printer = _knownPrinters[id];
        printer ??= await _resolvePrinter(id);
        if (printer == null) {
          _scanHint = '未找到该设备，请先扫描或在 Windows 设置中配对';
          return false;
        }
        try {
          if (!printer.isPaired) {
            await _api.pairPrinter(printer);
          }
          await _api.connect(printer);
          await _bindCurrent(device, printer);
          return true;
        } on winp.ThermalPrinterException catch (e) {
          _scanHint = '连接失败：${e.message}';
          _connected = false;
          _connectionController.add(false);
          return false;
        } catch (e) {
          _scanHint = '连接异常：${_friendly(e)}';
          _connected = false;
          _connectionController.add(false);
          return false;
        }
      });

  Future<void> _bindCurrent(
    PrinterDevice device,
    winp.BluetoothPrinter printer,
  ) async {
    _connectedPrinter = printer;
    _currentDevice = device.copyWith(
      name: printer.name.isNotEmpty ? printer.name : device.name,
    );
    _connected = true;
    _scanHint = null;
    _connectionController.add(true);
    await _persistDevice(printer);
    _watchConnectionState(printer);
  }

  Future<winp.BluetoothPrinter?> _resolvePrinter(String id) async {
    final paired = await _safePaired();
    for (final p in paired) {
      _knownPrinters[p.id] = p;
      if (p.id == id) return p;
    }
    return null;
  }

  void _watchConnectionState(winp.BluetoothPrinter printer) {
    _stateSub?.cancel();
    try {
      _stateSub = _api.getConnectionStateStream(printer).listen((state) {
        final connected = state == winp.ConnectionState.connected;
        if (connected != _connected) {
          _connected = connected;
          _connectionController.add(connected);
        }
      }, onError: (Object e) {
        if (kDebugMode) debugPrint('[WinPrinter] state stream error: $e');
      });
    } catch (e) {
      if (kDebugMode) debugPrint('[WinPrinter] watch failed: $e');
    }
  }

  @override
  Future<void> disconnect() => _runExclusive(() async {
        await _stateSub?.cancel();
        _stateSub = null;
        final p = _connectedPrinter;
        if (p != null) {
          try {
            await _api.disconnect(p);
          } catch (_) {}
        }
        _connectedPrinter = null;
        _currentDevice = null;
        _connected = false;
        _connectionController.add(false);
      });

  @override
  Future<bool> tryAutoReconnect() async {
    final prefs = await SharedPreferences.getInstance();
    final id = prefs.getString(_kLastDeviceId);
    final name = prefs.getString(_kLastDeviceName);
    if (id == null || id.isEmpty) return false;
    final printer = await _resolvePrinter(id);
    if (printer == null) return false;
    return connect(PrinterDevice(name: name ?? printer.name, address: id));
  }

  Future<void> _persistDevice(winp.BluetoothPrinter printer) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kLastDeviceId, printer.id);
    await prefs.setString(_kLastDeviceName, printer.name);
    await prefs.setString(_kLastDeviceMac, printer.macAddress);
  }

  // ============== 纸宽 ==============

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

  Future<void> _ensureReady() async {
    if (_connected && _connectedPrinter != null) return;
    if (_connectedPrinter != null) {
      try {
        await _api.connect(_connectedPrinter!);
        _connected = true;
        _connectionController.add(true);
        return;
      } catch (_) {}
    }
    throw StateError('打印机未连接，请到「打印机」页面重新连接');
  }

  Future<bool> _sendBytes(Uint8List bytes) async {
    final printer = _connectedPrinter;
    if (printer == null) return false;
    try {
      await _api.printRawBytes(printer, bytes);
      return true;
    } on winp.ThermalPrinterException catch (e) {
      if (kDebugMode) debugPrint('[WinPrinter] sendBytes failed: ${e.message}');
      return false;
    } catch (e) {
      if (kDebugMode) debugPrint('[WinPrinter] sendBytes error: $e');
      return false;
    }
  }

  @override
  Future<void> printSelfTest() => _runExclusive(() async {
        await _ensureReady();
        final mm = await paperWidth();
        final b = EscPosBuilder(paperWidthMm: mm);
        b.text('图可开单打印', align: EscAlign.center, bold: true, zoom: 2);
        b.text('Windows 端测试页', align: EscAlign.center, bold: true);
        b.divider();
        b.text(Formatters.dateTime(DateTime.now()), align: EscAlign.center);
        b.text('纸宽: ${mm}mm', align: EscAlign.center);
        b.text(_connectedPrinter?.name ?? '', align: EscAlign.center);
        b.divider();
        b.text('中文测试：欢迎使用图可开单！', align: EscAlign.center);
        b.text('英数测试：ABCDEFG 1234567890', align: EscAlign.center);
        b.text('符号测试：¥ ★ ✓ ※', align: EscAlign.center);
        b.feedAndFinish();
        await _sendBytes(b.build());
      });

  @override
  Future<bool> printRawText(String text) => _runExclusive(() async {
        if (text.trim().isEmpty) return false;
        await _ensureReady();
        final template =
            await PrintTemplateService.instance.loadWithDefaults();
        final mm = await paperWidth();
        final b = EscPosBuilder(paperWidthMm: mm);
        if (template.headerTitle.isNotEmpty) {
          b.text(
            template.headerTitle,
            align: EscAlign.center,
            bold: true,
            zoom: template.enlargeHeaderFont ? 2 : 1,
          );
        }
        b.text(Formatters.dateTime(template.effectiveTime),
            align: EscAlign.center);
        b.divider();
        b.textBlock(text);
        if (template.footerText.isNotEmpty) {
          b.linefeed();
          b.text(template.footerText, align: EscAlign.center);
        }
        b.feedAndFinish();

        final ok = await _sendBytes(b.build());
        if (!ok) return false;
        _lastPreview = PrintPreview(
          order: Order(orderNo: 'CUSTOM', totalAmount: 0, totalQuantity: 0),
          shopName: template.headerTitle,
          footer: template.footerText,
          paperWidth: mm,
          text: text,
        );
        _printController.add(_lastPreview!);
        return true;
      });

  @override
  Future<bool> printOrder(
    Order order, {
    String? shopName,
    String? footer,
    String? logoPath,
    String? address,
    String? phone,
  }) =>
      _runExclusive(() async {
        await _ensureReady();

        final template =
            await PrintTemplateService.instance.loadWithDefaults();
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

        final receiptBytes = ReceiptBluetoothBuilder.build(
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

        final ok = await _sendBytes(receiptBytes);
        if (!ok) return false;

        if (template.printPaymentQr) {
          final qrBytes = await _buildPaymentQrBytes(template, mm);
          if (qrBytes.isNotEmpty) {
            await Future<void>.delayed(const Duration(milliseconds: 200));
            await _sendBytes(qrBytes);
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
      });

  Future<Uint8List> _buildPaymentQrBytes(
    PrintTemplateSettings template,
    int paperWidthMm,
  ) async {
    final b = EscPosBuilder(paperWidthMm: paperWidthMm);
    var added = false;

    void addOne(String? path, String label) {
      if (path == null || path.isEmpty) return;
      final file = File(path);
      if (!file.existsSync()) return;
      try {
        final raw = file.readAsBytesSync();
        final decoded = img.decodeImage(raw);
        if (decoded == null) return;
        final target = paperWidthMm >= 80 ? 320 : 240;
        final resized = img.copyResize(
          decoded,
          width: target,
          height: target,
          interpolation: img.Interpolation.average,
        );
        b.linefeed();
        b.text(label, align: EscAlign.center, bold: true);
        b.image(resized);
        added = true;
      } catch (e) {
        if (kDebugMode) debugPrint('[WinPrinter] qr ($label) error: $e');
      }
    }

    addOne(template.wechatQrPath, '微信收款');
    addOne(template.alipayQrPath, '支付宝收款');
    if (added) {
      b.feedAndFinish();
      return b.build();
    }
    return Uint8List(0);
  }

  String _friendly(Object e) {
    if (e is winp.ThermalPrinterException) return e.message;
    return e.toString();
  }
}
