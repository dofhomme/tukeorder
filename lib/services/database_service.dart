import 'dart:async';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../config/app_config.dart';
import 'db/db_init.dart' as db_init;
import '../models/order.dart';
import '../models/order_item.dart';
import '../models/product.dart';
import '../models/product_category.dart';
import '../models/stock_movement.dart';
/// SQLite 本地数据库服务（单例）
///
/// 三张表：
/// - products：商品库（货号、品名、单价等）
/// - orders：订单主表
/// - order_items：订单明细
class DatabaseService {
  DatabaseService._();
  static final DatabaseService instance = DatabaseService._();

  static const _dbVersion = 6;

  Database? _db;
  Future<Database>? _openFuture;
  static bool _ffiInited = false;

  /// 在 main() 中尽早调用以切换数据库后端：
  /// - 移动端（Android / iOS）：默认 sqflite，无需切换
  /// - 桌面端（Windows/macOS/Linux）：sqflite_common_ffi
  /// - Web：sqflite_common_ffi_web（IndexedDB 后端）
  ///
  /// 该方法可以被多次调用，幂等。桌面/Web 才切换 FFI，Android 不打进 FFI 插件。
  static Future<void> ensureInitialized() async {
    if (_ffiInited) return;
    await db_init.ensureDatabaseFactory();
    _ffiInited = true;
  }

  /// 启动时预热，避免首屏并发打开失败
  static Future<void> warmUp() async {
    await ensureInitialized();
    await instance.database;
  }

  static const _openTimeout = Duration(seconds: 12);

  Future<Database> get database async {
    if (_db != null) return _db!;
    _openFuture ??= _openDatabase();
    try {
      return await _openFuture!;
    } catch (_) {
      _openFuture = null;
      rethrow;
    }
  }

  Future<Database> _openDatabase() async {
    await ensureInitialized();
    final dbPath = await getDatabasesPath();
    final db = await openDatabase(
      p.join(dbPath, AppConfig.dbName),
      version: _dbVersion,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    ).timeout(
      _openTimeout,
      onTimeout: () => throw TimeoutException('打开本地数据库超时'),
    );
    _db = db;
    return db;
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
        cost REAL,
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
        created_at INTEGER NOT NULL,
        created_by_user_id INTEGER,
        created_by_phone TEXT,
        created_by_name TEXT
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

    await db.execute('''
      CREATE TABLE product_categories (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE,
        sort_order INTEGER NOT NULL DEFAULT 0,
        server_id INTEGER,
        updated_at INTEGER NOT NULL
      )
    ''');
    await db.execute(
        'CREATE INDEX idx_product_categories_sort ON product_categories(sort_order, name)');
    await _createStockMovementsTable(db);
    await _createUserProductPricesTable(db);
  }

