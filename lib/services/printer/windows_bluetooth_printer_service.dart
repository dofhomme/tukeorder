import 'dart:async';
import 'dart:io';
import 'dart:math' show min;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:serial_port_win32/serial_port_win32.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:win32/win32.dart'
    show
        CBR_115200,
        CBR_19200,
        CBR_38400,
        CBR_57600,
        CBR_9600,
        NOPARITY,
        ONESTOPBIT;

import '../../models/order.dart';
import '../../models/print_template_settings.dart';
import '../../utils/formatters.dart';
import '../../utils/printer_name_detector.dart';
import '../advanced_settings_service.dart';
import '../print_options_service.dart';
import '../print_template_service.dart';
import 'esc_pos_builder.dart';
import 'esc_pos_compat.dart';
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
  static const _kLastGoodPort = 'printer.win.last_good_com';
  static const _kPaperWidth = 'printer.paper_width';
  static const _kBaudPrefix = 'printer.win.baud.';

  /// 市面热敏机蓝牙模块常见串口速率（9600 最常见，优先尝试）。
  static const List<int> _baudCandidates = [
    CBR_9600,
    CBR_115200,
    CBR_57600,
    CBR_19200,
    CBR_38400,
  ];

  /// 单块写入上限（便携蓝牙模块缓冲小，64 字节更稳）。
  static const _kWriteChunkBytes = 64;
  static const _interChunkDelay = Duration(milliseconds: 55);
  static const _postHeaderDelay = Duration(milliseconds: 200);

  /// 蓝牙 SPP 服务 UUID 在 hardwareID 中的特征（00001101 = RFCOMM 串口）。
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
  int? _activeBaud;
  PrintPreview? _lastPreview;
  String? _scanHint;
  List<PrinterDevice> _lastScanResults = const [];

  @override
  List<PrinterDevice> get lastScanResults =>
      List<PrinterDevice>.unmodifiable(_lastScanResults);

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
  Future<bool> refreshConnectionStatus() async {
    final portUp = _port != null && _port!.isOpened;
    final ok = _connected &&
        portUp &&
        _currentDevice != null &&
        _currentDevice!.isOutgoingCom != false;
    if (_connected && !ok) {
      _connected = false;
      _connectionController.add(false);
    }
    return ok;
  }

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

      final devices = _buildSortedDevices(infos);
      _lastScanResults = devices;
      _scanController.add(devices);

      final printerCount =
          devices.where((d) => d.isLikelyPrinter && d.isOutgoingCom != false).length;
      if (devices.isEmpty) {
        _scanHint = '未找到任何串口（COM）。请先在「Windows 设置 → 蓝牙和其它设备」'
            '中配对你的蓝牙热敏打印机，配对后系统会自动分配 COM 端口，然后回到本页面刷新。';
      } else if (printerCount == 0 &&
          devices.every((d) => d.isOutgoingCom == false)) {
        _scanHint = '只检测到「传入」COM 端口，无法自动打印。\n'
            '请在「设备和打印机」里为打印机开启 Serial Port (SPP) 传出服务，'
            '或点下方蓝色帮助卡片查看步骤。';
      } else if (printerCount == 0) {
        _scanHint = '已检测到 ${devices.length} 个 COM 端口，将尝试自动连接可打印端口。';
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

  /// 判断是否为 **传出（Outgoing）** COM——只有传出端口才能向打印机发数据。
  static bool _isOutgoingPort(PortInfo info) {
    final name = info.friendlyName;
    final id = '${info.hardwareID} ${info.deviceInstanceId}'.toUpperCase();
    if (RegExp(r'传出|出站|Outgoing', caseSensitive: false).hasMatch(name)) {
      return true;
    }
    if (RegExp(r'传入|进站|Incoming', caseSensitive: false).hasMatch(name)) {
      return false;
    }
    // Windows 常见规律：传出端口 hardwareID 含 LOCALMFG&0002 或 _C00000000
    if (id.contains('_C00000000')) return true;
    if (RegExp(r'LOCALMFG&0002', caseSensitive: false).hasMatch(id)) {
      return true;
    }
    return false;
  }

  static bool _isIncomingPort(PortInfo info) {
    final name = info.friendlyName;
    final id = '${info.hardwareID} ${info.deviceInstanceId}'.toUpperCase();
    if (RegExp(r'传入|进站|Incoming', caseSensitive: false).hasMatch(name)) {
      return true;
    }
    if (RegExp(r'LOCALMFG&0000', caseSensitive: false).hasMatch(id) &&
        !id.contains('_C00000000') &&
        !RegExp(r'LOCALMFG&0002', caseSensitive: false).hasMatch(id)) {
      return true;
    }
    return false;
  }

  PrinterDevice _toDevice(PortInfo info) {
    final fname = info.friendlyName.isNotEmpty
        ? info.friendlyName
        : info.portName;
    final isBtSpp = _bthenumSpp.hasMatch(info.hardwareID);
    final outgoing = _isOutgoingPort(info);
    final incoming = _isIncomingPort(info);
    final isPrinterByName = PrinterNameDetector.isLikelyPrinter(fname) ||
        PrinterNameDetector.isLikelyPrinter(info.friendlyName);
    // 推荐打印：蓝牙 SPP 且明确为传出；若仅能判 incoming 则绝不标为推荐
    final recommendPrint = isBtSpp && outgoing && !incoming;
    final maybePrint =
        isBtSpp && !incoming && !outgoing; // 方向未知时仍允许用户尝试
    return PrinterDevice(
      name: fname,
      address: info.portName,
      isLikelyPrinter: incoming
          ? false
          : (recommendPrint || maybePrint || isPrinterByName),
      isOutgoingCom: outgoing ? true : (incoming ? false : null),
    );
  }

  List<PrinterDevice> _buildSortedDevices(List<PortInfo> infos) {
    final devices = infos.map(_toDevice).toList();
    devices.sort((a, b) {
      final aOut = a.isOutgoingCom == true;
      final bOut = b.isOutgoingCom == true;
      if (aOut != bOut) return aOut ? -1 : 1;
      if (a.isLikelyPrinter != b.isLikelyPrinter) {
        return a.isLikelyPrinter ? -1 : 1;
      }
      return (a.name ?? '').compareTo(b.name ?? '');
    });
    return devices;
  }

  void _refreshPortCache() {
    final infos = _safeListPorts();
    _knownPorts
      ..clear()
      ..addEntries(infos.map((p) => MapEntry(p.portName, p)));
  }

  /// 自动连接候选：绝不包含「传入」端口，上次成功端口优先。
  Future<List<PrinterDevice>> _rankAutoConnectCandidates(
    List<PrinterDevice> devices,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final lastGood = prefs.getString(_kLastGoodPort);
    // 优先明确「传出」端口；若无则尝试未标为传入的蓝牙 SPP（方向未知时）
    var pool = devices
        .where((d) => d.isOutgoingCom == true && d.address?.isNotEmpty == true)
        .toList();
    if (pool.isEmpty) {
      pool = devices
          .where((d) =>
              d.isLikelyPrinter &&
              d.isOutgoingCom != false &&
              d.address?.isNotEmpty == true)
          .toList();
    }
    int score(PrinterDevice d) {
      var s = 0;
      if (d.address == lastGood) s += 1000;
      if (d.isOutgoingCom == true) s += 100;
      if (d.isLikelyPrinter) s += 50;
      return s;
    }
    pool.sort((a, b) => score(b).compareTo(score(a)));
    return pool;
  }

  @override
  Future<void> stopScan() async {
    _scanningController.add(false);
  }

  // ============== 连接 / 断开 ==============

  @override
  Future<bool> connect(PrinterDevice device) => _runExclusive(() async {
        if (device.isOutgoingCom == false) {
          return _autoConnectBestPortInternal(
            skippedIncoming: device.address,
          );
        }
        return _connectDeviceInternal(device, verifyChannel: true);
      });

  /// 自动检测传出 COM 并连接，用户无需手动区分 COM3/COM4。
  @override
  Future<bool> autoConnectBestPort() =>
      _runExclusive(_autoConnectBestPortInternal);

  Future<bool> _autoConnectBestPortInternal({String? skippedIncoming}) async {
    if (_connected && _currentDevice?.isOutgoingCom != false) {
      return true;
    }

    await _disconnectInternal();
    _refreshPortCache();
    final devices = _buildSortedDevices(_knownPorts.values.toList());
    _scanController.add(devices);

    final candidates = await _rankAutoConnectCandidates(devices);
    if (candidates.isEmpty) {
      _scanHint = skippedIncoming != null
          ? '已跳过传入端口 $skippedIncoming，但未找到可打印的传出 COM。\n'
              '请在「设备和打印机」里开启 Serial Port (SPP) 传出服务。'
          : '未找到可打印的传出 COM 端口。\n'
              '蓝牙配对成功不等于有传出串口，请点页面下方蓝色帮助卡片完成配置。';
      return false;
    }

    for (var i = 0; i < candidates.length; i++) {
      if (i > 0) {
        await Future<void>.delayed(const Duration(milliseconds: 400));
      }
      final dev = candidates[i];
      if (kDebugMode) {
        debugPrint('[WinPrinter] auto-connect try ${dev.address}');
      }
      final ok = await _connectDeviceInternal(dev, verifyChannel: true);
      if (ok) {
        await _saveLastGoodPort(dev.address!);
        if (skippedIncoming != null) {
          _scanHint =
              '已自动跳过传入端口 $skippedIncoming，改连 ${dev.address}（可打印）。';
        } else {
          _scanHint = '已自动连接 ${dev.address}（可打印端口）。';
        }
        return true;
      }
    }

    _scanHint = '已尝试 ${candidates.length} 个可打印 COM 端口均失败。\n'
        '请确认打印机已开机、有纸，并关闭其它占用串口的软件后点刷新重试。';
    return false;
  }

  /// 打开 COM 并可选验证 ESC/POS 通道（ESC @ + Hello，纯 ASCII 字节）。
  Future<bool> _connectDeviceInternal(
    PrinterDevice device, {
    bool verifyChannel = true,
  }) async {
    final portName = device.address;
    if (portName == null || portName.isEmpty) {
      _scanHint = '端口号无效';
      return false;
    }
    if (device.isOutgoingCom == false) {
      _scanHint = '$portName 为传入端口，无法向打印机发送数据';
      return false;
    }

    final bauds = await _baudOrderFor(portName);
    Object? lastError;
    for (final baud in bauds) {
      try {
        if (!await _tryOpenPort(portName, baud)) continue;
        if (verifyChannel) {
          final channelOk = await _sendBytes(
            EscPosCompat.channelProbe(),
            skipPrepare: true,
          );
          if (!channelOk) {
            lastError = '串口可打开但 ESC/POS 数据未送达（可能连错 COM 或波特率）';
            await _safeClose();
            continue;
          }
        }
        _currentDevice = device;
        _connected = true;
        _connectionController.add(true);
        await _persist(device);
        await _saveBaud(portName, baud);
        if (device.isOutgoingCom != false) {
          await _saveLastGoodPort(portName);
        }
        _scanHint = null;
        if (kDebugMode) {
          debugPrint('[WinPrinter] connected $portName @ baud=$baud');
        }
        return true;
      } catch (e) {
        lastError = e;
        await _safeClose();
      }
    }
    _scanHint = '连接 $portName 失败（已尝试 ${_baudCandidates.length} 种波特率）。\n\n'
        '${lastError ?? ""}\n\n'
        '请确认：① 选中「传出」COM  ② 打印机已开机  ③ 关闭占用串口的其它软件';
    _connected = false;
    _connectionController.add(false);
    return false;
  }

  Future<void> _safeClose() async {
    final p = _port;
    if (p == null) return;
    try {
      if (p.isOpened) p.close();
    } catch (_) {}
    _port = null;
  }

  @override
  Future<void> disconnect() => _runExclusive(_disconnectInternal);

  Future<void> _disconnectInternal() async {
    await _safeClose();
    _currentDevice = null;
    _connected = false;
    _connectionController.add(false);
  }

  @override
  Future<bool> tryAutoReconnect() => autoConnectBestPort();

  @override
  Future<bool> quickReconnectLastPort() => _runExclusive(() async {
        if (_connected &&
            _port?.isOpened == true &&
            _currentDevice?.isOutgoingCom != false) {
          return true;
        }
        final prefs = await SharedPreferences.getInstance();
        final last =
            prefs.getString(_kLastGoodPort) ?? prefs.getString(_kLastPortName);
        if (last == null || last.isEmpty) return false;
        _refreshPortCache();
        final info = _knownPorts[last];
        if (info == null) return false;
        return _connectDeviceInternal(_toDevice(info), verifyChannel: true);
      });

  Future<void> _persist(PrinterDevice device) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kLastPortName, device.address ?? '');
    await prefs.setString(_kLastFriendlyName, device.name ?? '');
  }

  Future<List<int>> _baudOrderFor(String portName) async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getInt('$_kBaudPrefix$portName');
    final ordered = <int>[];
    if (saved != null && _baudCandidates.contains(saved)) {
      ordered.add(saved);
    }
    for (final b in _baudCandidates) {
      if (!ordered.contains(b)) ordered.add(b);
    }
    return ordered;
  }

  Future<void> _saveBaud(String portName, int baud) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('$_kBaudPrefix$portName', baud);
  }

  Future<void> _saveLastGoodPort(String portName) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kLastGoodPort, portName);
  }

  /// 以指定波特率打开 COM（关闭旧句柄后重开）。
  Future<bool> _tryOpenPort(String portName, int baud) async {
    await _safeClose();
    try {
      final port = SerialPort(
        portName,
        openNow: false,
        BaudRate: baud,
        ByteSize: 8,
        StopBits: ONESTOPBIT,
        Parity: NOPARITY,
        ReadIntervalTimeout: 100,
        ReadTotalTimeoutConstant: 200,
        ReadTotalTimeoutMultiplier: 0,
      );
      await port.open();
      if (!port.isOpened) return false;
      try {
        port.setFlowControlSignal(SerialPort.SETDTR);
        port.setFlowControlSignal(SerialPort.SETRTS);
      } catch (_) {}
      // 清空串口缓冲，避免残留字节干扰首包 ESC/POS
      await Future<void>.delayed(const Duration(milliseconds: 150));
      _port = port;
      _activeBaud = baud;
      return true;
    } catch (e) {
      if (kDebugMode) debugPrint('[WinPrinter] open $portName @$baud failed: $e');
      await _safeClose();
      return false;
    }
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

  Future<void> _ensureReady({bool allowFullAutoConnect = false}) async {
    final portUp = _port != null && _port!.isOpened;
    if (_connected &&
        portUp &&
        _currentDevice != null &&
        _currentDevice!.isOutgoingCom != false) {
      return;
    }
    if (_connected && _currentDevice?.isOutgoingCom == false) {
      await _disconnectInternal();
    }
    final dev = _currentDevice;
    if (dev != null && dev.isOutgoingCom != false) {
      final ok = await _connectDeviceInternal(dev, verifyChannel: true);
      if (ok) return;
    }
    final quick = await quickReconnectLastPort();
    if (quick) return;
    if (allowFullAutoConnect) {
      final auto = await _autoConnectBestPortInternal();
      if (auto) return;
    }
    throw StateError('打印机未连接。请刷新并选择带「传出」标记的 COM 端口');
  }

  /// 写入原始 ESC/POS 字节（GBK/ASCII Uint8List），禁止插入 UTF-16 或额外换行。
  Future<bool> _sendBytes(
    Uint8List bytes, {
    bool skipPrepare = false,
    bool paced = true,
  }) async {
    final port = _port;
    if (port == null || !port.isOpened) {
      if (kDebugMode) debugPrint('[WinPrinter] sendBytes: port not open');
      return false;
    }
    if (bytes.isEmpty) return true;
    final payload =
        skipPrepare ? bytes : EscPosCompat.prepareForSend(bytes);
    try {
      Future<bool> sendPass(Uint8List data) async {
        var offset = 0;
        while (offset < data.length) {
          final end = min(offset + _kWriteChunkBytes, data.length);
          final chunk = data.sublist(offset, end);
          final ok = await port.writeBytesFromUint8List(
            chunk,
            timeout: 15000,
          );
          if (!ok) {
            if (kDebugMode) {
              debugPrint(
                '[WinPrinter] write failed @offset=$offset baud=$_activeBaud',
              );
            }
            return false;
          }
          if (paced && end < data.length) {
            await Future<void>.delayed(_interChunkDelay);
          }
          offset = end;
        }
        return true;
      }

      if (!paced || payload.length <= _kWriteChunkBytes) {
        final ok = await sendPass(payload);
        if (ok && paced) {
          await Future<void>.delayed(const Duration(milliseconds: 120));
        }
        return ok;
      }

      final headEnd = min(_kWriteChunkBytes, payload.length);
      if (!await sendPass(payload.sublist(0, headEnd))) return false;
      await Future<void>.delayed(_postHeaderDelay);
      if (!await sendPass(payload.sublist(headEnd))) return false;
      await Future<void>.delayed(const Duration(milliseconds: 300));
      return true;
    } catch (e) {
      if (kDebugMode) debugPrint('[WinPrinter] sendBytes error: $e');
      return false;
    }
  }

  /// 发送失败：先同端口换波特率，再整端口重连（与 Android 写入重连一致）。
  Future<bool> _sendBytesResilient(Uint8List bytes) async {
    if (await _sendBytes(bytes)) return true;

    final dev = _currentDevice;
    final portName = dev?.address;
    if (portName == null || portName.isEmpty) return false;

    for (final baud in _baudCandidates) {
      if (baud == _activeBaud) continue;
      if (kDebugMode) debugPrint('[WinPrinter] retry print @ baud=$baud');
      if (!await _tryOpenPort(portName, baud)) continue;
      await _saveBaud(portName, baud);
      if (await _sendBytes(bytes)) return true;
    }

    if (dev != null) {
      if (kDebugMode) debugPrint('[WinPrinter] reopen COM after write failure');
      final ok = await _connectDeviceInternal(dev, verifyChannel: false);
      if (ok && await _sendBytes(bytes)) return true;
    }
    return false;
  }

  @override
  Future<void> printSelfTest() => _runExclusive(() async {
        await _ensureReady(allowFullAutoConnect: true);
        // 先发纯 ASCII 最小包（ESC @ + Hello），排除 UTF-16/中文代码页干扰
        var ok = await _sendBytesResilient(EscPosCompat.standardEscPosHelloTest);
        if (!ok) {
          throw StateError('串口已打开但打印机无反应，请确认连的是「传出」COM 且打印机已开机');
        }
        await Future<void>.delayed(const Duration(milliseconds: 400));
        final mm = await paperWidth();
        final b = EscPosBuilder(paperWidthMm: mm);
        b.text('PRINT OK 123', align: EscAlign.center, bold: true);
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
        b.feedAndFinish(feedLines: 4);
        ok = await _sendBytesResilient(
          EscPosCompat.ensureTrailingFinish(b.build()),
        );
        if (!ok) {
          throw StateError(
            '中文测试页发送失败。\n'
            '若已打出 Hello：连接与波特率正常，可能是代码页/机型差异。\n'
            '若连 Hello 都没有：请换「传出」COM 或重启打印机后刷新重连。',
          );
        }
      });

  @override
  Future<bool> printRawText(String text) => _runExclusive(() async {
        if (text.trim().isEmpty) return false;
        try {
          await _ensureReady(allowFullAutoConnect: false);
        } catch (_) {
          return false;
        }

        final hexPayload = EscPosCompat.tryParseHexEscPos(text);
        if (hexPayload != null) {
          final ok = await _sendBytesResilient(
            EscPosCompat.ensureTrailingFinish(hexPayload),
          );
          if (!ok) return false;
          return true;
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

        final ok = await _sendBytesResilient(
          EscPosCompat.ensureTrailingFinish(b.build()),
        );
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
        try {
          await _ensureReady(allowFullAutoConnect: false);
        } catch (_) {
          return false;
        }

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

        final segments = <Uint8List>[receiptBytes];
        if (template.printPaymentQr) {
          final qrBytes = await _buildPaymentQrBytes(template, mm);
          if (qrBytes.isNotEmpty) segments.add(qrBytes);
        }
        final payload = EscPosCompat.mergePrintJob(segments);
        final ok = await _sendBytesResilient(payload);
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
      b.linefeed(2);
      return b.build();
    }
    return Uint8List(0);
  }

  String _friendly(Object e) => e.toString();
}
