import 'dart:async';
import 'dart:io';
import 'dart:math' show min;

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
/// 协议：经典蓝牙 SPP（UUID 00001101-…），应用层 ESC/POS + GBK 字节流。
class BluetoothPrinterService implements PrinterService {
  BluetoothPrinterService();

  static const _kLastDeviceAddress = 'printer.last_address';
  static const _kLastDeviceName = 'printer.last_name';
  static const _kPaperWidth = 'printer.paper_width';

  /// 便携热敏蓝牙模块缓冲常 ≤128 字节；64 字节 + 间隔更不易中途停纸。
  static const _kChannelChunkBytes = 64;
  static const _interChunkDelay = Duration(milliseconds: 55);
  static const _postHeaderDelay = Duration(milliseconds: 200);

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
  Future<bool> refreshConnectionStatus() => _runExclusive(() async {
        try {
          final pluginOk = await PrintBluetoothThermal.connectionStatus;
          if (_connected && !pluginOk) {
            _connected = false;
            _connectionController.add(false);
            return false;
          }
          if (!_connected && pluginOk && _currentDevice != null) {
            _connected = true;
            _connectionController.add(true);
            _startConnectionWatch();
            return true;
          }
          if (!_connected && pluginOk && _currentDevice == null) {
            return tryAutoReconnect();
          }
          return _connected;
        } catch (_) {
          if (_connected) {
            _connected = false;
            _connectionController.add(false);
          }
          return false;
        }
      });

  @override
  PrinterDevice? get currentDevice => _currentDevice;

  @override
  bool get isDemoMode => false;

  @override
  PrintPreview? get lastPreview => _lastPreview;

