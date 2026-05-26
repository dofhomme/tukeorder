import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 微信/支付宝收款码图片持久化（用于打印与云端同步）
class PaymentQrStorage {
  PaymentQrStorage._();
  static final PaymentQrStorage instance = PaymentQrStorage._();

  static const _dirName = 'payment_qr';
  static const _maxBytes = 512 * 1024;

  Future<File> _file(String name) async {
    final dir = await getApplicationDocumentsDirectory();
    return File(p.join(dir.path, _dirName, name));
  }

  Future<String?> persistFromPath(String? sourcePath, String fileName) async {
    if (sourcePath == null || sourcePath.isEmpty) return null;
    final src = File(sourcePath);
    if (!await src.exists()) return null;
    final bytes = await src.readAsBytes();
    return persistFromBytes(bytes, fileName);
  }

  Future<String?> persistFromBytes(Uint8List bytes, String fileName) async {
    if (bytes.isEmpty || bytes.length > _maxBytes) return null;
    try {
      final dest = await _file(fileName);
      await dest.parent.create(recursive: true);
      await dest.writeAsBytes(bytes, flush: true);
      return dest.path;
    } catch (_) {
      return null;
    }
  }

  Future<String?> toBase64FromPath(String? path) async {
    if (path == null || path.isEmpty) return null;
    final file = File(path);
    if (!await file.exists()) return null;
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty || bytes.length > _maxBytes) return null;
    return base64Encode(bytes);
  }

  Future<String?> saveFromBase64(String base64, String fileName) async {
    final raw = base64.trim();
    if (raw.isEmpty) return null;
    try {
      final bytes = base64Decode(raw);
      return persistFromBytes(bytes, fileName);
    } catch (_) {
      return null;
    }
  }

  Future<void> delete(String fileName) async {
    final file = await _file(fileName);
    if (await file.exists()) await file.delete();
  }
}
