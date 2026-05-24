import 'package:flutter/material.dart';

/// 中文版日期选择（Material 日历组件）
Future<DateTime?> showChineseDatePicker(
  BuildContext context, {
  required String helpText,
  required DateTime initialDate,
  DateTime? firstDate,
  DateTime? lastDate,
}) {
  return showDatePicker(
    context: context,
    locale: const Locale('zh', 'CN'),
    helpText: helpText,
    cancelText: '取消',
    confirmText: '确定',
    initialDate: initialDate,
    firstDate: firstDate ?? DateTime(2020),
    lastDate: lastDate ?? DateTime(2035),
  );
}
