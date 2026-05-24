import 'package:flutter/material.dart';

/// 与首页一致的界面色（全局统一引用）
class AppColors {
  /// 首页顶栏 / AppBar 主色
  static const toolbarBlue = Color(0xFF1E4D8C);

  /// 顶栏渐变深色、按钮强调色
  static const toolbarButtonBlue = Color(0xFF2E6BB5);

  /// 顶栏渐变终点
  static const toolbarBlueDark = Color(0xFF163A6B);

  /// 页面灰底
  static const pageBg = Color(0xFFF5F6F8);

  /// 表格表头
  static const tableHeaderBg = Color(0xFFE8EEF4);

  /// 表格边框
  static const tableBorder = Color(0xFFD0D7DE);

  /// 主文字
  static const textPrimary = Color(0xFF333333);

  /// 金额 / 强调红
  static const accentRed = Color(0xFFE53935);

  /// 首页顶栏阴影
  static const toolbarShadow = BoxShadow(
    color: Color(0x22000000),
    blurRadius: 6,
    offset: Offset(0, 2),
  );
}
