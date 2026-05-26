import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 送货照片本地存储 + Base64 互转（云端同步用）
class DeliveryPhotoStorage {
  DeliveryPhotoStorage._();
  static final DeliveryPhotoStorage instance = DeliveryPhotoStorage._();

  Future<String?> toBase64FromPath(String? path) async {
    if (path == null || path.isEmpty) return null;
    try {
      final file = File(path);
      if (!await file.exists()) return null;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return null;
      return base64Encode(bytes);
    } catch (_) {
      return null;
    }
  }

  Future<String?> saveFromBase64(String base64, String orderNo) async {
    final raw = base64.trim();
    if (raw.isEmpty || orderNo.trim().isEmpty) return null;
    try {
      final bytes = base64Decode(raw);
      final dir = await _dir();
      final safe = orderNo.replaceAll(RegExp(r'[^\w\-]'), '_');
      final path = p.join(dir.path, '$safe.jpg');
      await File(path).writeAsBytes(bytes, flush: true);
      return path;
    } catch (_) {
      return null;
    }
  }

  Future<Directory> _dir() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(base.path, 'delivery_photos'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }
}
