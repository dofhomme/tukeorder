import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 订单拿货/送货照片持久化
class OrderPhotoService {
  OrderPhotoService._();
  static final OrderPhotoService instance = OrderPhotoService._();

  Future<String?> pickAndSave({required bool fromCamera}) async {
    final picked = await ImagePicker().pickImage(
      source: fromCamera ? ImageSource.camera : ImageSource.gallery,
      maxWidth: 1600,
      imageQuality: 85,
    );
    if (picked == null) return null;
    return saveFromPath(picked.path);
  }

  Future<String?> saveFromPath(String sourcePath) async {
    if (sourcePath.isEmpty) return null;
    if (kIsWeb) return sourcePath;

    try {
      final dir = await _photoDir();
      final ext = p.extension(sourcePath);
      final name =
          'order_${DateTime.now().millisecondsSinceEpoch}${ext.isEmpty ? '.jpg' : ext}';
      final dest = p.join(dir, name);
      await File(sourcePath).copy(dest);
      return dest;
    } catch (_) {
      return sourcePath;
    }
  }

  Future<String> _photoDir() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(base.path, 'order_photos'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir.path;
  }
}
