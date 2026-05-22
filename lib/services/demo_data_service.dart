import '../models/product.dart';
import 'database_service.dart';

/// 演示数据：一键塞入若干条假商品，方便桌面预览模式快速体验开单流程。
class DemoDataService {
  static Future<int> seedSampleProducts() async {
    final products = <Product>[
      Product(code: 'A001', name: '可口可乐', spec: '330ml', unit: '瓶', price: 3.5, stock: 120, category: '饮料'),
      Product(code: 'A002', name: '百事可乐', spec: '330ml', unit: '瓶', price: 3.0, stock: 80, category: '饮料'),
      Product(code: 'A003', name: '雪碧', spec: '330ml', unit: '瓶', price: 3.0, stock: 96, category: '饮料'),
      Product(code: 'A004', name: '农夫山泉', spec: '550ml', unit: '瓶', price: 2.0, stock: 200, category: '饮料'),
      Product(code: 'B001', name: '康师傅红烧牛肉面', spec: '108g', unit: '袋', price: 4.5, stock: 60, category: '方便食品'),
      Product(code: 'B002', name: '统一老坛酸菜面', spec: '120g', unit: '袋', price: 5.0, stock: 50, category: '方便食品'),
      Product(code: 'C001', name: '乐事薯片原味', spec: '70g', unit: '包', price: 6.5, stock: 40, category: '零食'),
      Product(code: 'C002', name: '奥利奥饼干', spec: '116g', unit: '盒', price: 9.9, stock: 30, category: '零食'),
      Product(code: 'D001', name: '蒙牛纯牛奶', spec: '250ml', unit: '盒', price: 3.5, stock: 150, category: '乳制品'),
      Product(code: 'D002', name: '伊利酸奶', spec: '200g', unit: '杯', price: 4.0, stock: 100, category: '乳制品'),
    ];
    return DatabaseService.instance.upsertProducts(products);
  }

  /// 清空所有商品（仅用于演示 / 调试，正式数据请谨慎使用）
  static Future<int> clearAllProducts() =>
      DatabaseService.instance.deleteAllProducts();
}
