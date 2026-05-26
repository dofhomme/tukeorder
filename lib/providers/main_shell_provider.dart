import 'package:flutter/foundation.dart';

/// 底部导航栏切换（如从「查看订单」跳回首页编辑）
class MainShellProvider extends ChangeNotifier {
  int index = 0;

  void selectTab(int i) {
    if (i < 0 || i > 3) return;
    if (index == i) return;
    index = i;
    notifyListeners();
  }

  void goHome() => selectTab(0);
}
