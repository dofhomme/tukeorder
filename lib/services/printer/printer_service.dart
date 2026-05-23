import 'dart:async';

import '../../models/order.dart';

/// 抽象的"打印机设备"（屏蔽底层 bluetooth_print_v2 的 BluetoothDevice）
class PrinterDevice {
  final String? name;
  final String? address;

  const PrinterDevice({this.name, this.address});

  PrinterDevice copyWith({String? name, String? address}) =>
      PrinterDevice(name: name ?? this.name, address: address ?? this.address);
}

/// 一次打印任务的"预览结果"（用于桌面演示模式下展示纸面效果）
class PrintPreview {
  /// 单据原始数据
  final Order order;
  /// 店铺名
  final String? shopName;
  /// 底部口号
  final String? footer;
  /// 纸张宽度（mm）
  final int paperWidth;
  /// 渲染好的文本小票（等宽对齐）
  final String text;
  /// 发生时间
  final DateTime time;

  PrintPreview({
    required this.order,
    this.shopName,
    this.footer,
    required this.paperWidth,
    required this.text,
    DateTime? time,
  }) : time = time ?? DateTime.now();
}

/// 打印机服务接口（移动端用真蓝牙实现，桌面 / Web 用模拟实现）
abstract class PrinterService {
  /// 扫描结果流
  Stream<List<PrinterDevice>> get scanResults;

  /// 是否正在扫描
  Stream<bool> get isScanning;

  /// 连接状态流（true = 已连接）
  Stream<bool> get connectionStream;

  bool get isConnected;
  PrinterDevice? get currentDevice;

  /// 当前是否为演示模式（桌面 / Web）
  bool get isDemoMode;

  /// 最后一次打印的预览（仅演示模式下有值）
  PrintPreview? get lastPreview;

  /// 打印事件流（每次打印都会发一份预览数据；演示模式下，UI 监听此流弹预览）
  Stream<PrintPreview> get printStream;

  /// 最近一次扫描/连接提示（失败原因或操作指引）
  String? get scanHint;

  Future<bool> startScan({Duration timeout = const Duration(seconds: 12)});
  Future<void> stopScan();
  Future<bool> connect(PrinterDevice device);
  Future<void> disconnect();
  Future<bool> tryAutoReconnect();

  Future<int> paperWidth();
  Future<void> setPaperWidth(int mm);

  Future<void> printSelfTest();

  /// 打印自定义文本（逐行）
  Future<bool> printRawText(String text);

  /// 打印一张销售单。
  /// - [shopName] 打印在小票顶部（一般是店铺名）
  /// - [footer] 打印在小票底部口号
  /// - [logoPath] 店铺 Logo 图片本地路径（PNG/JPG），传了就会打印在最顶部
  /// - [address] / [phone] 店铺地址、电话（打印在抬头下方）
  Future<bool> printOrder(
    Order order, {
    String? shopName,
    String? footer,
    String? logoPath,
    String? address,
    String? phone,
  });
}
