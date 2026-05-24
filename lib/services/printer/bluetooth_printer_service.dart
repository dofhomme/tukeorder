import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bluetooth_print_v2/bluetooth_print_v2.dart';
import 'package:bluetooth_print_v2/bluetooth_print_model.dart' as bp;
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/order.dart';
import '../../models/print_template_settings.dart';
import '../../utils/formatters.dart';
import '../../utils/logo_image_utils.dart';
import '../../utils/permission_helper.dart';
import '../advanced_settings_service.dart';
import '../print_options_service.dart';
import '../print_template_service.dart';
import 'printer_service.dart';
import 'receipt_simple_renderer.dart';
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
    final lineWidth = mm == 80 ? 48 : 32;
    final now = Formatters.dateTime(DateTime.now());
    final list = <bp.LineText>[
      bp.LineText(
        type: bp.LineText.TYPE_TEXT,
        content: '图可开单打印',
        weight: 1,
        fontZoom: 2,
        align: bp.LineText.ALIGN_CENTER,
        linefeed: 1,
      ),
      bp.LineText(
        type: bp.LineText.TYPE_TEXT,
        content: '打印机测试页',
        weight: 1,
        align: bp.LineText.ALIGN_CENTER,
        linefeed: 1,
      ),
      bp.LineText(
        type: bp.LineText.TYPE_TEXT,
        content: '-' * lineWidth,
        align: bp.LineText.ALIGN_CENTER,
        linefeed: 1,
      ),
      bp.LineText(
        type: bp.LineText.TYPE_TEXT,
        content: now,
        align: bp.LineText.ALIGN_CENTER,
        linefeed: 1,
      ),
      bp.LineText(
        type: bp.LineText.TYPE_TEXT,
        content: '纸宽: ${mm}mm',
        align: bp.LineText.ALIGN_CENTER,
        linefeed: 1,
      ),
      bp.LineText(
        type: bp.LineText.TYPE_TEXT,
        content: '若看到此行，说明打印正常',
        align: bp.LineText.ALIGN_CENTER,
        linefeed: 1,
      ),
      bp.LineText(linefeed: 3),
    ];
    await _printer.printReceipt(<String, dynamic>{}, list);
    await Future<void>.delayed(const Duration(milliseconds: 300));
  }

  @override
  Future<bool> printRawText(String text) async {
    if (text.trim().isEmpty) return false;
    await _ensureReadyToPrint();
    final template = await PrintTemplateService.instance.loadWithDefaults();
    final list = <bp.LineText>[];

    if (template.headerTitle.isNotEmpty) {
      list.add(bp.LineText(
        type: bp.LineText.TYPE_TEXT,
        content: template.headerTitle,
        weight: 1,
        fontZoom: template.enlargeHeaderFont ? 2 : 1,
        align: bp.LineText.ALIGN_CENTER,
        linefeed: 1,
      ));
    }
  final timeStr = Formatters.dateTime(template.effectiveTime);
    list.add(bp.LineText(
      type: bp.LineText.TYPE_TEXT,
      content: timeStr,
      align: bp.LineText.ALIGN_CENTER,
      linefeed: 1,
    ));
    list.add(bp.LineText(
      type: bp.LineText.TYPE_TEXT,
      content: '-' * ((await paperWidth()) == 80 ? 48 : 32),
      align: bp.LineText.ALIGN_CENTER,
      linefeed: 1,
    ));

    for (final line in text.split('\n')) {
      list.add(bp.LineText(
        type: bp.LineText.TYPE_TEXT,
        content: line,
        align: bp.LineText.ALIGN_LEFT,
        linefeed: 1,
      ));
    }

    if (template.footerText.isNotEmpty) {
      list.add(bp.LineText(linefeed: 1));
      list.add(bp.LineText(
        type: bp.LineText.TYPE_TEXT,
        content: template.footerText,
        align: bp.LineText.ALIGN_CENTER,
        linefeed: 1,
      ));
    }
    list.add(bp.LineText(linefeed: 2));

    try {
      await _printer.printReceipt(<String, dynamic>{}, list);
      final mm = await paperWidth();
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
    final showAddress = opts.printAddress && address != null && address.isNotEmpty;

    final mm = await paperWidth();

    if (template.template == PrintTemplateType.simpleText) {
      return _printOrderSimpleText(
        order: order,
        template: template,
        displayShop: displayShop,
        displayFooter: displayFooter,
        printTime: printTime,
        logoPath: logoPath,
        address: address,
        phone: phone,
        showAddress: showAddress,
        paperWidth: mm,
      );
    }

    final lineWidth = mm == 80 ? 48 : 32;
    final cols = mm == 80 ? const [0, 260, 380, 500] : const [0, 180, 280, 380];

    final list = <bp.LineText>[];

    await _appendLogo(list, logoPath, paperWidthMm: mm);

    if (displayShop.isNotEmpty) {
      list.add(bp.LineText(
        type: bp.LineText.TYPE_TEXT,
        content: displayShop,
        weight: 1,
        fontZoom: template.enlargeHeaderFont ? 2 : 1,
        align: bp.LineText.ALIGN_CENTER,
        linefeed: 1,
      ));
    }
    if (showAddress) {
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
    if (order.isReturn) {
      list.add(bp.LineText(
        type: bp.LineText.TYPE_TEXT,
        content: '★ 退 单 ★',
        weight: 1,
        fontZoom: 2,
        align: bp.LineText.ALIGN_CENTER,
        linefeed: 1,
      ));
      if (order.returnForDate != null) {
        list.add(bp.LineText(
          type: bp.LineText.TYPE_TEXT,
          content: '退单日期: ${Formatters.date(order.returnForDate!)}',
          align: bp.LineText.ALIGN_CENTER,
          linefeed: 1,
        ));
      }
    }
    list.add(bp.LineText(
      type: bp.LineText.TYPE_TEXT,
      content: order.receiptDocTitle,
      weight: 1,
      fontZoom: order.isReturn ? 2 : 1,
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
      content: '时间: ${Formatters.dateTime(printTime)}',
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

    for (var i = 0; i < order.items.length; i++) {
      final it = order.items[i];
      var title = (it.spec ?? '').isEmpty
          ? it.productName
          : '${it.productName} ${it.spec}';
      if (opts.printLineNumber) {
        title = '${i + 1}.$title';
      }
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
      content: '合计金额: ¥${Formatters.printTotalMoney(order.totalAmount)}',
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
    if (displayFooter.isNotEmpty) {
      list.add(bp.LineText(
        type: bp.LineText.TYPE_TEXT,
        content: displayFooter,
        align: bp.LineText.ALIGN_CENTER,
        linefeed: 1,
      ));
    }
    if (template.printPaymentQr) {
      _appendPaymentQrImages(list, template);
    }
    list.add(bp.LineText(linefeed: 1));
    list.add(bp.LineText(linefeed: 1));
    list.add(bp.LineText(linefeed: 1));

    try {
      await _printer.printReceipt(<String, dynamic>{}, list);
      // 同步发一份预览给监听者（移动端 UI 也可以选择展示）
      final text = ReceiptTextRenderer.render(
        order,
        shopName: displayShop,
        footer: displayFooter,
        logoPath: logoPath,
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

  Future<void> _appendLogo(
    List<bp.LineText> list,
    String? logoPath, {
    required int paperWidthMm,
  }) async {
    if (logoPath == null || logoPath.isEmpty) return;
    try {
      final file = File(logoPath);
      if (await file.exists()) {
        final bytes = await file.readAsBytes();
        final prepared = await LogoImageUtils.prepareForThermalPrint(
          bytes,
          paperWidthMm: paperWidthMm,
        );
        list.add(bp.LineText(
          type: bp.LineText.TYPE_IMAGE,
          content: base64Encode(prepared ?? bytes),
          align: bp.LineText.ALIGN_CENTER,
          linefeed: 1,
        ));
      }
    } catch (e) {
      print('[Printer] logo error: $e');
    }
  }

  Future<bool> _printOrderSimpleText({
    required Order order,
    required PrintTemplateSettings template,
    required String displayShop,
    required String displayFooter,
    required DateTime printTime,
    required String? logoPath,
    required String? address,
    required String? phone,
    required bool showAddress,
    required int paperWidth,
  }) async {
    final lineWidth = paperWidth == 80 ? 48 : 32;
    final list = <bp.LineText>[];

    await _appendLogo(list, logoPath, paperWidthMm: paperWidth);

    if (displayShop.isNotEmpty) {
      list.add(bp.LineText(
        type: bp.LineText.TYPE_TEXT,
        content: displayShop,
        weight: 1,
        fontZoom: template.enlargeHeaderFont ? 2 : 1,
        align: bp.LineText.ALIGN_CENTER,
        linefeed: 1,
      ));
    }
    list.add(bp.LineText(
      type: bp.LineText.TYPE_TEXT,
      content: Formatters.dateTime(printTime),
      align: bp.LineText.ALIGN_CENTER,
      linefeed: 1,
    ));
    if (showAddress) {
      list.add(bp.LineText(
        type: bp.LineText.TYPE_TEXT,
        content: address!,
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
      content: '-' * lineWidth,
      align: bp.LineText.ALIGN_CENTER,
      linefeed: 1,
    ));

    final body = ReceiptSimpleRenderer.render(
      order,
      printTime: printTime,
      includeTimeLine: false,
    );
    for (final line in body.split('\n')) {
      if (line.isEmpty) {
        list.add(bp.LineText(linefeed: 1));
      } else {
        list.add(bp.LineText(
          type: bp.LineText.TYPE_TEXT,
          content: line,
          align: bp.LineText.ALIGN_LEFT,
          linefeed: 1,
        ));
      }
    }

    list.add(bp.LineText(linefeed: 1));
    if (displayFooter.isNotEmpty) {
      list.add(bp.LineText(
        type: bp.LineText.TYPE_TEXT,
        content: displayFooter,
        align: bp.LineText.ALIGN_CENTER,
        linefeed: 1,
      ));
    }
    if (template.printPaymentQr) {
      _appendPaymentQrImages(list, template);
    }
    list.add(bp.LineText(linefeed: 1));
    list.add(bp.LineText(linefeed: 1));
    list.add(bp.LineText(linefeed: 1));

    try {
      await _printer.printReceipt(<String, dynamic>{}, list);
      final previewBody = StringBuffer();
      if (displayShop.isNotEmpty) previewBody.writeln(displayShop);
      previewBody.writeln(Formatters.dateTime(printTime));
      previewBody.writeln();
      previewBody.write(body);
      if (displayFooter.isNotEmpty) {
        previewBody.writeln('\n$displayFooter');
      }
      _lastPreview = PrintPreview(
        order: order,
        shopName: displayShop,
        footer: displayFooter,
        paperWidth: paperWidth,
        text: previewBody.toString(),
      );
      _printController.add(_lastPreview!);
      return true;
    } catch (e) {
      print('[Printer] print simple error: $e');
      return false;
    }
  }

  void _appendPaymentQrImages(
    List<bp.LineText> list,
    PrintTemplateSettings template,
  ) {
    void addOne(String? path, String label) {
      if (path == null || path.isEmpty) return;
      try {
        final file = File(path);
        if (!file.existsSync()) return;
        final bytes = file.readAsBytesSync();
        final base64Image = base64Encode(bytes);
        list.add(bp.LineText(linefeed: 1));
        list.add(bp.LineText(
          type: bp.LineText.TYPE_TEXT,
          content: label,
          align: bp.LineText.ALIGN_CENTER,
          linefeed: 1,
        ));
        list.add(bp.LineText(
          type: bp.LineText.TYPE_IMAGE,
          content: base64Image,
          align: bp.LineText.ALIGN_CENTER,
          linefeed: 1,
        ));
      } catch (e) {
        print('[Printer] payment qr error ($label): $e');
      }
    }

    addOne(template.wechatQrPath, '微信收款');
    addOne(template.alipayQrPath, '支付宝收款');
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
