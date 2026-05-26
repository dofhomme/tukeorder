/// 送货照片存储（Web 预览桩）
class DeliveryPhotoStorage {
  DeliveryPhotoStorage._();
  static final DeliveryPhotoStorage instance = DeliveryPhotoStorage._();

  Future<String?> toBase64FromPath(String? path) async => null;

  Future<String?> saveFromBase64(String base64, String orderNo) async => null;
}
