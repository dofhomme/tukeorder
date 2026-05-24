/// 店铺 Logo 存根（不支持文件系统的平台）
class ShopLogoStorage {
  ShopLogoStorage._();
  static final ShopLogoStorage instance = ShopLogoStorage._();

  Future<String?> get persistentPath async => null;

  Future<String?> persistFrom(String sourcePath) async => null;

  Future<void> delete() async {}

  Future<String?> toBase64FromPath(String? path) async => null;

  Future<String?> saveFromBase64(String base64) async => null;

  Future<String?> resolvePath(String? storedPath) async => null;
}
