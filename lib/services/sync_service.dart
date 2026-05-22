import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/product.dart';
import '../models/stall_application.dart';
import 'database_service.dart';
import 'platform_api.dart';
import 'stall_apply_service.dart';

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

/// 从平台下载已审核商品（App 不直连网商园）
class SyncService {
  SyncService._();
  static final SyncService instance = SyncService._();

  static const _kLastSyncTime = 'sync.last_time';

  final Dio _dio = PlatformApi.dio();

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

  /// 下载商品：须管理员已将档口审核为「已通过」
  Future<SyncResult> pullProducts({
    void Function(String stage)? onProgress,
  }) async {
    final app = await StallApplyService.instance.loadLocal();
    if (app == null || app.stallUrl.isEmpty) {
      return SyncResult(
        success: false,
        total: 0,
        saved: 0,
        error: '请先提交您的网商园档口链接',
      );
    }

    if (app.status != StallApplyStatus.approved) {
      return SyncResult(
        success: false,
        total: 0,
        saved: 0,
        error: '当前状态：${app.status.label}。'
            '请等待管理员采集并审核通过后再下载。',
      );
    }

    final downloadUrl = await StallApplyService.instance.productsDownloadUrl();
    if (downloadUrl == null || downloadUrl.isEmpty) {
      return SyncResult(
        success: false,
        total: 0,
        saved: 0,
        error: '请先在下方配置「平台服务地址」，或联系管理员',
      );
    }

    onProgress?.call('正在从平台下载商品...');
    try {
      final resp = await _dio.get<dynamic>(downloadUrl);
      onProgress?.call('正在解析数据...');

      if (resp.data is Map) {
        final parsed = PlatformApi.parse(
          Map<String, dynamic>.from(resp.data as Map),
        );
        if (!parsed.ok) {
          return SyncResult(
            success: false,
            total: 0,
            saved: 0,
            error: parsed.message ?? '无法下载',
          );
        }
      }

      final list = _extractList(resp.data);
      if (list.isEmpty) {
        return SyncResult(
          success: false,
          total: 0,
          saved: 0,
          error: '平台返回为空，请联系管理员确认是否已上传商品',
        );
      }

      final products = <Product>[];
      for (final item in list) {
        if (item is Map) {
          try {
            final p = Product.fromJson(Map<String, dynamic>.from(item));
            if (p.code.isEmpty) continue;
            products.add(
              p.name.isEmpty ? p.copyWith(name: p.code) : p,
            );
          } catch (_) {}
        }
      }

      if (products.isEmpty) {
        return SyncResult(
          success: false,
          total: 0,
          saved: 0,
          error: '未解析到有效货号，请管理员检查上传格式',
        );
      }

      onProgress?.call('正在写入本地（${products.length} 条）...');
      final saved = await DatabaseService.instance.upsertProducts(products);
      final now = DateTime.now();
      await _setLastSyncTime(now);
      onProgress?.call('完成');
      return SyncResult(
        success: true,
        total: list.length,
        saved: saved,
        time: now,
      );
    } on DioException catch (e) {
      return SyncResult(
        success: false,
        total: 0,
        saved: 0,
        error: '下载失败: ${PlatformApi.errorMessage(e)}',
      );
    } catch (e) {
      return SyncResult(
        success: false,
        total: 0,
        saved: 0,
        error: '同步失败: $e',
      );
    }
  }

  List<dynamic> _extractList(dynamic raw) {
    if (raw is List) return raw;
    if (raw is Map) {
      if (raw['code'] != null && raw['code'] != 0) {
        return const [];
      }
      for (final key in ['data', 'products', 'list', 'items', 'rows']) {
        final v = raw[key];
        if (v is List) return v;
        if (v is Map) {
          for (final k2 in ['list', 'products', 'items']) {
            final inner = v[k2];
            if (inner is List) return inner;
          }
        }
      }
    }
    return const [];
  }
}
