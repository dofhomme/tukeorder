/// 小票打印模版类型
enum PrintTemplateType {
  /// 竖向表格（品名 / 数量 / 单价 / 金额）
  verticalTable('vertical', '竖向表格'),

  /// 简易文本（逐行输出，适合自定义内容）
  simpleText('simple', '简易文本');

  const PrintTemplateType(this.id, this.label);
  final String id;
  final String label;

  static PrintTemplateType fromId(String? id) {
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
