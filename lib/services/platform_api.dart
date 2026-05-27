import 'dart:convert';

import 'package:dio/dio.dart';

/// 平台 API 公共解析（与 server/app 返回格式一致）
class PlatformApi {
  PlatformApi._();

  static const defaultBaseUrl = 'https://api.imageok.cn';

  static Dio dio() => Dio(BaseOptions(
        connectTimeout: const Duration(seconds: 25),
        sendTimeout: const Duration(seconds: 25),
        receiveTimeout: const Duration(seconds: 45),
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
        },
      ));

  static String? _messageFromResponseBody(dynamic body) {
    if (body is Map) {
      final msg = body['message'];
      if (msg != null && msg.toString().trim().isNotEmpty) {
        return msg.toString().trim();
      }
    }
    if (body is String) {
      final raw = decodeResponseBody(body);
      if (raw != null) {
        final msg = raw['message'];
        if (msg != null && msg.toString().trim().isNotEmpty) {
          return msg.toString().trim();
        }
      }
    }
    return null;
  }

  static String errorMessage(Object e, {String? baseUrl}) {
    if (e is DioException) {
      switch (e.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.sendTimeout:
          final host = baseUrl ?? defaultBaseUrl;
          return '连接服务器超时，请检查网络或平台地址是否正确\n当前：$host';
        case DioExceptionType.receiveTimeout:
          return '服务器响应超时，请稍后重试';
        case DioExceptionType.connectionError:
          final host = baseUrl ?? defaultBaseUrl;
          return '无法连接服务器，请确认本机已联网\n当前平台：$host';
        case DioExceptionType.badCertificate:
          return '服务器证书异常，请检查平台地址是否使用 https';
        default:
          break;
      }
      final status = e.response?.statusCode;
      final d = e.response?.data;
      final serverMsg = _messageFromResponseBody(d);
      if (status == 404) {
        return serverMsg ??
            '云端接口未部署（404），请更新服务器并执行 schema_team.sql';
      }
      if (status == 429) {
        return serverMsg ?? '请求过于频繁，请稍后再试';
      }
      if (status != null && status >= 500) {
        return serverMsg ?? '服务器繁忙（$status），请稍后重试';
      }
      if (serverMsg != null && serverMsg.isNotEmpty) {
        return serverMsg;
      }
      return e.message ?? e.type.name;
    }
    return e.toString();
  }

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

  static Map<String, dynamic>? decodeResponseBody(dynamic body) {
    if (body == null) return null;
    if (body is Map<String, dynamic>) return body;
    if (body is Map) return Map<String, dynamic>.from(body);
    if (body is String) {
      final trimmed = body.trim();
      if (trimmed.isEmpty) return null;
      try {
        final decoded = jsonDecode(trimmed);
        return asMap(decoded);
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  /// 解析 HTTP 响应体：支持 `{code,data}` 信封或直接版本 Map。
  static ({bool ok, String? message, dynamic data}) parseHttpBody(
    dynamic body,
  ) {
    final raw = decodeResponseBody(body);
    if (raw == null) {
      return (ok: false, message: '服务器返回为空', data: null);
    }
    if (raw.containsKey('code')) {
      return parse(raw);
    }
    if (raw.containsKey('build') ||
        raw.containsKey('buildNumber') ||
        raw.containsKey('version')) {
      return (ok: true, message: null, data: raw);
    }
    return parse(raw);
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

  static bool shouldRetryRequest(DioException e) =>
      e.type == DioExceptionType.connectionTimeout ||
      e.type == DioExceptionType.connectionError ||
      e.type == DioExceptionType.sendTimeout;
}
