import 'dart:async';

import 'package:flutter/foundation.dart';

import '../services/printer/printer.dart';

/// 打印机连接状态 Provider
class PrinterProvider extends ChangeNotifier {
  PrinterProvider() {
    _connected = Printer.instance.isConnected;
    _sub = Printer.instance.connectionStream.listen((v) {
      _connected = v;
      notifyListeners();
    });
  }

  late final StreamSubscription<bool> _sub;
  bool _connected = false;

  bool get isConnected => _connected;

  String? get deviceName => Printer.instance.currentDevice?.name;

  bool get isDemoMode => Printer.instance.isDemoMode;

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}
