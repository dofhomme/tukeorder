import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/product.dart';
import 'database_service.dart';

/// 同步结果
class SyncResult {
  final bool success;
  final int total;
  final int saved;
  final String? error;
  final DateTime time;

  SyncResult({
    required this.success,
    required this.total,
    required this.saved,
    this.error,
    DateTime? time,
  }) : time = time ?? DateTime.now();
}

/// 远程数据同步服务
///
/// 流程：
/// 1. 用户在设置页配置"商品数据接口地址"（保存在 SharedPreferences）
/// 2. 触发同步时，请求该 URL，期望返回 JSON 数组 / 对象（兼容 {data: [...]}）
/// 3. 把每条记录解析为 [Product]，批量 upsert 到 SQLite
/// 4. 记录本次同步时间
class SyncService {
  SyncService._();
  static final SyncService instance = SyncService._();

  static const _kApiUrl = 'sync.api_url';
  static const _kApiToken = 'sync.api_token';
  static const _kLastSyncTime = 'sync.last_time';

  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 30),
    headers: {'Accept': 'application/json'},
  ));

  // ============== 配置项 ==============

  Future<String?> getApiUrl() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_kApiUrl);
  }

  Future<void> setApiUrl(String url) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kApiUrl, url.trim());
  }

  Future<String?> getApiToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_kApiToken);
  }

  Future<void> setApiToken(String token) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kApiToken, token.trim());
  }

  Future<DateTime?> getLastSyncTime() async {
    final prefs = await SharedPreferences.getInstance();
    final ts = prefs.getInt(_kLastSyncTime);
    if (ts == null) return null;
    return DateTime.fromMillisecondsSinceEpoch(ts);
  }

  Future<void> _setLastSyncTime(DateTime t) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_kLastSyncTime, t.millisecondsSinceEpoch);
  }

  // ============== 同步 ==============

  /// 一键拉取商品数据并写入本地。
  ///
  /// 接口返回格式兼容：
  ///   - `[{...}, {...}]`
  ///   - `{"data": [{...}, ...]}`
  ///   - `{"products": [...], "code": 0}`
  Future<SyncResult> pullProducts({
    void Function(String stage)? onProgress,
  }) async {
    final url = await getApiUrl();
    if (url == null || url.isEmpty) {
      return SyncResult(
          success: false, total: 0, saved: 0, error: '请先在"同步设置"中配置接口地址');
    }

    onProgress?.call('正在请求服务器...');
    try {
      final token = await getApiToken();
      final resp = await _dio.get<dynamic>(
        url,
        options: Options(
          headers: {
            if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
          },
        ),
      );

      onProgress?.call('正在解析数据...');
      final list = _extractList(resp.data);
      if (list.isEmpty) {
        return SyncResult(
            success: false, total: 0, saved: 0, error: '接口返回为空或格式不正确');
      }

      final products = <Product>[];
      for (final item in list) {
        if (item is Map) {
          try {
            final p = Product.fromJson(Map<String, dynamic>.from(item));
            if (p.code.isEmpty || p.name.isEmpty) continue;
            products.add(p);
          } catch (_) {/* 跳过坏数据 */}
        }
      }

      onProgress?.call('正在写入本地数据库（${products.length} 条）...');
      final saved = await DatabaseService.instance.upsertProducts(products);

      final now = DateTime.now();
      await _setLastSyncTime(now);

      onProgress?.call('同步完成');
      return SyncResult(
          success: true, total: list.length, saved: saved, time: now);
    } on DioException catch (e) {
      return SyncResult(
        success: false,
        total: 0,
        saved: 0,
        error: '网络错误: ${e.message ?? e.type.name}',
      );
    } catch (e) {
      return SyncResult(
          success: false, total: 0, saved: 0, error: '同步失败: $e');
    }
  }

  /// 从多种返回结构中提取商品列表
  List<dynamic> _extractList(dynamic raw) {
    if (raw is List) return raw;
    if (raw is Map) {
      for (final key in ['data', 'products', 'list', 'items', 'rows']) {
        final v = raw[key];
        if (v is List) return v;
      }
    }
    return const [];
  }
}
