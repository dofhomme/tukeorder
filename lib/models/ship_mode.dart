/// 发货方式：运送 / 已发（二选一）
enum ShipMode {
  transport,
  sent;

  String get label => switch (this) {
        ShipMode.transport => '运送',
        ShipMode.sent => '已发',
      };

  String get dbValue => name;

  static ShipMode? fromDb(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    for (final m in ShipMode.values) {
      if (m.name == raw || m.dbValue == raw) return m;
    }
    return null;
  }
}
