import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

import '../config/app_config.dart';
import '../models/order.dart';
import '../models/order_item.dart';
import '../models/product.dart';
import '../utils/platform_helper.dart';

/// SQLite 本地数据库服务（单例）
///
/// 三张表：
/// - products：商品库（货号、品名、单价等）
/// - orders：订单主表
/// - order_items：订单明细
class DatabaseService {
  DatabaseService._();
  static final DatabaseService instance = DatabaseService._();

  static const _dbVersion = 1;

  Database? _db;
  static bool _ffiInited = false;

  /// 在 main() 中尽早调用以切换数据库后端：
  /// - 移动端（Android / iOS）：默认 sqflite，无需切换
  /// - 桌面端（Windows/macOS/Linux）：sqflite_common_ffi
  /// - Web：sqflite_common_ffi_web（IndexedDB 后端）
  ///
  /// 该方法可以被多次调用，幂等。
  static void ensureInitialized() {
    if (_ffiInited) return;
    if (kIsWeb) {
      databaseFactory = databaseFactoryFfiWeb;
    } else if (PlatformHelper.isDesktop) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }
    _ffiInited = true;
  }

  Future<Database> get database async {
    if (_db != null) return _db!;
    ensureInitialized();
    final dbPath = await getDatabasesPath();
    _db = await openDatabase(
      p.join(dbPath, AppConfig.dbName),
      version: _dbVersion,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
    return _db!;
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE products (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        code TEXT NOT NULL UNIQUE,
        name TEXT NOT NULL,
        spec TEXT,
        unit TEXT,
        price REAL NOT NULL DEFAULT 0,
        category TEXT,
        stock INTEGER,
        barcode TEXT,
        remark TEXT,
        updated_at INTEGER NOT NULL
      )
    ''');
    await db.execute('CREATE INDEX idx_products_name ON products(name)');
    await db.execute('CREATE INDEX idx_products_barcode ON products(barcode)');

    await db.execute('''
      CREATE TABLE orders (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        order_no TEXT NOT NULL UNIQUE,
        customer_name TEXT,
        customer_phone TEXT,
        remark TEXT,
        total_amount REAL NOT NULL DEFAULT 0,
        total_quantity INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL
      )
    ''');
    await db.execute('CREATE INDEX idx_orders_created ON orders(created_at)');

    await db.execute('''
      CREATE TABLE order_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        order_id INTEGER NOT NULL,
        product_code TEXT NOT NULL,
        product_name TEXT NOT NULL,
        spec TEXT,
        unit TEXT,
        price REAL NOT NULL,
        quantity REAL NOT NULL,
        subtotal REAL NOT NULL,
        FOREIGN KEY(order_id) REFERENCES orders(id) ON DELETE CASCADE
      )
    ''');
    await db.execute(
        'CREATE INDEX idx_order_items_order ON order_items(order_id)');
  }

  Future<void> _onUpgrade(Database db, int oldV, int newV) async {
    // 预留：未来版本迁移
  }

  // ============== 商品（Products） ==============

  /// 批量 upsert（远程同步用，按 code 唯一键覆盖）
  Future<int> upsertProducts(List<Product> products) async {
    if (products.isEmpty) return 0;
    final db = await database;
    final batch = db.batch();
    for (final p in products) {
      batch.insert(
        'products',
        p.toMap()..remove('id'),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    final res = await batch.commit(noResult: false);
    return res.length;
  }

  Future<int> insertProduct(Product product) async {
    final db = await database;
    return db.insert('products', product.toMap()..remove('id'),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<int> deleteAllProducts() async {
    final db = await database;
    return db.delete('products');
  }

  Future<int> productCount() async {
    final db = await database;
    final r = await db.rawQuery('SELECT COUNT(*) AS c FROM products');
    return Sqflite.firstIntValue(r) ?? 0;
  }

  /// 关键字搜索：货号 / 品名 / 条码 / 规格
  Future<List<Product>> searchProducts(String keyword,
      {int limit = 50}) async {
    final db = await database;
    if (keyword.trim().isEmpty) {
      final rows = await db.query('products',
          orderBy: 'updated_at DESC', limit: limit);
      return rows.map(Product.fromMap).toList();
    }
    final kw = '%${keyword.trim()}%';
    final rows = await db.query(
      'products',
      where: 'code LIKE ? OR name LIKE ? OR barcode LIKE ? OR spec LIKE ?',
      whereArgs: [kw, kw, kw, kw],
      orderBy: 'name ASC',
      limit: limit,
    );
    return rows.map(Product.fromMap).toList();
  }

  Future<Product?> findProductByCode(String code) async {
    final db = await database;
    final rows =
        await db.query('products', where: 'code = ?', whereArgs: [code], limit: 1);
    if (rows.isEmpty) return null;
    return Product.fromMap(rows.first);
  }

  // ============== 订单（Orders） ==============

  /// 保存订单 + 明细（事务）
  Future<int> saveOrder(Order order) async {
    final db = await database;
    return db.transaction<int>((txn) async {
      final orderId = await txn.insert('orders', order.toMap()..remove('id'));
      final batch = txn.batch();
      for (final item in order.items) {
        batch.insert(
            'order_items', item.toMap()..['order_id'] = orderId..remove('id'));
      }
      await batch.commit(noResult: true);
      return orderId;
    });
  }

  Future<List<Order>> recentOrders({int limit = 100}) async {
    final db = await database;
    final rows = await db.query('orders',
        orderBy: 'created_at DESC', limit: limit);
    return rows.map((m) => Order.fromMap(m)).toList();
  }

  Future<Order?> getOrderWithItems(int id) async {
    final db = await database;
    final rows = await db.query('orders', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) return null;
    final items = await db.query('order_items',
        where: 'order_id = ?', whereArgs: [id]);
    return Order.fromMap(
      rows.first,
      items: items.map(OrderItem.fromMap).toList(),
    );
  }

  Future<int> deleteOrder(int id) async {
    final db = await database;
    return db.delete('orders', where: 'id = ?', whereArgs: [id]);
  }
}