  Future<void> _createUserProductPricesTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS user_product_prices (
        user_key TEXT NOT NULL,
        product_code TEXT NOT NULL,
        price REAL NOT NULL,
        updated_at INTEGER NOT NULL,
        PRIMARY KEY (user_key, product_code)
      )
    ''');
  }

  Future<void> _createStockMovementsTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS stock_movements (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        product_id INTEGER,
        product_code TEXT NOT NULL,
        product_name TEXT NOT NULL,
        type TEXT NOT NULL,
        quantity INTEGER NOT NULL,
        stock_before INTEGER,
        stock_after INTEGER,
        remark TEXT,
        order_no TEXT,
        created_at INTEGER NOT NULL
      )
    ''');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_stock_movements_created ON stock_movements(created_at DESC)');
  }

  Future<void> _onUpgrade(Database db, int oldV, int newV) async {
    if (oldV < 2) {
      await db.execute('ALTER TABLE products ADD COLUMN cost REAL');
    }
    if (oldV < 3) {
      await db.execute('ALTER TABLE orders ADD COLUMN created_by_user_id INTEGER');
      await db.execute('ALTER TABLE orders ADD COLUMN created_by_phone TEXT');
      await db.execute('ALTER TABLE orders ADD COLUMN created_by_name TEXT');
    }
    if (oldV < 4) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS product_categories (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          name TEXT NOT NULL UNIQUE,
          sort_order INTEGER NOT NULL DEFAULT 0,
          server_id INTEGER,
          updated_at INTEGER NOT NULL
        )
      ''');
      await db.execute(
          'CREATE INDEX IF NOT EXISTS idx_product_categories_sort ON product_categories(sort_order, name)');
      await _importCategoriesFromProductsInDb(db);
    }
    if (oldV < 5) {
      await _createStockMovementsTable(db);
    }
    if (oldV < 6) {
      await _createUserProductPricesTable(db);
    }
  }

  Future<void> _importCategoriesFromProductsInDb(Database db) async {
    final rows = await db.rawQuery(
      "SELECT DISTINCT category FROM products WHERE category IS NOT NULL AND TRIM(category) != ''",
    );
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final r in rows) {
      final name = (r['category'] as String).trim();
      if (name.isEmpty) continue;
      await db.insert(
        'product_categories',
        {
          'name': name,
          'sort_order': 0,
          'updated_at': now,
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }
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

  Future<int> updateProduct(Product product) async {
    if (product.id == null) {
      return insertProduct(product);
    }
    final db = await database;
    return db.update(
      'products',
      product.toMap()..remove('id'),
      where: 'id = ?',
      whereArgs: [product.id],
    );
  }

  Future<List<String>> distinctCategories() async {
    final list = await listCategories();
    if (list.isNotEmpty) {
      return list.map((c) => c.name).toList();
    }
    final db = await database;
    final rows = await db.rawQuery(
      "SELECT DISTINCT category FROM products WHERE category IS NOT NULL AND category != '' ORDER BY category",
    );
    return rows
        .map((r) => r['category'] as String)
        .where((c) => c.isNotEmpty)
        .toList();
  }

  // ============== 分类（Categories） ==============

  Future<List<ProductCategory>> listCategories() async {
    final db = await database;
    final rows = await db.query(
      'product_categories',
      orderBy: 'sort_order ASC, name ASC',
    );
    return rows.map(ProductCategory.fromMap).toList();
  }

  Future<void> importCategoriesFromProducts() async {
    final db = await database;
    await _importCategoriesFromProductsInDb(db);
  }

  Future<ProductCategory> insertCategory(String name) async {
    final db = await database;
    final now = DateTime.now();
    final id = await db.insert(
      'product_categories',
      {
        'name': name.trim(),
        'sort_order': 0,
        'updated_at': now.millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.abort,
    );
    return ProductCategory(
      id: id,
      name: name.trim(),
      updatedAt: now,
    );
  }

  Future<void> renameCategory(int id, String oldName, String newName) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.update(
        'product_categories',
        {
          'name': newName.trim(),
          'updated_at': DateTime.now().millisecondsSinceEpoch,
        },
        where: 'id = ?',
        whereArgs: [id],
      );
      await txn.update(
        'products',
        {'category': newName.trim()},
        where: 'category = ?',
        whereArgs: [oldName],
      );
    });
  }

  Future<void> deleteCategory(int id, String name) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('product_categories', where: 'id = ?', whereArgs: [id]);
      await txn.update(
        'products',
        {'category': null},
        where: 'category = ?',
        whereArgs: [name],
      );
    });
  }

  Future<int> countProductsInCategory(String name) async {
    final db = await database;
    final r = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM products WHERE category = ?',
      [name],
    );
    return Sqflite.firstIntValue(r) ?? 0;
  }

  Future<void> replaceCategoriesFromCloud(List<ProductCategory> cloud) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('product_categories');
      var order = 0;
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final c in cloud) {
        await txn.insert('product_categories', {
          'name': c.name,
          'sort_order': c.sortOrder != 0 ? c.sortOrder : order,
          'server_id': c.serverId,
          'updated_at': now,
        });
        order++;
      }
    });
  }

  Future<int> deleteAllProducts() async {
    final db = await database;
    return db.delete('products');
  }

  /// 清除全部本地业务数据（保留表结构；登录等信息在 SharedPreferences 中单独处理）
  Future<void> clearAllBusinessData() async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('order_items');
      await txn.delete('orders');
      await txn.delete('products');
      await txn.delete('product_categories');
      await txn.delete('stock_movements');
      await txn.delete('user_product_prices');
    });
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

  Future<double?> getUserProductPrice(String userKey, String productCode) async {
    final db = await database;
    final rows = await db.query(
      'user_product_prices',
      columns: ['price'],
      where: 'user_key = ? AND product_code = ?',
      whereArgs: [userKey, productCode.trim()],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return (rows.first['price'] as num).toDouble();
  }

  Future<void> setUserProductPrice({
    required String userKey,
    required String productCode,
    required double price,
  }) async {
    final code = productCode.trim();
    if (code.isEmpty) return;
    final db = await database;
    await db.insert(
      'user_product_prices',
      {
        'user_key': userKey,
        'product_code': code,
        'price': price,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> setUserProductPricesBatch({
    required String userKey,
    required List<({String code, double price})> items,
  }) async {
    if (items.isEmpty) return;
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final batch = db.batch();
    for (final it in items) {
      if (it.code.isEmpty) continue;
      batch.insert(
        'user_product_prices',
        {
          'user_key': userKey,
          'product_code': it.code,
          'price': it.price,
          'updated_at': now,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<int> insertStockMovement(StockMovement m) async {
    final db = await database;
    return db.insert('stock_movements', m.toMap()..remove('id'));
  }

  Future<List<StockMovement>> listStockMovements({int limit = 200}) async {
    final db = await database;
    final rows = await db.query(
      'stock_movements',
      orderBy: 'created_at DESC',
      limit: limit,
    );
    return rows.map(StockMovement.fromMap).toList();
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

  Future<List<Order>> recentOrders({int limit = 100, int? creatorUserId}) async {
    final db = await database;
    if (creatorUserId != null) {
      final rows = await db.query(
        'orders',
        where: 'created_by_user_id = ?',
        whereArgs: [creatorUserId],
        orderBy: 'created_at DESC',
        limit: limit,
      );
      return rows.map((m) => Order.fromMap(m)).toList();
    }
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