  @override
  Stream<PrintPreview> get printStream => _printController.stream;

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
            '若打印机（如 B11-01000139）只在「可用设备」里、不在「已配对的设备」里，'
            '请先在手机「设置 → 蓝牙」点该设备完成配对（PIN 常见 0000 / 1234），'
            '配对成功后会出现在本页列表，再点「连接」。';
      } else if (printerCount == 0) {
        _scanHint = '已配对 ${mapped.length} 个设备但未自动识别到打印机。\n\n'
            '请从列表选中打印机后点「连接」。';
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
  Future<bool> connect(
    PrinterDevice device, {
    bool verifyChannel = true,
  }) =>
      _runExclusive(() async {
        final addr = device.address?.trim();
        if (addr == null || addr.isEmpty) {
          _scanHint = '设备地址无效';
          return false;
        }
        try {
          try {
            await PrintBluetoothThermal.disconnect;
          } catch (_) {}
          _connected = false;
          _connectionController.add(false);

          final ok =
              await PrintBluetoothThermal.connect(macPrinterAddress: addr);
          if (!ok) {
            _scanHint = '连接失败。请确认：\n'
                '① 手机「设置→蓝牙」已配对打印机\n'
                '② 打印机已开机；若电脑已连接，请先断开电脑蓝牙\n'
                '③ 已授予蓝牙/附近设备权限';
            return false;
          }

          if (verifyChannel) {
            final probeOk =
                await _writeBytesRaw(EscPosCompat.channelProbe(), paced: false);
            if (!probeOk) {
              _scanHint = '蓝牙已配对但数据通道未就绪，请断开重连或重启打印机';
              try {
                await PrintBluetoothThermal.disconnect;
              } catch (_) {}
              _connected = false;
              _connectionController.add(false);
              return false;
            }
          }

          _connected = true;
          _currentDevice = device;
          await _persistDevice(device);
          _connectionController.add(true);
          _scanHint = null;
          _startConnectionWatch();
          return true;
        } catch (e) {
          _scanHint = '连接异常: $e';
          _connected = false;
          _connectionController.add(false);
          return false;
        }
      });

  void _startConnectionWatch() {
    _connWatch?.cancel();
    _connWatch = Timer.periodic(const Duration(seconds: 8), (_) async {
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

  @override
  Future<bool> quickReconnectLastPort() => tryAutoReconnect();

  Future<void> _persistDevice(PrinterDevice device) async {
    final prefs = await SharedPreferences.getInstance();
    if (device.address != null) {
      await prefs.setString(_kLastDeviceAddress, device.address!);
    }
    await prefs.setString(_kLastDeviceName, device.name ?? '');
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

  Future<void> _ensureReady() async {
    if (_connected && _currentDevice != null) {
      final ok = await PrintBluetoothThermal.connectionStatus;
      if (ok) return;
      final dev = _currentDevice!;
      _connected = false;
      final re = await connect(dev, verifyChannel: false);
      if (re) return;
    } else if (_currentDevice != null) {
      final re = await connect(_currentDevice!, verifyChannel: false);
      if (re) return;
    }
    _connected = false;
    _connectionController.add(false);
    throw StateError('打印机未连接，请到「打印机」页面重新连接');
  }

  Future<bool> _writeBytesRaw(
    Uint8List payload, {
    bool paced = true,
  }) async {
    if (payload.isEmpty) return true;

    Future<bool> sendPass(Uint8List data) async {
      for (var offset = 0; offset < data.length; offset += _kChannelChunkBytes) {
        final end = min(offset + _kChannelChunkBytes, data.length);
        final chunk = data.sublist(offset, end);
        final ok = await PrintBluetoothThermal.writeBytes(chunk);
        if (!ok) return false;
        if (paced && end < data.length) {
          await Future<void>.delayed(_interChunkDelay);
        }
      }
      return true;
    }

    if (!paced || payload.length <= _kChannelChunkBytes) {
      final ok = await sendPass(payload);
      if (ok && paced) {
        await Future<void>.delayed(const Duration(milliseconds: 120));
      }
      return ok;
    }

    final headEnd = min(_kChannelChunkBytes, payload.length);
    if (!await sendPass(payload.sublist(0, headEnd))) return false;
    await Future<void>.delayed(_postHeaderDelay);
    if (!await sendPass(payload.sublist(headEnd))) return false;
    await Future<void>.delayed(const Duration(milliseconds: 120));
    return true;
  }

  /// ESC/POS 原始字节写入；失败时尝试重连一次。
  Future<bool> _writeBytes(List<int> data) async {
    if (data.isEmpty) return true;
    final payload = EscPosCompat.prepareForSend(Uint8List.fromList(data));

    var ok = await _writeBytesRaw(payload);
    if (ok) return true;

    if (_currentDevice != null) {
      if (kDebugMode) {
        debugPrint('[Printer] write failed, reconnecting…');
      }
      final re = await connect(_currentDevice!, verifyChannel: false);
      if (re) {
        ok = await _writeBytesRaw(payload);
      }
    }
    return ok;
  }

  @override
  Future<void> printSelfTest() => _runExclusive(() async {
        await _ensureReady();
        final asciiOk =
            await _writeBytes(EscPosCompat.standardEscPosHelloTest);
        if (!asciiOk) {
          throw StateError(
            '数据发送失败。请确认：\n'
            '① 打印机已开机有纸\n'
            '② 手机仅连接打印机（电脑请先断开蓝牙）\n'
            '③ 在打印机页重新点「连接」',
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 300));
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
        b.feedAndFinish(feedLines: 4);
        final fullOk = await _writeBytes(
          EscPosCompat.ensureTrailingFinish(b.build()),
        );
        if (!fullOk) {
          throw StateError('中文测试页发送失败，若已打出 Hello 说明连接正常，可能是编码/机型兼容问题');
        }
      });

  @override
  Future<bool> printRawText(String text) => _runExclusive(() async {
        if (text.trim().isEmpty) return false;
        await _ensureReady();

        final hexPayload = EscPosCompat.tryParseHexEscPos(text);
        if (hexPayload != null) {
          return _writeBytes(EscPosCompat.ensureTrailingFinish(hexPayload));
        }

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
        b.feedAndFinish(feedLines: 4);

        try {
          return await _writeBytes(
            EscPosCompat.ensureTrailingFinish(b.build()),
          );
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
          printMode: opts.printMode,
          printMissingCorrection: opts.printMissingCorrection,
          address: address,
          phone: phone,
        );

        try {
          final segments = <Uint8List>[receiptBytes];
          if (template.printPaymentQr) {
            final qrBytes = await _buildPaymentQrBytes(template, mm);
            if (qrBytes.isNotEmpty) segments.add(qrBytes);
          }
          final payload = EscPosCompat.mergePrintJob(segments);
          final ok = await _writeBytes(payload);
          if (!ok) return false;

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
    final opts = PrintOptionsService.instance.current;
    final b = EscPosBuilder(
      paperWidthMm: paperWidthMm,
      printMode: opts.printMode,
      extraLineFeedsPerText: opts.printMissingCorrection,
    );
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
      b.linefeed(2);
      return b.build();
    }
    return Uint8List(0);
  }
}
