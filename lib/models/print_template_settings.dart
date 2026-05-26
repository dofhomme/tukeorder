/// 小票打印模版类型（与参考 App 一致）
enum PrintTemplateType {
  /// 收银小票：纯文本列表
  cashierReceipt('cashier', '收银小票'),

  /// 竖向表格：货号 / 单位 / 数量 / 单价 / 金额
  verticalTable('vertical', '竖向表格'),

  /// 横向表格：货号 / 单位 / 数量 / 单价 / 金额
  horizontalTable('horizontal', '横向表格'),

  /// 收款收据：含大写金额
  paymentReceipt('payment', '收款收据');

  const PrintTemplateType(this.id, this.label);
  final String id;
  final String label;

  /// 是否为默认模版
  bool get isDefault => this == PrintTemplateType.verticalTable;

  static PrintTemplateType fromId(String? id) {
    if (id == null || id.isEmpty) return PrintTemplateType.verticalTable;
  // 兼容旧版「简易文本」
    if (id == 'simple') return PrintTemplateType.cashierReceipt;
    return PrintTemplateType.values.firstWhere(
      (e) => e.id == id,
      orElse: () => PrintTemplateType.verticalTable,
    );
  }
}

/// 打印模版与小票样式配置
class PrintTemplateSettings {
  const PrintTemplateSettings({
    this.template = PrintTemplateType.verticalTable,
    this.printTime,
    this.headerTitle = '',
    this.enlargeHeaderFont = false,
    this.footerText = '',
    this.printPaymentQr = true,
    this.wechatQrPath,
    this.alipayQrPath,
  });

  final PrintTemplateType template;
  final DateTime? printTime;
  final String headerTitle;
  final bool enlargeHeaderFont;
  final String footerText;
  /// 是否在小票上打印收款二维码
  final bool printPaymentQr;
  /// 微信收款码图片本地路径
  final String? wechatQrPath;
  /// 支付宝收款码图片本地路径
  final String? alipayQrPath;

  bool get hasWechatQr =>
      wechatQrPath != null && wechatQrPath!.trim().isNotEmpty;
  bool get hasAlipayQr =>
      alipayQrPath != null && alipayQrPath!.trim().isNotEmpty;

  DateTime get effectiveTime => printTime ?? DateTime.now();

  PrintTemplateSettings copyWith({
    PrintTemplateType? template,
    DateTime? printTime,
    bool clearPrintTime = false,
    String? headerTitle,
    bool? enlargeHeaderFont,
    String? footerText,
    bool? printPaymentQr,
    String? wechatQrPath,
    String? alipayQrPath,
    bool clearWechatQr = false,
    bool clearAlipayQr = false,
  }) =>
      PrintTemplateSettings(
        template: template ?? this.template,
        printTime: clearPrintTime ? null : (printTime ?? this.printTime),
        headerTitle: headerTitle ?? this.headerTitle,
        enlargeHeaderFont: enlargeHeaderFont ?? this.enlargeHeaderFont,
        footerText: footerText ?? this.footerText,
        printPaymentQr: printPaymentQr ?? this.printPaymentQr,
        wechatQrPath:
            clearWechatQr ? null : (wechatQrPath ?? this.wechatQrPath),
        alipayQrPath:
            clearAlipayQr ? null : (alipayQrPath ?? this.alipayQrPath),
      );
}
