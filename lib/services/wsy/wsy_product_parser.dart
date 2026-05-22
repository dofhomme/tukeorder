import 'dart:convert';

import '../../models/product.dart';

/// 从网商园（wsy.com）档口页 / JSON 接口中提取「货号 + 批价」
class WsyProductParser {
  WsyProductParser._();

  static const _codeKeys = [
    '货号',
    'goods_no',
    'goodsNo',
    'goods_sn',
    'goodsSn',
    'art_no',
    'artNo',
    'sku',
    'sku_code',
    'skuCode',
    'code',
    'huohao',
    'product_code',
    'productCode',
    'item_no',
    'itemNo',
  ];

  static const _priceKeys = [
    '批价',
    '批发价',
    'wholesale_price',
    'wholesalePrice',
    'pijia',
    'pi_price',
    'ws_price',
    'trade_price',
    'supply_price',
    'price',
    'sale_price',
  ];

  /// 解析 HTTP 响应体（JSON 或 HTML）
  static List<Product> parseResponseBody(String body) {
    final trimmed = body.trim();
    if (trimmed.isEmpty) return const [];

    dynamic decoded;
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
      try {
        decoded = jsonDecode(trimmed);
      } catch (_) {
        decoded = null;
      }
    }
    if (decoded != null) {
      return _fromDecoded(decoded);
    }

    final fromScripts = _extractJsonFromHtml(trimmed);
    if (fromScripts.isNotEmpty) return fromScripts;

    return _fromHtmlPatterns(trimmed);
  }

  static List<Product> _fromDecoded(dynamic decoded) {
    final pairs = <_Pair>[];
    _walk(decoded, pairs);
    return _pairsToProducts(pairs);
  }

  static void _walk(dynamic node, List<_Pair> out) {
    if (node == null) return;
    if (node is List) {
      for (final e in node) {
        _walk(e, out);
      }
      return;
    }
    if (node is Map) {
      final map = Map<String, dynamic>.from(
        node.map((k, v) => MapEntry(k.toString(), v)),
      );
      final code = _pickCode(map);
      final price = _pickPrice(map);
      if (code != null && price != null) {
        out.add(_Pair(code, price));
      }
      for (final v in map.values) {
        _walk(v, out);
      }
    }
  }

  static List<Product> _extractJsonFromHtml(String html) {
    final patterns = <RegExp>[
      RegExp(r'goodsList\s*[:=]\s*(\[[\s\S]*?\])\s*[,;]'),
      RegExp(r'goods_list\s*[:=]\s*(\[[\s\S]*?\])\s*[,;]'),
      RegExp(r'productList\s*[:=]\s*(\[[\s\S]*?\])\s*[,;]'),
      RegExp(r'"list"\s*:\s*(\[[\s\S]*?\])\s*[,}]'),
      RegExp(r'"data"\s*:\s*(\{[\s\S]*?"list"\s*:\s*\[[\s\S]*?\][\s\S]*?\})'),
    ];

    final all = <_Pair>[];
    for (final re in patterns) {
      for (final m in re.allMatches(html)) {
        try {
          final decoded = jsonDecode(m.group(1)!);
          _walk(decoded, all);
        } catch (_) {}
      }
    }
    return _pairsToProducts(all);
  }

  static List<Product> _fromHtmlPatterns(String html) {
    final pairs = <_Pair>[];

    final labelPair = RegExp(
      r'货号\s*[：:]\s*([^<\s]+)[\s\S]{0,800}?批价\s*[：:]\s*([\d.]+)',
      multiLine: true,
    );
    for (final m in labelPair.allMatches(html)) {
      pairs.add(_Pair(m.group(1)!.trim(), double.tryParse(m.group(2)!) ?? 0));
    }

    final jsonLike = RegExp(
      r'"(?:goods_no|goodsNo|货号)"\s*:\s*"([^"]+)"[\s\S]{0,400}?"(?:批价|批发价|wholesale_price|price)"\s*:\s*"?([\d.]+)"?',
      multiLine: true,
    );
    for (final m in jsonLike.allMatches(html)) {
      pairs.add(_Pair(m.group(1)!.trim(), double.tryParse(m.group(2)!) ?? 0));
    }

    return _pairsToProducts(pairs);
  }

  static String? _pickCode(Map<String, dynamic> map) {
    for (final k in _codeKeys) {
      final v = map[k];
      if (v == null) continue;
      final s = v.toString().trim();
      if (s.isNotEmpty) return s;
    }
    return null;
  }

  static double? _pickPrice(Map<String, dynamic> map) {
    for (final k in _priceKeys) {
      final v = map[k];
      if (v == null) continue;
      final p = double.tryParse(v.toString().replaceAll(',', ''));
      if (p != null && p >= 0) return p;
    }
    return null;
  }

  static List<Product> _pairsToProducts(List<_Pair> pairs) {
    final byCode = <String, _Pair>{};
    for (final p in pairs) {
      if (p.code.isEmpty) continue;
      byCode[p.code] = p;
    }
    return byCode.values
        .map(
          (p) => Product(
            code: p.code,
            name: p.code,
            price: p.price,
            remark: '网商园同步',
          ),
        )
        .toList();
  }

  /// 是否为网商园登录页（未带 Cookie 或 Cookie 失效）
  static bool looksLikeLoginPage(String html) {
    if (html.contains('欢迎登录') || html.contains('TPL_username')) {
      return true;
    }
    return html.contains('供应商登录') && html.contains('login_password');
  }
}

class _Pair {
  _Pair(this.code, this.price);
  final String code;
  final double price;
}
