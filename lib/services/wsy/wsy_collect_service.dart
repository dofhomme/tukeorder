import 'package:dio/dio.dart';

import '../../models/product.dart';
import 'wsy_product_parser.dart';

/// 管理员采集网商园档口（货号 + 批价），逻辑对齐 tool/admin_collect_wsy.ps1
class WsyCollectService {
  WsyCollectService._();
  static final WsyCollectService instance = WsyCollectService._();

  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 30),
    headers: {
      'User-Agent':
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/120.0.0.0 Safari/537.36',
      'Accept': 'application/json, text/html, */*',
    },
  ));

  /// 从档口页抓取商品；[cookie] 为浏览器登录网商园后复制的 Cookie（可选但推荐）
  Future<({bool ok, String? error, List<Product> products})> collect({
    required String stallUrl,
    String? cookie,
  }) async {
    final url = stallUrl.trim();
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.host.toLowerCase().contains('wsy.com')) {
      return (ok: false, error: '无效的网商园档口链接', products: <Product>[]);
    }

    final origin = '${uri.scheme}://${uri.host}';
    String? stallId;
    for (final seg in uri.pathSegments.reversed) {
      final id = seg.replaceAll(RegExp(r'\.htm$'), '');
      if (RegExp(r'^\d+$').hasMatch(id)) {
        stallId = id;
        break;
      }
    }

    final headers = <String, String>{
      'Referer': url,
      if (cookie != null && cookie.trim().isNotEmpty) 'Cookie': cookie.trim(),
    };

    final all = <Product>[];

    try {
      final main = await _fetch(url, headers);
      if (main == null) {
        return (ok: false, error: '无法访问档口页', products: <Product>[]);
      }
      if (WsyProductParser.looksLikeLoginPage(main)) {
        return (
          ok: false,
          error: '需要网商园 Cookie：请在审核页填写 Cookie 后重试',
          products: <Product>[],
        );
      }
      all.addAll(WsyProductParser.parseResponseBody(main));

      if (stallId != null) {
        final apis = [
          '/ajax/shop/goodsList.htm?shop_id=$stallId&page={page}&rows=100',
          '/ajax/shop/goodsList.htm?shopId=$stallId&page={page}&rows=100',
        ];
        for (final pattern in apis) {
          for (var page = 1; page <= 50; page++) {
            final apiUrl = '$origin${pattern.replaceAll('{page}', '$page')}';
            final body = await _fetch(apiUrl, headers);
            if (body == null || body.isEmpty) break;
            if (!body.contains('货号') &&
                !body.contains('goods_no') &&
                !body.contains('批价')) {
              break;
            }
            final batch = WsyProductParser.parseResponseBody(body);
            if (batch.isEmpty) break;
            all.addAll(batch);
          }
        }
      }

      final dedup = <String, Product>{};
      for (final p in all) {
        if (p.code.isNotEmpty) dedup[p.code] = p;
      }
      final list = dedup.values.toList();
      if (list.isEmpty) {
        return (
          ok: false,
          error: '未解析到货号+批价，请检查 Cookie 或档口页结构',
          products: <Product>[],
        );
      }
      return (ok: true, error: null, products: list);
    } on DioException catch (e) {
      return (
        ok: false,
        error: '网络错误: ${e.message ?? e.type.name}',
        products: <Product>[],
      );
    } catch (e) {
      return (ok: false, error: '$e', products: <Product>[]);
    }
  }

  Future<String?> _fetch(String url, Map<String, String> headers) async {
    final resp = await _dio.get<String>(
      url,
      options: Options(
        responseType: ResponseType.plain,
        headers: headers,
      ),
    );
    return resp.data;
  }
}
