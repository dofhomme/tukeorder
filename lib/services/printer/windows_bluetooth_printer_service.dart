import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:serial_port_win32/serial_port_win32.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:win32/win32.dart' show CBR_9600, NOPARITY, ONESTOPBIT;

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

/// Windows 桌面端蓝牙热敏打印实现 —— 通过标准虚拟 COM 串口落地。
///
/// 工作原理：
/// 用户在「Windows 设置 → 蓝牙和其它设备」配对热敏打印机后，Windows
/// 会自动分配一个**出站 COM 端口**（Outgoing COM port），驱动栈是
/// 系统内置的 Bluetooth SPP（rfcomm.sys）。我们用 Win32 串口 API
/// 直接 [SerialPort.open] 这个 COM 端口写字节，完全绕过 WinRT
/// Bluetooth 自定义 socket 层，OEM 兼容性最好（任何 SPP 打印机都能用）。
///
/// 识别哪个 COM 是蓝牙 SPP 打印机：通过 [PortInfo.hardwareID]，
/// 蓝牙串口的 hardwareID 形如：
///   `BTHENUM\{00001101-0000-1000-8000-00803F9B55FB}_LOCALMFG&0000`
/// 其中 `00001101` 是蓝牙 SPP UUID。
class WindowsBluetoothPrinterService implements PrinterService {
  WindowsBluetoothPrinterService();

  static const _kLastPortName = 'printer.win.last_com';
  static const _kLastFriendlyName = 'printer.win.last_friendly';
  static const _kPaperWidth = 'printer.paper_width';

  /// 蓝牙 SPP 服务 UUID 在 hardwareID 中的特征。
  static final RegExp _bthenumSpp = RegExp(
    r'BTHENUM.*0000?1101[-_]?0000[-_]?1000[-_]?8000[-_]?00805F9B34FB',
    caseSensitive: false,
  );

  final _scanController = StreamController<List<PrinterDevice>>.broadcast();
  final _scanningController = StreamController<bool>.broadcast();
  final _connectionController = StreamController<bool>.broadcast();
  final _printController = StreamController<PrintPreview>.broadcast();

  /// 端口名 (COMx) → PortInfo 的缓存，[connect] 用 [PrinterDevice.address]
  /// (= 端口名) 反查完整信息。
  final Map<String, PortInfo> _knownPorts = {};

  bool _connected = false;
  PrinterDevice? _currentDevice;
  SerialPort? _port;
  PrintPreview? _lastPreview;
  String? _scanHint;

  // 串行化所有串口写操作，避免并发打印互相打断 ESC/POS 字节流。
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

  // ============== 扫描（= 列出所有可用 COM 端口） ==============

