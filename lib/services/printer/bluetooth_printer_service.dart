import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/order.dart';
import '../../models/print_template_settings.dart';
import '../../utils/formatters.dart';
import '../../utils/permission_helper.dart';
import '../../utils/printer_name_detector.dart';
import '../advanced_settings_service.dart';
import '../print_options_service.dart';
import '../print_template_service.dart';
import 'esc_pos_builder.dart';
import 'esc_pos_compat.dart';
import 'printer_service.dart';
import 'receipt_bluetooth_builder.dart';
import 'receipt_text_renderer.dart';

/// 真实蓝牙热敏打印（Android / iOS）。
///
/// 直接调 `print_bluetooth_thermal` 写 ESC/POS 原始字节，
/// 配合自家 [EscPosBuilder] 完成 GBK 中文输出。
class BluetoothPrinterService implements PrinterService {
  BluetoothPrinterService();

  static const _kLastDeviceAddress = 'printer.last_address';
  static const _kLastDeviceName = 'printer.last_name';
  static const _kPaperWidth = 'printer.paper_width';

  // 蓝牙 SPP 单包写入上限（不同机型 20~512），分块发送保证可靠。
  static const _kChunkBytes = 128;

  final _scanController = StreamController<List<PrinterDevice>>.broadcast();
  final _scanningController = StreamController<bool>.broadcast();
  final _connectionController = StreamController<bool>.broadcast();
  final _printController = StreamController<PrintPreview>.broadcast();

  bool _connected = false;
  PrinterDevice? _currentDevice;
  PrintPreview? _lastPreview;
  String? _scanHint;
  bool _scanning = false;
  List<PrinterDevice> _lastScanResults = const [];
  Timer? _connWatch;
  bool _watchChecking = false;

  // 串行化所有蓝牙写操作（connect/disconnect/print），
  // 防止打印中途被「连接/断开/测试页」打断造成 ESC/POS 字节流交错乱码。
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
  List<PrinterDevice> get lastScanResults =>
      List<PrinterDevice>.unmodifiable(_lastScanResults);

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

  // ============== 扫描 / 连接 ==============

  @override
  Future<bool> startScan({Duration timeout = const Duration(seconds: 12)}) async {
    _scanHint = null;
    _scanningController.add(true);
    _scanning = true;

    final perm = await PermissionHelper.requestBluetoothPermissions();
    if (!perm) {
      _scanHint = '未获得蓝牙权限。请到 设置→应用→图可开单打印→权限，打开「附近设备/蓝牙」'
          '（Android 11 及以下还需定位权限）';
      _lastScanResults = const [];
      _scanController.add(const []);
      _scanningController.add(false);
      _scanning = false;
      return false;
    }
    try {
      final ok = await PrintBluetoothThermal.bluetoothEnabled;
      if (!ok) {
        _scanHint = '请先打开手机蓝牙开关';
        _scanController.add(const []);
        _scanningController.add(false);
        _scanning = false;
        return false;
      }
      final list = await PrintBluetoothThermal.pairedBluetooths;
      final mapped = list
          .map((d) => PrinterDevice(
                name: d.name,
                address: d.macAdress,
                isLikelyPrinter: PrinterNameDetector.isLikelyPrinter(d.name),
              ))
          .toList();
      // 真打印机置顶；其它已配对设备（耳机/键盘/手环…）排后面但仍保留，
      // 避免冷门型号被误过滤导致用户找不到设备。
      mapped.sort((a, b) {
        if (a.isLikelyPrinter != b.isLikelyPrinter) {
          return a.isLikelyPrinter ? -1 : 1;
        }
        return (a.name ?? '').compareTo(b.name ?? '');
      });
      _lastScanResults = mapped;
      _scanController.add(mapped);
      final printerCount = mapped.where((d) => d.isLikelyPrinter).length;
      if (mapped.isEmpty) {
        _scanHint = '未找到已配对的蓝牙设备。\n\n'
            '请先到「手机设置 → 蓝牙」搜索并配对打印机'
            '（PIN 常见 0000 / 1234），再回这里点刷新。\n\n'
            'B 系列便携机（如 B11 / B16 / B21）出厂蓝牙广播名常为型号字符串或'
            'MAC 后 4 位，请耐心在系统蓝牙列表中查找。';
      } else if (printerCount == 0) {
        _scanHint = '已配对 ${mapped.length} 个设备但未自动识别到打印机。\n\n'
            '可直接从列表中选中目标打印机后点「连接」——本 App 不会因型号陌生'
            '而拒绝连接；若打印机完全不在列表中，请回到「手机设置 → 蓝牙」配对它。';
      } else {
        _scanHint = null;
      }
      _scanningController.add(false);
      _scanning = false;
      return true;
    } catch (e) {
      _scanHint = '扫描失败: $e';
      _lastScanResults = const [];
      _scanController.add(const []);
      _scanningController.add(false);
      _scanning = false;
      return false;
    }
  }

  @override
  Future<void> stopScan() async {
    if (_scanning) {
      _scanning = false;
      _scanningController.add(false);
    }
  }

  @override
  Future<bool> connect(PrinterDevice device) => _runExclusive(() async {
        final addr = device.address;
        if (addr == null || addr.isEmpty) {
          _scanHint = '设备地址无效';
          return false;
        }
        try {
          // 先断开旧连接，防止系统层面残留
          try {
            await PrintBluetoothThermal.disconnect;
          } catch (_) {}

          final ok =
              await PrintBluetoothThermal.connect(macPrinterAddress: addr);
          if (ok) {
            _connected = true;
            _currentDevice = device;
            await _persistDevice(device);
            _connectionController.add(true);
            _scanHint = null;
            _startConnectionWatch();
            return true;
          }
          _scanHint = '连接失败。请确认：①已在系统蓝牙里配对 ②打印机已开机有纸 ③距离较近';
          _connected = false;
          _connectionController.add(false);
          return false;
        } catch (e) {
          _scanHint = '连接异常: $e';
          _connected = false;
          _connectionController.add(false);
          return false;
        }
      });

