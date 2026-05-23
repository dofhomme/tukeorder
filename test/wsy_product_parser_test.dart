import 'package:flutter_test/flutter_test.dart';
import 'package:kaidan_printer/services/wsy/wsy_product_parser.dart';

void main() {
  test('parses JSON list with 货号 and 批价', () {
    const json = '''
{
  "status": 1,
  "data": {
    "list": [
      {"货号": "A1001", "批价": "128.5", "品名": "忽略"},
      {"goods_no": "B2002", "wholesale_price": 99}
    ]
  }
}
''';
    final products = WsyProductParser.parseResponseBody(json);
    expect(products.length, 2);
    expect(products.map((p) => p.code).toList(), containsAll(['A1001', 'B2002']));
    expect(products.firstWhere((p) => p.code == 'A1001').price, 128.5);
    expect(products.firstWhere((p) => p.code == 'B2002').price, 99);
    expect(products.every((p) => p.name == p.code), isTrue);
  });

  test('parses HTML label pairs', () {
    const html = '''
<div class="goods">
  <span>货号：X-001</span>
  <span>批价：45.00</span>
</div>
<div>
  <p>货号: Y-002</p>
  <p>批价: 88</p>
</div>
''';
    final products = WsyProductParser.parseResponseBody(html);
    expect(products.length, 2);
    expect(products.map((p) => p.code), containsAll(['X-001', 'Y-002']));
  });

  test('detects login page', () {
    expect(
      WsyProductParser.looksLikeLoginPage('<title>网商园 - 欢迎登录</title>'),
      isTrue,
    );
    expect(
      WsyProductParser.looksLikeLoginPage('<div>货号：A1 批价：10</div>'),
      isFalse,
    );
  });
}
