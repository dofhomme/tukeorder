import 'dart:async';

import '../../models/order.dart';

/// 抽象的"打印机设备"（屏蔽底层 print_bluetooth_thermal 的 BluetoothInfo）
class PrinterDevice {
  final String? name;
  final String? address;

  /// 是否疑似打印机（按设备名关键字判定，仅用于 UI 排序/分组）。
  /// 当系统蓝牙里同时配对了耳机/手环等大量非打印机设备时，
  /// 此标志让真打印机置顶，避免用户在长列表中找不到。
  final bool isLikelyPrinter;

  /// Windows 蓝牙虚拟 COM：**传出** 端口才能向打印机写数据；
  /// **传入** 端口只能收数据，连上也会「已连接但不打印」。null=非 Windows 或未识别。
  final bool? isOutgoingCom;

  const PrinterDevice({
    this.name,
    this.address,
    this.isLikelyPrinter = false,
    this.isOutgoingCom,
  });

  PrinterDevice copyWith({
    String? name,
    String? address,
    bool? isLikelyPrinter,
    bool? isOutgoingCom,
  }) =>
      PrinterDevice(
        name: name ?? this.name,
        address: address ?? this.address,
        isLikelyPrinter: isLikelyPrinter ?? this.isLikelyPrinter,
        isOutgoingCom: isOutgoingCom ?? this.isOutgoingCom,
      );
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

  /// 从底层同步连接状态，避免内存标记与真实蓝牙/COM 不一致。
  Future<bool> refreshConnectionStatus();

  /// 当前是否为演示模式（桌面 / Web）
  bool get isDemoMode;

  /// 最后一次打印的预览（仅演示模式下有值）
  PrintPreview? get lastPreview;

  /// 打印事件流（每次打印都会发一份预览数据；演示模式下，UI 监听此流弹预览）
  Stream<PrintPreview> get printStream;

  /// 最近一次扫描/连接提示（失败原因或操作指引）
  String? get scanHint;

  /// 最近一次扫描到的设备（供 UI 在 Stream 未 replay 时立即展示）。
  List<PrinterDevice> get lastScanResults => const [];

  Future<bool> startScan({Duration timeout = const Duration(seconds: 12)});
  Future<void> stopScan();
  Future<bool> connect(PrinterDevice device);
  Future<void> disconnect();
  Future<bool> tryAutoReconnect();

  /// 自动检测并连接最佳打印机。
  /// Windows：跳过传入 COM，依次尝试传出/可打印端口；其它平台等同 [tryAutoReconnect]。
  Future<bool> autoConnectBestPort();

  /// 快速重连上次端口（打印流程用，避免遍历全部 COM 导致界面卡死）。
  Future<bool> quickReconnectLastPort();

  Future<int> paperWidth();
  Future<void> setPaperWidth(int mm);

  Future<void> printSelfTest();

  /// 打印自定义文本（逐行）
  Future<bool> printRawText(String text);

  /// 打印一张销售单。
  /// - [shopName] 打印在小票顶部（一般是店铺名）
  /// - [footer] 打印在小票底部口号
  /// - [logoPath] 保留参数兼容；蓝牙打印仅输出文本，不打印 Logo 图片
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
