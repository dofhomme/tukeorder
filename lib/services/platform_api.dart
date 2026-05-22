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

  static ({bool ok, String? message, Map<String, dynamic>? data}) parse(
    Map<String, dynamic>? raw,
  ) {
    if (raw == null) {
      return (ok: false, message: '服务器返回为空', data: null);
    }
    final code = raw['code'];
    if (code == 0) {
      final data = raw['data'];
      return (
        ok: true,
        message: raw['message'] as String?,
        data: data is Map ? Map<String, dynamic>.from(data) : null,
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

  static String errorMessage(Object e) {
    if (e is DioException) {
      final d = e.response?.data;
      if (d is Map && d['message'] != null) {
        return d['message'].toString();
      }
      return e.message ?? e.type.name;
    }
    return e.toString();
  }
}
