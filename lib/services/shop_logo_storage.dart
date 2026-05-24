import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 店铺 Logo 持久化存储（应用文档目录，避免 ImagePicker 临时路径失效）
class ShopLogoStorage {
  ShopLogoStorage._();
  static final ShopLogoStorage instance = ShopLogoStorage._();

  static const _dirName = 'shop_logo';
  static const _fileName = 'logo.jpg';
  static const _maxUploadBytes = 512 * 1024;

  Future<File> get _logoFile async {
    final dir = await getApplicationDocumentsDirectory();
    return File(p.join(dir.path, _dirName, _fileName));
  }

  /// 持久化 Logo 文件路径（存在则返回）
  Future<String?> get persistentPath async {
    final file = await _logoFile;
    if (await file.exists()) return file.path;
    return null;
  }

  /// 将用户选择的图片复制到应用文档目录
  Future<String?> persistFrom(String sourcePath) async {
    final src = File(sourcePath);
    if (!await src.exists()) return null;
    final dest = await _logoFile;
    await dest.parent.create(recursive: true);
    await src.copy(dest.path);
    return dest.path;
  }

  Future<void> delete() async {
    final file = await _logoFile;
    if (await file.exists()) {
      await file.delete();
    }
  }

  Future<Uint8List?> readBytes() async {
    final file = await _logoFile;
    if (!await file.exists()) return null;
    return file.readAsBytes();
  }

  /// 读取本地 Logo 并编码为 Base64（供云端上传）
  Future<String?> toBase64FromPath(String? path) async {
    File? file;
    if (path != null && path.isNotEmpty) {
      final candidate = File(path);
      if (await candidate.exists()) {
        file = candidate;
      }
    }
    file ??= await _logoFile;
    if (!await file.exists()) return null;
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty || bytes.length > _maxUploadBytes) return null;
    return base64Encode(bytes);
  }

  /// 将云端 Base64 Logo 写入文档目录
  Future<String?> saveFromBase64(String base64) async {
    final raw = base64.trim();
    if (raw.isEmpty) return null;
    try {
      final bytes = base64Decode(raw);
      if (bytes.isEmpty || bytes.length > _maxUploadBytes) return null;
      final dest = await _logoFile;
      await dest.parent.create(recursive: true);
      await dest.writeAsBytes(bytes, flush: true);
      return dest.path;
    } catch (_) {
      return null;
    }
  }

  /// 解析可用 Logo 路径：优先文档目录固定文件，其次校验已存路径并迁移
  Future<String?> resolvePath(String? storedPath) async {
    final fixed = await persistentPath;
    if (fixed != null) return fixed;

    if (storedPath == null || storedPath.isEmpty) return null;
    final legacy = File(storedPath);
    if (await legacy.exists()) {
      return persistFrom(storedPath);
    }
    return null;
  }
}