  @override
  Future<bool> startScan({
    Duration timeout = const Duration(seconds: 6),
  }) async {
    _scanHint = null;
    _scanningController.add(true);
    try {
      // 异步保护：getPortsWithFullMessages 内部是同步 Win32 调用，
      // 用 compute 不划算（数据量小），直接调即可，但用 try/catch 兜底。
      final infos = _safeListPorts();
      _knownPorts
        ..clear()
        ..addEntries(infos.map((p) => MapEntry(p.portName, p)));

      final devices = infos.map(_toDevice).toList();
      devices.sort((a, b) {
        if (a.isLikelyPrinter != b.isLikelyPrinter) {
          return a.isLikelyPrinter ? -1 : 1;
        }
        return (a.name ?? '').compareTo(b.name ?? '');
      });
      _scanController.add(devices);

      final printerCount = devices.where((d) => d.isLikelyPrinter).length;
      if (devices.isEmpty) {
        _scanHint = '未找到任何串口（COM）。请先在「Windows 设置 → 蓝牙和其它设备」'
            '中配对你的蓝牙热敏打印机，配对后系统会自动分配一个 COM 端口，然后回到本页面点「扫描」刷新。';
      } else if (printerCount == 0) {
        _scanHint = '已检测到 ${devices.length} 个 COM 端口，但未识别到蓝牙打印机。\n'
            '提示：在「设置 → 蓝牙和其它设备 → 更多蓝牙设置 → COM 端口」标签页里，'
            '找到"传出"方向、且对应打印机的端口号，回到本页面手动选择。';
      } else {
        _scanHint = null;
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

  List<PortInfo> _safeListPorts() {
    try {
      return SerialPort.getPortsWithFullMessages();
    } catch (e) {
      if (kDebugMode) debugPrint('[WinPrinter] list ports failed: $e');
      // Fallback：只拿端口名，friendlyName 留空
      try {
        return SerialPort.getAvailablePorts()
            .map((name) => PortInfo(
                  portName: name,
                  friendlyName: name,
                  hardwareID: '',
                  manufactureName: '',
                  deviceInstanceId: '',
                ))
            .toList();
      } catch (e2) {
        if (kDebugMode) debugPrint('[WinPrinter] getAvailablePorts failed: $e2');
        return const [];
      }
    }
  }

  PrinterDevice _toDevice(PortInfo info) {
    // 显示名优先：friendlyName 已包含 "蓝牙链接上的标准串行 (COM3)" 这种信息
    final fname = info.friendlyName.isNotEmpty
        ? info.friendlyName
        : info.portName;
    final isBtSpp = _bthenumSpp.hasMatch(info.hardwareID);
    // 名称关键字匹配（在某些定制驱动下 hardwareID 可能不带 BTHENUM）
    final isPrinterByName = PrinterNameDetector.isLikelyPrinter(fname) ||
        PrinterNameDetector.isLikelyPrinter(info.friendlyName);
    return PrinterDevice(
      name: fname,
      address: info.portName,
      isLikelyPrinter: isBtSpp || isPrinterByName,
    );
  }

  @override
  Future<void> stopScan() async {
    _scanningController.add(false);
  }

  // ============== 连接 / 断开 ==============

  @override
  Future<bool> connect(PrinterDevice device) => _runExclusive(() async {
        final portName = device.address;
        if (portName == null || portName.isEmpty) {
          _scanHint = '端口号无效';
          return false;
        }
        // 同一端口先关后开（防止之前的句柄遗留）
        await _safeClose();
        try {
          // 9600 是最通用的蓝牙 SPP 速率，绝大多数热敏机适用。
          // 实际速率由打印机的蓝牙模块固定，串口波特率对 SPP 虚拟通道
          // 而言只是 host 端形式参数，不会真正影响传输速率。
          final port = SerialPort(
            portName,
            openNow: false,
            BaudRate: CBR_9600,
            ByteSize: 8,
            StopBits: ONESTOPBIT,
            Parity: NOPARITY,
            ReadIntervalTimeout: 100,
            ReadTotalTimeoutConstant: 200,
            ReadTotalTimeoutMultiplier: 0,
          );
          // open() 失败会 throw；成功后 isOpened 为 true
          await port.open();
          if (!port.isOpened) {
            _scanHint = '$portName 打开失败：可能被其他程序占用，'
                '或蓝牙打印机未通电/已断开配对';
            _connected = false;
            _connectionController.add(false);
            return false;
          }
          _port = port;
          _currentDevice = device;
          _connected = true;
          _scanHint = null;
          _connectionController.add(true);
          await _persist(device);
          return true;
        } catch (e) {
          _scanHint = '连接 $portName 失败：${_friendly(e)}\n\n'
              '常见原因：① 该 COM 端口被其他程序占用（关掉串口调试助手等）；'
              '② 蓝牙打印机未开机或已断开；'
              '③ Windows 蓝牙服务异常（重启蓝牙服务后再试）。';
          _connected = false;
          _connectionController.add(false);
          return false;
        }
      });

  Future<void> _safeClose() async {
    final p = _port;
    if (p == null) return;
    try {
      if (p.isOpened) p.close();
    } catch (_) {}
    _port = null;
  }

  @override
  Future<void> disconnect() => _runExclusive(() async {
        await _safeClose();
        _currentDevice = null;
        _connected = false;
        _connectionController.add(false);
      });

  @override
  Future<bool> tryAutoReconnect() async {
    final prefs = await SharedPreferences.getInstance();
    final name = prefs.getString(_kLastPortName);
    final friendly = prefs.getString(_kLastFriendlyName);
    if (name == null || name.isEmpty) return false;
    // 仅当系统当前确实存在这个端口时才尝试，避免无意义的 open 失败
    final exists = _safeListPorts().any((p) => p.portName == name);
    if (!exists) return false;
    return connect(PrinterDevice(name: friendly ?? name, address: name));
  }

  Future<void> _persist(PrinterDevice device) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kLastPortName, device.address ?? '');
    await prefs.setString(_kLastFriendlyName, device.name ?? '');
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
    if (_connected && _port != null && _port!.isOpened) return;
    // 端口意外关闭时尝试重开
    final dev = _currentDevice;
    if (dev != null) {
      final ok = await connect(dev);
      if (ok) return;
    }
    throw StateError('打印机未连接，请到「打印机」页面重新连接 COM 端口');
  }

  /// 写一段字节流到串口。大块数据**分片写入**，避免某些蓝牙模块
  /// 单帧 MTU 限制（典型 RFCOMM MTU = 990 / 1013 字节）丢失数据。
  Future<bool> _sendBytes(Uint8List bytes) async {
    final port = _port;
    if (port == null || !port.isOpened) {
      if (kDebugMode) debugPrint('[WinPrinter] sendBytes: port not open');
      return false;
    }
    if (bytes.isEmpty) return true;
    try {
      const chunkSize = 512;
      var offset = 0;
      while (offset < bytes.length) {
        final end = (offset + chunkSize) > bytes.length
            ? bytes.length
            : offset + chunkSize;
        final chunk = bytes.sublist(offset, end);
        final ok = await port.writeBytesFromUint8List(chunk);
        if (!ok) {
          if (kDebugMode) {
            debugPrint('[WinPrinter] writeBytes returned false @offset=$offset');
          }
          return false;
        }
        // 给蓝牙 SPP 一点喘息空间；某些 OEM 模块连续大量写入会丢包
        if (end < bytes.length) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        offset = end;
      }
      return true;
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
        b.text(_currentDevice?.address ?? '', align: EscAlign.center);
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

  String _friendly(Object e) => e.toString();
}
