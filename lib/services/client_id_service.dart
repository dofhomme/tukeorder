import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

/// 本机唯一用户标识（提交档口申请时带给平台，便于管理员对应）
class ClientIdService {
  ClientIdService._();
  static final ClientIdService instance = ClientIdService._();

  static const _kClientId = 'platform.client_id';

  Future<String> getOrCreate() async {
    final prefs = await SharedPreferences.getInstance();
    var id = prefs.getString(_kClientId);
    if (id == null || id.isEmpty) {
      id = const Uuid().v4();
      await prefs.setString(_kClientId, id);
    }
    return id;
  }
}