  void _startConnectionWatch() {
    _connWatch?.cancel();
    _connWatch = Timer.periodic(const Duration(seconds: 5), (_) async {
      // 避免上次检查未结束、定时器又触发新一次，造成两路并发查询蓝牙状态
      if (_watchChecking) return;
      _watchChecking = true;
      try {
        final ok = await PrintBluetoothThermal.connectionStatus;
        if (ok != _connected) {
          _connected = ok;
          _connectionController.add(ok);
        }
        if (!ok) {
          _connWatch?.cancel();
          _connWatch = null;
        }
      } catch (_) {
        // ignore: 蓝牙状态查询失败不影响业务
      } finally {
        _watchChecking = false;
      }
    });
  }

  @override
  Future<void> disconnect() => _runExclusive(() async {
        _connWatch?.cancel();
        _connWatch = null;
        try {
          await PrintBluetoothThermal.disconnect;
        } catch (_) {}
        _currentDevice = null;
        _connected = false;
        _connectionController.add(false);
      });

  @override
  Future<bool> tryAutoReconnect() async {
    final prefs = await SharedPreferences.getInstance();
    final addr = prefs.getString(_kLastDeviceAddress);
    final name = prefs.getString(_kLastDeviceName);
    if (addr == null || addr.isEmpty) return false;
    final ok = await PermissionHelper.requestBluetoothPermissions();
    if (!ok) return false;
    return connect(PrinterDevice(name: name, address: addr));
  }

  @override
  Future<bool> autoConnectBestPort() => tryAutoReconnect();

  Future<void> _persistDevice(PrinterDevice device) async {
    final prefs = await SharedPreferences.getInstance();
    if (device.address != null) {
      await prefs.setString(_kLastDeviceAddress, device.address!);
    }
    await prefs.setString(_kLastDeviceName, device.name ?? '');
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

  // ============== 打印核心 ==============

  Future<void> _ensureReady() async {
    final ok = await PrintBluetoothThermal.connectionStatus;
    if (ok) {
      if (!_connected) {
        _connected = true;
        _connectionController.add(true);
      }
      return;
    }
    if (_currentDevice != null) {
      final reconnected = await connect(_currentDevice!);
      if (reconnected) return;
    }
    _connected = false;
    _connectionController.add(false);
    throw StateError('打印机未连接，请到「打印机」页面重新连接');
  }

  /// 分块写入 + [EscPosCompat] 唤醒头，避免蓝牙缓冲溢出。
  Future<bool> _writeBytes(List<int> data) async {
    if (data.isEmpty) return true;
    final payload = EscPosCompat.prepareForSend(Uint8List.fromList(data));
    for (var i = 0; i < payload.length; i += _kChunkBytes) {
      final end = i + _kChunkBytes < payload.length
          ? i + _kChunkBytes
          : payload.length;
      final chunk = payload.sublist(i, end);
      final ok = await PrintBluetoothThermal.writeBytes(chunk);
      if (!ok) return false;
      if (end < payload.length) {
        await Future<void>.delayed(const Duration(milliseconds: 40));
      }
    }
    await Future<void>.delayed(const Duration(milliseconds: 120));
    return true;
  }

  @override
  Future<void> printSelfTest() => _runExclusive(() async {
        await _ensureReady();
        final mm = await paperWidth();
        final b = EscPosBuilder(paperWidthMm: mm);
        b.text('图可开单打印', align: EscAlign.center, bold: true, zoom: 2);
        b.text('打印机测试页', align: EscAlign.center, bold: true);
        b.divider();
        b.text(Formatters.dateTime(DateTime.now()), align: EscAlign.center);
        b.text('纸宽: ${mm}mm', align: EscAlign.center);
        b.divider();
        b.text('中文测试：欢迎使用图可开单！', align: EscAlign.center);
        b.text('英数测试：ABCDEFG 1234567890', align: EscAlign.center);
        b.text('符号测试：¥ ★ ✓ ※', align: EscAlign.center);
        b.feedAndFinish();
        await _writeBytes(b.build());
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

        try {
          final ok = await _writeBytes(b.build());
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
        } catch (e) {
          if (kDebugMode) {
            debugPrint('[Printer] printRawText error: $e');
          }
          return false;
        }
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

        try {
          final ok = await _writeBytes(receiptBytes);
          if (!ok) return false;

          if (template.printPaymentQr) {
            final qrBytes = await _buildPaymentQrBytes(template, mm);
            if (qrBytes.isNotEmpty) {
              await Future<void>.delayed(const Duration(milliseconds: 200));
              await _writeBytes(qrBytes);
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
          if (kDebugMode) {
            debugPrint('[Printer] print error: $e');
          }
          return false;
        }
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
        // 控制收款码大小，58mm 约 240px，80mm 约 320px
        final target = paperWidthMm >= 80 ? 320 : 240;
        final resized = img.copyResize(decoded,
            width: target, height: target, interpolation: img.Interpolation.average);
        b.linefeed();
        b.text(label, align: EscAlign.center, bold: true);
        b.image(resized);
        added = true;
      } catch (e) {
        if (kDebugMode) {
          debugPrint('[Printer] payment qr error ($label): $e');
        }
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
}
