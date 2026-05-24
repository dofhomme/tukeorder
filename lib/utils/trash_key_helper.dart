/// 软删除时给唯一字段（货号、订单号、分类名）加前缀，避免与正常数据冲突。
class TrashKeyHelper {
  TrashKeyHelper._();

  static String encode(int id, String value) => '__trash_${id}__$value';

  static String? decode(String stored) {
    final match = RegExp(r'^__trash_\d+__(.+)$').firstMatch(stored);
    return match?.group(1);
  }

  static String display(String stored) => decode(stored) ?? stored;
}
