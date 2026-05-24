import 'dart:convert';

/// 运单号列表与数据库 TEXT 字段互转
class TrackingNosCodec {
  TrackingNosCodec._();

  static List<String> fromDb(Map<String, dynamic> map) {
    final raw = map['tracking_nos'];
    if (raw is String && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          return decoded
              .map((e) => e.toString().trim())
              .where((s) => s.isNotEmpty)
              .toList();
        }
      } catch (_) {}
    }
    final legacy = map['tracking_no'] as String?;
    if (legacy != null && legacy.trim().isNotEmpty) {
      return [legacy.trim()];
    }
    return [];
  }

  static String? toDb(List<String> nos) {
    final list = nos.map((e) => e.trim()).where((s) => s.isNotEmpty).toList();
    if (list.isEmpty) return null;
    return jsonEncode(list);
  }

  static String? legacyFirst(List<String> nos) {
    if (nos.isEmpty) return null;
    return nos.first;
  }
}
