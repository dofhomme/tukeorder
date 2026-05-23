import 'package:dio/dio.dart';

/// 平台 API 公共解析（与 server/app 返回格式一致）
class PlatformApi {
  PlatformApi._();

  static const defaultBaseUrl = 'https://api.imageok.cn';

  static Dio dio() => Dio(BaseOptions(
        connectTimeout: const Duration(seconds: 12),
        receiveTimeout: const Duration(seconds: 30),
        headers: {'Accept': 'application/json', 'Content-Type': 'application/json'},
      ));

  /// 解析 `{ code, message, data }`；`data` 可为 Map、List 或 null。
  static ({bool ok, String? message, dynamic data}) parse(
    Map<String, dynamic>? raw,
  ) {
    if (raw == null) {
      return (ok: false, message: '服务器返回为空', data: null);
    }
    final code = raw['code'];
    if (code == 0) {
      return (
        ok: true,
        message: raw['message'] as String?,
        data: raw['data'],
      );
    }
    return (
      ok: false,
      message: (raw['message'] as String?)?.trim().isNotEmpty == true
          ? raw['message'] as String
          : '请求失败',
      data: null,
    );
  }

  static Map<String, dynamic>? asMap(dynamic data) {
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return Map<String, dynamic>.from(data);
    return null;
  }

  static List<dynamic> asList(dynamic data) {
    if (data is List) return data;
    return const [];
  }

  static String errorMessage(Object e) {
    if (e is DioException) {
      final status = e.response?.statusCode;
      if (status == 404) {
        return '云端接口未部署（404），请更新服务器并执行 schema_team.sql';
      }
      if (status == 429) {
        return '请求过于频繁，请稍后再试';
      }
      final d = e.response?.data;
      if (d is Map && d['message'] != null) {
        return d['message'].toString();
      }
      return e.message ?? e.type.name;
    }
    return e.toString();
  }
}
