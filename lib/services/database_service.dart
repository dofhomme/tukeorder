import 'dart:async';
import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../config/app_config.dart';
import 'db/db_init.dart' as db_init;
import '../models/order.dart';
import '../models/order_item.dart';
import '../models/product.dart';
import '../models/product_category.dart';
import '../models/return_package.dart';
import '../models/stock_movement.dart';
import '../utils/trash_key_helper.dart';
import 'package:uuid/uuid.dart' as uuid_pkg;

const _uuidGen = uuid_pkg.Uuid();

int _sqlInt(Object? v) {
  if (v == null) return 0;
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse(v.toString()) ?? 0;
}

double _sqlDouble(Object? v) {
  if (v == null) return 0;
  if (v is double) return v;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString()) ?? 0;
}

String _sqlStr(Object? v, [String fallback = '']) {
  if (v == null) return fallback;
  final s = v.toString().trim();
  return s.isEmpty ? fallback : s;
}

/// SQLite 本地数据库服务（单例）
///
/// 三张表：
/// - products：商品库（货号、品名、单价等）
/// - orders：订单主表
/// - order_items：订单明细
class DatabaseService {
  DatabaseService._();
  static final DatabaseService instance = DatabaseService._();

  static const _dbVersion = 16;

  static const _activeOnly = 'deleted_at IS NULL';

  Future<int?> _findTrashedCategoryId(DatabaseExecutor db, String name) async {
    final target = name.trim();
    if (target.isEmpty) return null;
    final rows = await db.query(
      'product_categories',
      columns: ['id', 'name'],
      where: 'deleted_at IS NOT NULL',
    );
    for (final r in rows) {
      final stored = r['name'] as String;
      final display = TrashKeyHelper.decode(stored) ?? stored;
      if (display == target) return r['id'] as int;
    }
    return null;
  }

  Future<bool> _categoryDisplayNameExists(
    DatabaseExecutor db,
    String name,
  ) async {
    final target = name.trim();
    if (target.isEmpty) return false;
    final rows = await db.query('product_categories', columns: ['name']);
    for (final r in rows) {
      final stored = r['name'] as String;
      final display = TrashKeyHelper.decode(stored) ?? stored;
      if (display == target) return true;
    }
    return false;
  }

  /// 回收站中同货号商品的 id（用于云端同步时恢复写入）。
  Future<int?> _trashedProductIdByCode(DatabaseExecutor db, String code) async {
    final target = code.trim();
    if (target.isEmpty) return null;
    final rows = await db.query(
      'products',
      columns: ['id', 'code'],
      where: 'deleted_at IS NOT NULL',
    );
    for (final r in rows) {
      final stored = r['code'] as String;
      final display = TrashKeyHelper.decode(stored) ?? stored;
      if (display == target) return r['id'] as int?;
    }
    return null;
  }

  Database? _db;
  Future<Database>? _openFuture;
  static bool _ffiInited = false;

  /// 在 main() 中尽早调用以切换数据库后端：
  /// - 移动端（Android / iOS）：默认 sqflite，无需切换
  /// - 桌面端（Windows/macOS/Linux）：sqflite_common_ffi
  /// - Web：sqflite_common_ffi_web（IndexedDB 后端）
  ///
  /// 该方法可以被多次调用，幂等。桌面/Web 才切换 FFI，Android 不打进 FFI 插件。
  static const _ffiInitTimeout = Duration(seconds: 30);

  static Future<void> ensureInitialized() async {
    if (_ffiInited) return;
    await db_init
        .ensureDatabaseFactory()
        .timeout(
          _ffiInitTimeout,
          onTimeout: () => throw TimeoutException(
            '数据库组件初始化超时（${_ffiInitTimeout.inSeconds} 秒）',
          ),
        );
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
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER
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
        created_by_name TEXT,
        deleted_at INTEGER,
        is_paid INTEGER NOT NULL DEFAULT 0,
        is_picked_up INTEGER NOT NULL DEFAULT 0,
        is_shipped INTEGER NOT NULL DEFAULT 0,
        is_delivered INTEGER NOT NULL DEFAULT 0,
        pickup_photo_path TEXT,
        delivery_photo_path TEXT,
        ship_mode TEXT,
        tracking_no TEXT,
        tracking_nos TEXT,
        is_return INTEGER NOT NULL DEFAULT 0,
        return_for_date INTEGER,
        cloud_dirty INTEGER NOT NULL DEFAULT 1
      )
    ''');
    await db.execute('CREATE INDEX idx_orders_created ON orders(created_at)');
    await db.execute(
        'CREATE INDEX idx_orders_dirty ON orders(cloud_dirty)');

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
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        cloud_dirty INTEGER NOT NULL DEFAULT 1
      )
    ''');
    await db.execute(
        'CREATE INDEX idx_product_categories_sort ON product_categories(sort_order, name)');
    await db.execute(
        'CREATE INDEX idx_product_categories_dirty ON product_categories(cloud_dirty)');
    await _createStockMovementsTable(db);
    await _createUserProductPricesTable(db);
    await _createReturnPackagesTable(db);
  }

  Future<void> _createReturnPackagesTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS return_packages (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        cloud_uid TEXT,
        tracking_no TEXT NOT NULL,
        carrier TEXT,
        package_count INTEGER NOT NULL DEFAULT 1,
        items_json TEXT,
        remark TEXT,
        is_handled INTEGER NOT NULL DEFAULT 0,
        handled_at INTEGER,
        created_by_user_id INTEGER,
        created_by_phone TEXT,
        created_by_name TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        cloud_dirty INTEGER NOT NULL DEFAULT 1
      )
    ''');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_return_packages_created ON return_packages(created_at DESC)');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_return_packages_tracking ON return_packages(tracking_no)');
    await db.execute(
        'CREATE UNIQUE INDEX IF NOT EXISTS uk_return_packages_cloud_uid ON return_packages(cloud_uid)');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_return_packages_dirty ON return_packages(cloud_dirty)');
  }

  /// v12 → v13：给 return_packages 增加云端同步字段。
  Future<void> _upgradeReturnPackagesToV13(DatabaseExecutor db) async {
    final cols = await db.rawQuery('PRAGMA table_info(return_packages)');
    final colNames =
        cols.map((r) => (r['name'] as String?) ?? '').toSet();
    if (!colNames.contains('cloud_uid')) {
      await db.execute(
          'ALTER TABLE return_packages ADD COLUMN cloud_uid TEXT');
    }
    if (!colNames.contains('cloud_dirty')) {
      await db.execute(
          'ALTER TABLE return_packages ADD COLUMN cloud_dirty INTEGER NOT NULL DEFAULT 1');
    }
    await db.execute(
        'CREATE UNIQUE INDEX IF NOT EXISTS uk_return_packages_cloud_uid ON return_packages(cloud_uid)');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_return_packages_dirty ON return_packages(cloud_dirty)');

    // 给历史数据回填 cloud_uid：用 hex(randomblob(16)) 生成 32 位十六进制 UUID 等价物。
    // 老记录 cloud_dirty 默认 1，下次登录会被推送到云端。
    await db.execute('''
      UPDATE return_packages
      SET cloud_uid = lower(hex(randomblob(16))),
          cloud_dirty = 1
      WHERE cloud_uid IS NULL OR TRIM(cloud_uid) = ''
    ''');
  }

  Future<void> _createUserProductPricesTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS user_product_prices (
        user_key TEXT NOT NULL,
        product_code TEXT NOT NULL,
        price REAL NOT NULL,
        updated_at INTEGER NOT NULL,
        cloud_dirty INTEGER NOT NULL DEFAULT 1,
        PRIMARY KEY (user_key, product_code)
      )
    ''');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_user_prices_dirty ON user_product_prices(cloud_dirty)');
  }

  Future<void> _createStockMovementsTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS stock_movements (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        cloud_uid TEXT,
        product_id INTEGER,
        product_code TEXT NOT NULL,
        product_name TEXT NOT NULL,
        type TEXT NOT NULL,
        quantity INTEGER NOT NULL,
        stock_before INTEGER,
        stock_after INTEGER,
        remark TEXT,
        order_no TEXT,
        created_by_user_id INTEGER,
        created_by_phone TEXT,
        created_by_name TEXT,
        created_at INTEGER NOT NULL,
        cloud_dirty INTEGER NOT NULL DEFAULT 1
      )
    ''');
    await db.execute(
        'CREATE UNIQUE INDEX IF NOT EXISTS uk_stock_movements_cloud_uid ON stock_movements(cloud_uid)');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_stock_movements_dirty ON stock_movements(cloud_dirty)');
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
    if (oldV < 7) {
      await db.execute('ALTER TABLE products ADD COLUMN deleted_at INTEGER');
      await db.execute('ALTER TABLE orders ADD COLUMN deleted_at INTEGER');
      await db.execute(
          'ALTER TABLE product_categories ADD COLUMN deleted_at INTEGER');
    }
    if (oldV < 8) {
      await db.execute(
          'ALTER TABLE orders ADD COLUMN is_paid INTEGER NOT NULL DEFAULT 0');
      await db.execute(
          'ALTER TABLE orders ADD COLUMN is_picked_up INTEGER NOT NULL DEFAULT 0');
      await db.execute(
          'ALTER TABLE orders ADD COLUMN is_delivered INTEGER NOT NULL DEFAULT 0');
      await db.execute('ALTER TABLE orders ADD COLUMN pickup_photo_path TEXT');
      await db.execute('ALTER TABLE orders ADD COLUMN delivery_photo_path TEXT');
    }
    if (oldV < 9) {
      await db.execute(
          'ALTER TABLE orders ADD COLUMN is_return INTEGER NOT NULL DEFAULT 0');
      await db.execute('ALTER TABLE orders ADD COLUMN return_for_date INTEGER');
    }
    if (oldV < 10) {
      await db.execute('ALTER TABLE orders ADD COLUMN ship_mode TEXT');
      await db.execute('ALTER TABLE orders ADD COLUMN tracking_no TEXT');
    }
    if (oldV < 11) {
      await db.execute(
          'ALTER TABLE orders ADD COLUMN is_shipped INTEGER NOT NULL DEFAULT 0');
      await db.execute('ALTER TABLE orders ADD COLUMN tracking_nos TEXT');
      await db.execute(
          'UPDATE orders SET is_shipped = is_delivered WHERE is_delivered = 1');
      await db.execute('UPDATE orders SET is_delivered = 0 WHERE is_shipped = 1');
      final rows = await db.query(
        'orders',
        columns: ['id', 'tracking_no'],
        where: "tracking_no IS NOT NULL AND TRIM(tracking_no) != ''",
      );
      for (final row in rows) {
        final no = (row['tracking_no'] as String).trim();
        await db.update(
          'orders',
          {'tracking_nos': jsonEncode([no])},
          where: 'id = ?',
          whereArgs: [row['id']],
        );
      }
    }
    if (oldV < 12) {
      await _createReturnPackagesTable(db);
    }
    if (oldV < 13) {
      // v12 已有 return_packages 表的库需要补 cloud_uid / cloud_dirty 列；
      // v11 及更早会先走 v12 的 _createReturnPackagesTable（新表自带云字段），
      // 但唯一索引仍需补，所以 v13 迁移幂等执行即可。
      await _upgradeReturnPackagesToV13(db);
    }
    if (oldV < 14) {
      // 给 orders / product_categories 加 cloud_dirty：
      // 防止本地刚改但还没推送的订单/分类被 pull 时的云端旧数据覆盖。
      await _upgradeAddCloudDirtyToV14(db);
    }
    if (oldV < 15) {
      // 给 user_product_prices 加 cloud_dirty + 索引，准备上云
      await _upgradeUserPricesToV15(db);
    }
    if (oldV < 16) {
      // 给 stock_movements 加 cloud_uid / cloud_dirty / 创建人字段，准备上云
      await _upgradeStockMovementsToV16(db);
    }
  }

  Future<void> _upgradeStockMovementsToV16(DatabaseExecutor db) async {
    final cols = await db.rawQuery('PRAGMA table_info(stock_movements)');
    final colNames = cols.map((r) => (r['name'] as String?) ?? '').toSet();
    if (!colNames.contains('cloud_uid')) {
      await db.execute(
        'ALTER TABLE stock_movements ADD COLUMN cloud_uid TEXT',
      );
    }
    if (!colNames.contains('cloud_dirty')) {
      await db.execute(
        'ALTER TABLE stock_movements ADD COLUMN cloud_dirty INTEGER NOT NULL DEFAULT 1',
      );
    }
    if (!colNames.contains('created_by_user_id')) {
      await db.execute(
        'ALTER TABLE stock_movements ADD COLUMN created_by_user_id INTEGER',
      );
    }
    if (!colNames.contains('created_by_phone')) {
      await db.execute(
        'ALTER TABLE stock_movements ADD COLUMN created_by_phone TEXT',
      );
    }
    if (!colNames.contains('created_by_name')) {
      await db.execute(
        'ALTER TABLE stock_movements ADD COLUMN created_by_name TEXT',
      );
    }
    await db.execute(
      'CREATE UNIQUE INDEX IF NOT EXISTS uk_stock_movements_cloud_uid ON stock_movements(cloud_uid)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_stock_movements_dirty ON stock_movements(cloud_dirty)',
    );
    // 老数据补 cloud_uid + 默认 dirty=1，下次同步会被推上去
    await db.execute('''
      UPDATE stock_movements
      SET cloud_uid = lower(hex(randomblob(16))),
          cloud_dirty = 1
      WHERE cloud_uid IS NULL OR TRIM(cloud_uid) = ''
    ''');
  }

  Future<void> _upgradeUserPricesToV15(DatabaseExecutor db) async {
    final cols = await db.rawQuery('PRAGMA table_info(user_product_prices)');
    final colNames = cols.map((r) => (r['name'] as String?) ?? '').toSet();
    if (!colNames.contains('cloud_dirty')) {
      await db.execute(
        'ALTER TABLE user_product_prices ADD COLUMN cloud_dirty INTEGER NOT NULL DEFAULT 1',
      );
    }
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_user_prices_dirty ON user_product_prices(cloud_dirty)',
    );
  }

  /// v14：给 orders + product_categories 增加 cloud_dirty 列（带索引）。
  Future<void> _upgradeAddCloudDirtyToV14(DatabaseExecutor db) async {
    for (final table in ['orders', 'product_categories']) {
      final cols = await db.rawQuery('PRAGMA table_info($table)');
      final colNames =
          cols.map((r) => (r['name'] as String?) ?? '').toSet();
      if (!colNames.contains('cloud_dirty')) {
        await db.execute(
          'ALTER TABLE $table ADD COLUMN cloud_dirty INTEGER NOT NULL DEFAULT 1',
        );
      }
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_${table}_dirty ON $table(cloud_dirty)',
      );
    }
    // 历史数据默认 dirty=1，下次上传/同步会被推到云端；如果已经在云端
    // 也无所谓（upsert 幂等）。
  }

  Future<void> _importCategoriesFromProductsInDb(Database db) async {
    final rows = await db.rawQuery(
      "SELECT DISTINCT category FROM products WHERE category IS NOT NULL AND TRIM(category) != '' AND $_activeOnly",
    );
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final r in rows) {
      final name = (r['category'] as String).trim();
      if (name.isEmpty) continue;
      if (await _categoryDisplayNameExists(db, name)) continue;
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
    var count = 0;
    for (final p in products) {
      // 云端拉回的商品：若本地回收站有同货号，先清除软删行再写入，避免「库里有数、商品库为空」
      final trashedId = await _trashedProductIdByCode(db, p.code);
      if (trashedId != null) {
        await db.delete('products', where: 'id = ?', whereArgs: [trashedId]);
      }
      batch.insert(
        'products',
        p.toMap()..remove('id'),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      count++;
    }
    if (count == 0) return 0;
    final res = await batch.commit(noResult: false);
    return res.length;
  }

  /// 从云端合并商品：业务字段以云端为准；仅保留本地 [stock]（设备侧库存）。
  Future<int> mergeProductsFromCloud(List<Product> incoming) async {
    if (incoming.isEmpty) return 0;
    final db = await database;
    var count = 0;
    for (final cloud in incoming) {
      if (cloud.code.trim().isEmpty) continue;
      final trashedId = await _trashedProductIdByCode(db, cloud.code);
      if (trashedId != null) {
        await db.delete('products', where: 'id = ?', whereArgs: [trashedId]);
      }
      final local = await findProductByCode(cloud.code);
      var toWrite = cloud;
      if (local != null && local.stock != null) {
        toWrite = cloud.copyWith(stock: local.stock);
      }
      if (local != null) {
        await db.update(
          'products',
          toWrite.toMap()..remove('id'),
          where: 'id = ?',
          whereArgs: [local.id],
        );
      } else {
        await db.insert(
          'products',
          toWrite.toMap()..remove('id'),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      count++;
    }
    return count;
  }

  /// 拉云端目录后：云端已不存在的活跃商品 → 本地软删（与订单 reconcile 同理）。
  Future<int> reconcileProductsMissingFromCloud(Set<String> cloudCodes) async {
    final db = await database;
    final rows = await db.query(
      'products',
      columns: ['id', 'code'],
      where: _activeOnly,
    );
    var n = 0;
    for (final row in rows) {
      final stored = (row['code'] as String?) ?? '';
      final display = TrashKeyHelper.decode(stored) ?? stored;
      if (cloudCodes.contains(display) || cloudCodes.contains(stored)) {
        continue;
      }
      final id = row['id'] as int?;
      if (id == null) continue;
      final r = await softDeleteProduct(id);
      if (r > 0) n++;
    }
    return n;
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
      "SELECT DISTINCT category FROM products WHERE category IS NOT NULL AND category != '' AND $_activeOnly ORDER BY category",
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
      where: _activeOnly,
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
        'cloud_dirty': 1,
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
          'cloud_dirty': 1,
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

  /// 软删除分类（移入回收站）
  Future<void> deleteCategory(int id, String name) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.update(
      'product_categories',
      {
        'deleted_at': now,
        'name': TrashKeyHelper.encode(id, name),
        'updated_at': now,
        'cloud_dirty': 1,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<int> countProductsInCategory(String name) async {
    final db = await database;
    final r = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM products WHERE category = ? AND $_activeOnly',
      [name],
    );
    return Sqflite.firstIntValue(r) ?? 0;
  }

  Future<void> replaceCategoriesFromCloud(List<ProductCategory> cloud) async {
    final db = await database;
    await db.transaction((txn) async {
      // 关键修复：不再无脑 `DELETE ... WHERE active`；本地 dirty=1（用户刚
      // 改/新建但还没上传成功）的分类要保留，否则会丢失用户编辑。
      await txn.delete(
        'product_categories',
        where: '$_activeOnly AND cloud_dirty = 0',
      );
      var order = 0;
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final c in cloud) {
        final name = c.name.trim();
        if (name.isEmpty) continue;
        final sortOrder = c.sortOrder != 0 ? c.sortOrder : order;
        final trashId = await _findTrashedCategoryId(txn, name);
        if (trashId != null) {
          await txn.update(
            'product_categories',
            {
              'name': name,
              'sort_order': sortOrder,
              'server_id': c.serverId,
              'updated_at': now,
              'deleted_at': null,
              'cloud_dirty': 0,
            },
            where: 'id = ?',
            whereArgs: [trashId],
          );
        } else if (!await _categoryDisplayNameExists(txn, name)) {
          await txn.insert('product_categories', {
            'name': name,
            'sort_order': sortOrder,
            'server_id': c.serverId,
            'updated_at': now,
            'cloud_dirty': 0,
          });
        } else {
          // 已存在；若是 dirty=1（本地有未推送的改动）就不覆盖名字/排序
          final localDirty = await txn.rawQuery(
            'SELECT cloud_dirty FROM product_categories '
            'WHERE name = ? AND deleted_at IS NULL LIMIT 1',
            [name],
          );
          final dirty = localDirty.isNotEmpty
              ? (Sqflite.firstIntValue(localDirty) ?? 0)
              : 0;
          if (dirty == 0) {
            await txn.update(
              'product_categories',
              {
                'sort_order': sortOrder,
                'server_id': c.serverId,
                'updated_at': now,
                'cloud_dirty': 0,
              },
              where: 'name = ? AND deleted_at IS NULL',
              whereArgs: [name],
            );
          }
        }
        order++;
      }
    });
  }

  /// 全量把活跃分类标记为已同步（uploadToCloud 成功后调用）。
  Future<int> markAllCategoriesSynced() async {
    final db = await database;
    return db.update(
      'product_categories',
      {'cloud_dirty': 0},
      where: '$_activeOnly AND cloud_dirty = 1',
    );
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
      // 退包登记同属业务数据；切账户/重置时一并清空
      await txn.execute(
          'DELETE FROM return_packages WHERE 1=1');
    });
  }

  Future<int> productCount() async {
    final db = await database;
    final r = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM products WHERE $_activeOnly',
    );
    return Sqflite.firstIntValue(r) ?? 0;
  }

  /// 关键字搜索：货号 / 品名 / 条码 / 规格
  Future<List<Product>> searchProducts(String keyword,
      {int limit = 50}) async {
    final db = await database;
    if (keyword.trim().isEmpty) {
      final rows = await db.query(
        'products',
        where: _activeOnly,
        orderBy: 'code ASC',
        limit: limit,
      );
      return rows.map(Product.fromMap).toList();
    }
    final kw = '%${keyword.trim()}%';
    final rows = await db.query(
      'products',
      where:
          '($_activeOnly) AND (code LIKE ? OR name LIKE ? OR barcode LIKE ? OR spec LIKE ?)',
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
        'cloud_dirty': 1,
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
          'cloud_dirty': 1,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  /// 列出指定 user_key 的所有 dirty 历史价（用于上云）。
  Future<List<Map<String, Object?>>> listDirtyUserPrices(
    String userKey, {
    int limit = 500,
  }) async {
    final db = await database;
    return db.query(
      'user_product_prices',
      where: 'user_key = ? AND cloud_dirty = 1',
      whereArgs: [userKey],
      orderBy: 'updated_at ASC',
      limit: limit,
    );
  }

  /// 上传成功后批量清 dirty。
  Future<int> markUserPricesSynced(
    String userKey,
    List<String> productCodes,
  ) async {
    if (productCodes.isEmpty) return 0;
    final db = await database;
    final placeholders = List.filled(productCodes.length, '?').join(',');
    return db.rawUpdate(
      'UPDATE user_product_prices SET cloud_dirty = 0 '
      'WHERE user_key = ? AND product_code IN ($placeholders)',
      [userKey, ...productCodes],
    );
  }

  /// 拉云端历史价：仅当云端 updated_at > 本地 updated_at（或本地不存在）
  /// 才覆盖；不影响 dirty=1 的本地待推记录。
  Future<int> upsertUserPriceFromCloud({
    required String userKey,
    required String productCode,
    required double price,
    required int updatedAtMs,
  }) async {
    final code = productCode.trim();
    if (code.isEmpty) return 0;
    final db = await database;
    return db.transaction<int>((txn) async {
      final existing = await txn.query(
        'user_product_prices',
        where: 'user_key = ? AND product_code = ?',
        whereArgs: [userKey, code],
        limit: 1,
      );
      if (existing.isEmpty) {
        return txn.insert('user_product_prices', {
          'user_key': userKey,
          'product_code': code,
          'price': price,
          'updated_at': updatedAtMs,
          'cloud_dirty': 0,
        });
      }
      final localDirty = _sqlInt(existing.first['cloud_dirty']);
      if (localDirty != 0) {
        return 0; // 待 push 的本地改动，由 runFullSync 在 push 后再 pull
      }
      return txn.update(
        'user_product_prices',
        {
          'price': price,
          'updated_at': updatedAtMs,
          'cloud_dirty': 0,
        },
        where: 'user_key = ? AND product_code = ?',
        whereArgs: [userKey, code],
      );
    });
  }

  /// 拉云端历史价后：云端已不存在的「已同步」本地行 → 删除。
  Future<int> reconcileUserPricesMissingFromCloud(
    String userKey,
    Set<String> cloudProductCodes,
  ) async {
    final db = await database;
    final rows = await db.query(
      'user_product_prices',
      columns: ['product_code'],
      where: 'user_key = ? AND cloud_dirty = 0',
      whereArgs: [userKey],
    );
    var n = 0;
    for (final row in rows) {
      final code = (row['product_code'] as String?)?.trim() ?? '';
      if (code.isEmpty || cloudProductCodes.contains(code)) continue;
      final r = await db.delete(
        'user_product_prices',
        where: 'user_key = ? AND product_code = ?',
        whereArgs: [userKey, code],
      );
      if (r > 0) n++;
    }
    return n;
  }

  /// 拉云端库存流水后：云端已不存在的「已同步」本地行 → 删除（与云端列表对齐）。
  Future<int> reconcileStockMovementsMissingFromCloud(
    Set<String> cloudUids,
  ) async {
    final db = await database;
    final rows = await db.query(
      'stock_movements',
      columns: ['id', 'cloud_uid'],
      where: 'cloud_dirty = 0',
    );
    var n = 0;
    for (final row in rows) {
      final uid = (row['cloud_uid'] as String?)?.trim() ?? '';
      if (uid.isEmpty || cloudUids.contains(uid)) continue;
      final r = await db.delete(
        'stock_movements',
        where: 'id = ?',
        whereArgs: [row['id']],
      );
      if (r > 0) n++;
    }
    return n;
  }

  Future<int> insertStockMovement(StockMovement m) async {
    final db = await database;
    final map = m.toMap()..remove('id');
    // 兼容老调用方未指定 cloud_uid/cloud_dirty 的情况
    map.putIfAbsent('cloud_dirty', () => 1);
    return db.insert('stock_movements', map);
  }

  /// 列出所有本地 dirty 的库存流水（用于上云）。
  Future<List<StockMovement>> listDirtyStockMovements({int limit = 500}) async {
    final db = await database;
    final rows = await db.query(
      'stock_movements',
      where: 'cloud_dirty = 1',
      orderBy: 'created_at ASC',
      limit: limit,
    );
    return rows
        .map((r) => StockMovement.fromMap(Map<String, Object?>.from(r)))
        .toList();
  }

  /// 上传成功后清 dirty。
  Future<int> markStockMovementSynced(String cloudUid) async {
    final uid = cloudUid.trim();
    if (uid.isEmpty) return 0;
    final db = await database;
    return db.update(
      'stock_movements',
      {'cloud_dirty': 0},
      where: 'cloud_uid = ?',
      whereArgs: [uid],
    );
  }

  /// 把云端流水写入本地（按 cloud_uid 幂等，已存在则跳过）。
  Future<int> upsertStockMovementFromCloud(StockMovement m) async {
    final uid = (m.cloudUid ?? '').trim();
    if (uid.isEmpty) return 0;
    final db = await database;
    return db.transaction<int>((txn) async {
      final existing = await txn.query(
        'stock_movements',
        columns: ['id', 'cloud_dirty'],
        where: 'cloud_uid = ?',
        whereArgs: [uid],
        limit: 1,
      );
      final map = m.toMap()
        ..remove('id')
        ..['cloud_dirty'] = 0;
      if (existing.isEmpty) {
        return txn.insert('stock_movements', map);
      }
      // 已存在：只更新 stock_after / remark 等少量字段（流水基本是只读历史，
      // 主要场景是兼容偶发的本地数据丢失重建）
      final id = existing.first['id'] as int;
      final localDirty = _sqlInt(existing.first['cloud_dirty']);
      if (localDirty != 0) return 0; // 本地有未推送的同 uid 行不覆盖
      return txn.update('stock_movements', map,
          where: 'id = ?', whereArgs: [id]);
    });
  }

  /// 库存流水的本地 dirty 总数。
  Future<int> countDirtyStockMovements() async {
    final db = await database;
    final r = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM stock_movements WHERE cloud_dirty = 1',
    );
    return Sqflite.firstIntValue(r) ?? 0;
  }

  /// 原子化调整库存：
  /// - 在单一事务中完成「读旧库存 → 校验 → 写新库存 → 记录流水」；
  /// - 出库时使用条件更新 `stock = stock - qty WHERE stock >= qty`，
  ///   保证多端并发下不会超卖；
  /// - 返回 `(after, ok, message)`，失败时 `ok=false` 且不写流水。
  ///
  /// `delta` > 0 入库，< 0 出库。
  Future<({bool ok, int after, String? message})> adjustStockAtomic({
    required int productId,
    required int delta,
    required StockMovementType type,
    String? remark,
    String? orderNo,
    int? createdByUserId,
    String? createdByPhone,
    String? createdByName,
  }) async {
    if (delta == 0) {
      return (ok: true, after: 0, message: '数量为 0');
    }
    final db = await database;
    return db.transaction((txn) async {
      final rows = await txn.query(
        'products',
        columns: ['id', 'code', 'name', 'stock'],
        where: 'id = ? AND $_activeOnly',
        whereArgs: [productId],
        limit: 1,
      );
      if (rows.isEmpty) {
        return (ok: false, after: 0, message: '商品不存在');
      }
      final code = _sqlStr(rows.first['code']);
      final name = _sqlStr(rows.first['name']);
      final rawStock = rows.first['stock'];
      if (rawStock == null) {
        // 首次入库：自动启用库存管理
        if (delta <= 0) {
          return (ok: false, after: 0, message: '该商品未启用库存管理');
        }
        const before = 0;
        final after = delta;
        final updated = await txn.update(
          'products',
          {
            'stock': after,
            'updated_at': DateTime.now().millisecondsSinceEpoch,
          },
          where: 'id = ? AND deleted_at IS NULL',
          whereArgs: [productId],
        );
        if (updated == 0) {
          return (ok: false, after: 0, message: '商品不存在');
        }
        await txn.insert(
          'stock_movements',
          StockMovement(
            cloudUid: _uuidGen.v4(),
            productId: productId,
            productCode: code,
            productName: name,
            type: type,
            quantity: delta,
            stockBefore: before,
            stockAfter: after,
            remark: remark,
            orderNo: orderNo,
            createdByUserId: createdByUserId,
            createdByPhone: createdByPhone,
            createdByName: createdByName,
            createdAt: DateTime.now(),
            cloudDirty: true,
          ).toMap()
            ..remove('id'),
        );
        return (ok: true, after: after, message: null);
      }
      final before = _sqlInt(rawStock);

      final int updated;
      if (delta > 0) {
        updated = await txn.rawUpdate(
          'UPDATE products SET stock = stock + ?, updated_at = ? '
          'WHERE id = ? AND deleted_at IS NULL',
          [delta, DateTime.now().millisecondsSinceEpoch, productId],
        );
      } else {
        final need = -delta;
        updated = await txn.rawUpdate(
          'UPDATE products SET stock = stock - ?, updated_at = ? '
          'WHERE id = ? AND deleted_at IS NULL AND stock >= ?',
          [need, DateTime.now().millisecondsSinceEpoch, productId, need],
        );
      }
      if (updated == 0) {
        return (ok: false, after: before, message: '库存不足（当前 $before）');
      }

      final after = before + delta;
      await txn.insert(
        'stock_movements',
        StockMovement(
          cloudUid: _uuidGen.v4(),
          productId: productId,
          productCode: code,
          productName: name,
          type: type,
          quantity: delta.abs(),
          stockBefore: before,
          stockAfter: after,
          remark: remark,
          orderNo: orderNo,
          createdByUserId: createdByUserId,
          createdByPhone: createdByPhone,
          createdByName: createdByName,
          createdAt: DateTime.now(),
          cloudDirty: true,
        ).toMap()
          ..remove('id'),
      );
      return (ok: true, after: after, message: null);
    });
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

  Future<List<StockMovement>> listStockMovementsByOrderNo(String orderNo) async {
    final no = orderNo.trim();
    if (no.isEmpty) return [];
    final db = await database;
    final rows = await db.query(
      'stock_movements',
      where: 'order_no = ?',
      whereArgs: [no],
      orderBy: 'id ASC',
    );
    return rows.map(StockMovement.fromMap).toList();
  }

  Future<Product?> findProductByCode(String code) async {
    final db = await database;
    final rows = await db.query(
      'products',
      where: 'code = ? AND $_activeOnly',
      whereArgs: [code],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Product.fromMap(rows.first);
  }

  // ============== 订单（Orders） ==============

  /// 保存订单 + 明细（事务）。
  ///
  /// 若 [Order.id] 或同 [orderNo] 已存在且未删除，则覆盖原订单与明细（不重复插入）。
  Future<int> saveOrder(Order order) async {
    final db = await database;
    return db.transaction<int>((txn) async {
      var orderId = order.id;
      if (orderId == null && order.orderNo.trim().isNotEmpty) {
        final existing = await txn.query(
          'orders',
          columns: ['id'],
          where: 'order_no = ? AND deleted_at IS NULL',
          whereArgs: [order.orderNo.trim()],
          limit: 1,
        );
        if (existing.isNotEmpty) {
          orderId = _sqlInt(existing.first['id']);
        }
      }

      final fullMap = order.toMap()..remove('id');
      // 任何写操作（新建/编辑）都标记为 dirty，等待 uploadOrder 成功后清零；
      // 防止 pull 时云端旧数据覆盖刚改但还没推送上去的本地变更。
      fullMap['cloud_dirty'] = 1;
      if (orderId == null) {
        orderId = await txn.insert('orders', fullMap);
      } else {
        final prev = await txn.query(
          'orders',
          columns: ['created_at'],
          where: 'id = ?',
          whereArgs: [orderId],
          limit: 1,
        );
        if (prev.isNotEmpty) {
          fullMap['created_at'] = prev.first['created_at'];
        }
        await txn.update(
          'orders',
          fullMap,
          where: 'id = ?',
          whereArgs: [orderId],
        );
        await txn.delete(
          'order_items',
          where: 'order_id = ?',
          whereArgs: [orderId],
        );
      }

      final batch = txn.batch();
      for (final item in order.items) {
        batch.insert(
          'order_items',
          item.toMap()..['order_id'] = orderId..remove('id'),
        );
      }
      await batch.commit(noResult: true);
      return orderId;
    });
  }

  Future<int> orderCount() async {
    final db = await database;
    final r = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM orders WHERE $_activeOnly',
    );
    return Sqflite.firstIntValue(r) ?? 0;
  }

  /// 按单号合并云端订单（重装后拉取、多端同步）。
  ///
  /// 关键策略：
  /// - 本地 `cloud_dirty=1` 的订单 **完全跳过** —— 用户已有本地修改但还未推送
  ///   成功，云端是旧数据，覆盖会丢失本地变更。下次 `uploadOrder` 成功会
  ///   把本地推到云端，再次 pull 时该订单就 dirty=0 可以接收云端覆盖。
  /// - 不存在的订单：直接按云端落地，dirty=0。
  /// - 存在且 dirty=0：用云端权威字段覆盖（履约/明细以云端为准，因为有可能
  ///   是其它设备/同事更新的）。
  Future<int> upsertOrderFromCloud(Order order) async {
    final db = await database;
    const cloudWritable = {
      'order_no',
      'customer_id',
      'customer_name',
      'customer_phone',
      'remark',
      'total_amount',
      'total_quantity',
      'created_by_user_id',
      'created_at',
      'updated_at',
      'is_paid',
      'is_shipped',
      'is_delivered',
      'tracking_nos',
      'tracking_no',
      'delivery_photo_path',
      'is_return',
      'return_for_date',
    };
    return db.transaction<int>((txn) async {
      // 注意：这里**不**带 deleted_at IS NULL 过滤。
      //
      // 旧实现：`order_no = ? AND deleted_at IS NULL`
      //   → 本地软删过的同号订单不会被命中，云端再 push 同 order_no 会被当
      //   成新单 insert，结果出现两条相同 order_no（一条软删一条活），统计
      //   /搜索/打印全都错乱。
      //
      // 新实现：按 order_no 全表唯一对应一行。命中后：
      //   - 本地软删 (deleted_at != null)：保持软删状态，但更新云端权威字段
      //     （履约、明细等）—— 万一用户从回收站还原也能拿到最新数据；
      //   - 本地 dirty=1：跳过覆盖，让本地等待 push；
      //   - 否则正常更新。
      final existing = await txn.query(
        'orders',
        columns: ['id', 'cloud_dirty', 'deleted_at'],
        where: 'order_no = ?',
        whereArgs: [order.orderNo],
        limit: 1,
      );
      final fullMap = order.toMap()..remove('id');
      late final int orderId;
      if (existing.isEmpty) {
        fullMap['cloud_dirty'] = 0;
        orderId = await txn.insert('orders', fullMap);
      } else {
        orderId = existing.first['id'] as int;
        final dirty = _sqlInt(existing.first['cloud_dirty']);
        if (dirty != 0) {
          return orderId;
        }
        final localDeletedAt = existing.first['deleted_at'];
        final partial = <String, Object?>{};
        fullMap.forEach((k, v) {
          if (cloudWritable.contains(k)) partial[k] = v;
        });
        partial['cloud_dirty'] = 0;
        // 本地软删时绝不能把 deleted_at 清掉
        if (localDeletedAt != null) {
          partial['deleted_at'] = localDeletedAt;
        }
        if (partial.isNotEmpty) {
          await txn.update('orders', partial,
              where: 'id = ?', whereArgs: [orderId]);
        }
        await txn.delete(
          'order_items',
          where: 'order_id = ?',
          whereArgs: [orderId],
        );
      }
      final batch = txn.batch();
      for (final item in order.items) {
        batch.insert(
          'order_items',
          item.toMap()..['order_id'] = orderId..remove('id'),
        );
      }
      await batch.commit(noResult: true);
      return orderId;
    });
  }

  /// 把某条订单标记为已同步（dirty=0）。
  Future<int> markOrderSyncedByOrderNo(String orderNo) async {
    final no = orderNo.trim();
    if (no.isEmpty) return 0;
    final db = await database;
    return db.update(
      'orders',
      {'cloud_dirty': 0},
      where: 'order_no = ?',
      whereArgs: [no],
    );
  }

  /// 按本地 id 清 dirty（软删后 order_no 已编码，用 id 更可靠）。
  Future<int> markOrderSyncedById(int id) async {
    final db = await database;
    return db.update(
      'orders',
      {'cloud_dirty': 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// 已软删但仍 dirty 的订单：应走云端 delete，不能 upload（否则会复活）。
  Future<List<({int id, String orderNoForCloud})>>
      listDirtyDeletedOrdersForCloudSync() async {
    final db = await database;
    final rows = await db.query(
      'orders',
      columns: ['id', 'order_no'],
      where: 'cloud_dirty = 1 AND deleted_at IS NOT NULL',
      orderBy: 'deleted_at ASC',
    );
    return rows
        .map((r) => (
              id: r['id'] as int,
              orderNoForCloud:
                  TrashKeyHelper.display((r['order_no'] as String?) ?? ''),
            ))
        .where((e) => e.orderNoForCloud.isNotEmpty)
        .toList();
  }

  /// 拉云端后对齐：云端已不存在的「已同步」本地活跃订单 → 本地软删。
  ///
  /// 典型场景：手机删单并调用了 `deleteOrderFromCloud`（云端硬删），
  /// 电脑 pull 时云端列表不含该单，但本地仍有旧缓存。
  ///
  /// [creatorUserId]：员工账号只 reconcile 自己的单，避免误删同事订单。
  Future<int> reconcileOrdersMissingFromCloud(
    Set<String> cloudOrderNos, {
    int? creatorUserId,
  }) async {
    if (cloudOrderNos.isEmpty) {
      // 云端无任何订单时，仅对「已同步」的活跃单全部软删（员工仅限本人）
      cloudOrderNos = {};
    }
    final db = await database;
    final where = <String>['deleted_at IS NULL', 'cloud_dirty = 0'];
    final args = <Object?>[];
    if (creatorUserId != null) {
      where.add('created_by_user_id = ?');
      args.add(creatorUserId);
    }
    final rows = await db.query(
      'orders',
      columns: ['id', 'order_no'],
      where: where.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
    );
    var n = 0;
    for (final row in rows) {
      final storedNo = (row['order_no'] as String?) ?? '';
      final displayNo = TrashKeyHelper.display(storedNo);
      if (cloudOrderNos.contains(displayNo) ||
          cloudOrderNos.contains(storedNo)) {
        continue;
      }
      final id = row['id'] as int;
      final r = await deleteOrder(id);
      if (r.rows > 0) {
        n++;
        // 云端已无此单，无需再 delete；清 dirty 避免重复处理
        await markOrderSyncedById(id);
      }
    }
    return n;
  }

  /// 列出所有本地 dirty=1 且未软删的订单（待上传正文，不含已删单）。
  Future<List<Order>> listDirtyOrders({int limit = 200}) async {
    final db = await database;
    final rows = await db.query(
      'orders',
      where: 'cloud_dirty = 1 AND deleted_at IS NULL',
      orderBy: 'created_at ASC',
      limit: limit,
    );
    final orders = <Order>[];
    for (final row in rows) {
      final id = row['id'] as int;
      final items = await db.query(
        'order_items',
        where: 'order_id = ?',
        whereArgs: [id],
      );
      orders.add(
        Order.fromMap(row, items: items.map(OrderItem.fromMap).toList()),
      );
    }
    return orders;
  }

  Future<List<Order>> recentOrders({int limit = 100, int? creatorUserId}) async {
    final db = await database;
    if (creatorUserId != null) {
      final rows = await db.query(
        'orders',
        where: 'created_by_user_id = ? AND $_activeOnly',
        whereArgs: [creatorUserId],
        orderBy: 'created_at DESC',
        limit: limit,
      );
      return rows.map((m) => Order.fromMap(m)).toList();
    }
    final rows = await db.query(
      'orders',
      where: _activeOnly,
      orderBy: 'created_at DESC',
      limit: limit,
    );
    return rows.map((m) => Order.fromMap(m)).toList();
  }

  Future<Order?> getOrderWithItems(int id, {bool includeDeleted = false}) async {
    final db = await database;
    final rows = await db.query(
      'orders',
      where: includeDeleted ? 'id = ?' : 'id = ? AND $_activeOnly',
      whereArgs: [id],
    );
    if (rows.isEmpty) return null;
    final items = await db.query('order_items',
        where: 'order_id = ?', whereArgs: [id]);
    return Order.fromMap(
      rows.first,
      items: items.map(OrderItem.fromMap).toList(),
    );
  }

  /// 软删除订单（移入回收站），并返回删除前真实单号供同步云端。
  Future<({int rows, String? orderNoForCloud})> deleteOrder(int id) async {
    final db = await database;
    final rows = await db.query('orders', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) return (rows: 0, orderNoForCloud: null);
    final row = rows.first;
    final storedNo = row['order_no'] as String;
    final realOrderNo = TrashKeyHelper.display(storedNo);
    final now = DateTime.now().millisecondsSinceEpoch;
    final n = await db.update(
      'orders',
      {
        'deleted_at': now,
        'order_no': TrashKeyHelper.encode(id, realOrderNo),
        'cloud_dirty': 1,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
    return (rows: n, orderNoForCloud: realOrderNo);
  }

  Future<int> countTrashedOrders({int? creatorUserId}) async {
    final db = await database;
    if (creatorUserId != null) {
      final r = await db.rawQuery(
        'SELECT COUNT(*) AS c FROM orders WHERE deleted_at IS NOT NULL AND created_by_user_id = ?',
        [creatorUserId],
      );
      return Sqflite.firstIntValue(r) ?? 0;
    }
    final r = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM orders WHERE deleted_at IS NOT NULL',
    );
    return Sqflite.firstIntValue(r) ?? 0;
  }

  Future<List<Order>> listTrashedOrders({int? creatorUserId}) async {
    final db = await database;
    if (creatorUserId != null) {
      final rows = await db.query(
        'orders',
        where: 'deleted_at IS NOT NULL AND created_by_user_id = ?',
        whereArgs: [creatorUserId],
        orderBy: 'deleted_at DESC',
      );
      return rows.map((m) => Order.fromMap(m)).toList();
    }
    final rows = await db.query(
      'orders',
      where: 'deleted_at IS NOT NULL',
      orderBy: 'deleted_at DESC',
    );
    return rows.map((m) => Order.fromMap(m)).toList();
  }

  Future<void> restoreOrder(int id) async {
    final db = await database;
    final rows = await db.query('orders', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) return;
    final orderNo = rows.first['order_no'] as String;
    await db.update(
      'orders',
      {
        'deleted_at': null,
        'order_no': TrashKeyHelper.decode(orderNo) ?? orderNo,
        'cloud_dirty': 1,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<int> purgeOrder(int id) async {
    final db = await database;
    return db.delete('orders', where: 'id = ?', whereArgs: [id]);
  }

  /// 软删除商品（移入回收站）
  Future<int> softDeleteProduct(int id) async {
    final db = await database;
    final rows = await db.query('products', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) return 0;
    final code = rows.first['code'] as String;
    final now = DateTime.now().millisecondsSinceEpoch;
    return db.update(
      'products',
      {
        'deleted_at': now,
        'code': TrashKeyHelper.encode(id, code),
        'updated_at': now,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<int> countTrashedProducts() async {
    final db = await database;
    final r = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM products WHERE deleted_at IS NOT NULL',
    );
    return Sqflite.firstIntValue(r) ?? 0;
  }

  Future<List<Product>> listTrashedProducts() async {
    final db = await database;
    final rows = await db.query(
      'products',
      where: 'deleted_at IS NOT NULL',
      orderBy: 'deleted_at DESC',
    );
    return rows.map(Product.fromMap).toList();
  }

  Future<void> restoreProduct(int id) async {
    final db = await database;
    final rows = await db.query('products', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) return;
    final code = rows.first['code'] as String;
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.update(
      'products',
      {
        'deleted_at': null,
        'code': TrashKeyHelper.decode(code) ?? code,
        'updated_at': now,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<int> purgeProduct(int id) async {
    final db = await database;
    return db.delete('products', where: 'id = ?', whereArgs: [id]);
  }

  Future<int> countTrashedCategories() async {
    final db = await database;
    final r = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM product_categories WHERE deleted_at IS NOT NULL',
    );
    return Sqflite.firstIntValue(r) ?? 0;
  }

  Future<List<ProductCategory>> listTrashedCategories() async {
    final db = await database;
    final rows = await db.query(
      'product_categories',
      where: 'deleted_at IS NOT NULL',
      orderBy: 'deleted_at DESC',
    );
    return rows.map(ProductCategory.fromMap).toList();
  }

  Future<void> restoreCategory(int id) async {
    final db = await database;
    final rows =
        await db.query('product_categories', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) return;
    final name = rows.first['name'] as String;
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.update(
      'product_categories',
      {
        'deleted_at': null,
        'name': TrashKeyHelper.decode(name) ?? name,
        'updated_at': now,
        'cloud_dirty': 1,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> purgeCategory(int id) async {
    final db = await database;
    final rows =
        await db.query('product_categories', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) return;
    final name = TrashKeyHelper.decode(rows.first['name'] as String) ??
        rows.first['name'] as String;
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

  Future<void> purgeAllTrashedOrders({int? creatorUserId}) async {
    final db = await database;
    if (creatorUserId != null) {
      await db.delete(
        'orders',
        where: 'deleted_at IS NOT NULL AND created_by_user_id = ?',
        whereArgs: [creatorUserId],
      );
    } else {
      await db.delete('orders', where: 'deleted_at IS NOT NULL');
    }
  }

  /// 列出回收站里的订单（用于批量清空时逐条通知云端硬删）。
  Future<List<({int id, String orderNo, int? createdByUserId})>>
      listTrashedOrdersMeta({int? creatorUserId}) async {
    final db = await database;
    final rows = await db.query(
      'orders',
      columns: ['id', 'order_no', 'created_by_user_id'],
      where: creatorUserId != null
          ? 'deleted_at IS NOT NULL AND created_by_user_id = ?'
          : 'deleted_at IS NOT NULL',
      whereArgs: creatorUserId != null ? [creatorUserId] : null,
    );
    return rows
        .map((r) => (
              id: r['id'] as int,
              orderNo: (r['order_no'] as String?) ?? '',
              createdByUserId: r['created_by_user_id'] as int?,
            ))
        .toList();
  }

  /// 列出所有客户名为空的订单（含回收站），用于一键清理脏单。
  ///
  /// 判定：`customer_name IS NULL OR TRIM(customer_name) = ''`。
  /// 同时把订单号返回，便于把云端对应记录一并清除。
  Future<List<({int id, String orderNo})>> listOrdersWithoutCustomer() async {
    final db = await database;
    final rows = await db.query(
      'orders',
      columns: ['id', 'order_no'],
      where: "customer_name IS NULL OR TRIM(customer_name) = ''",
    );
    return rows
        .map((r) => (
              id: r['id'] as int,
              orderNo: (r['order_no'] as String?) ?? '',
            ))
        .toList();
  }

  /// 一键清除本地所有客户名为空的订单（含明细 + 回收站行）。
  /// `order_items` 表通过 `order_id` 外键 ON DELETE CASCADE 自动级联。
  Future<int> purgeOrdersWithoutCustomer() async {
    final db = await database;
    return db.transaction<int>((txn) async {
      // 先收集 ids；order_items 用 FK CASCADE 自动跟随，但有些早期数据
      // 可能没建外键 → 这里手动清一次更保险。
      final rows = await txn.query(
        'orders',
        columns: ['id'],
        where: "customer_name IS NULL OR TRIM(customer_name) = ''",
      );
      if (rows.isEmpty) return 0;
      final ids = rows.map((r) => r['id'] as int).toList();
      final placeholders = List.filled(ids.length, '?').join(',');
      await txn.rawDelete(
        'DELETE FROM order_items WHERE order_id IN ($placeholders)',
        ids,
      );
      final n = await txn.rawDelete(
        'DELETE FROM orders WHERE id IN ($placeholders)',
        ids,
      );
      return n;
    });
  }

  Future<void> purgeAllTrashedProducts() async {
    final db = await database;
    await db.delete('products', where: 'deleted_at IS NOT NULL');
  }

  Future<void> purgeAllTrashedCategories() async {
    final db = await database;
    final rows = await db.query(
      'product_categories',
      where: 'deleted_at IS NOT NULL',
    );
    for (final row in rows) {
      await purgeCategory(row['id'] as int);
    }
  }

  // ============== 订单统计 / 筛选 ==============

  Future<int> updateOrderFulfillment(
    int id, {
    bool? isPaid,
    bool? isShipped,
    bool? isDelivered,
    String? trackingNosJson,
    String? trackingNoLegacy,
    String? deliveryPhotoPath,
    bool clearTrackingNos = false,
    bool clearDeliveryPhoto = false,
  }) async {
    final db = await database;
    final data = <String, Object?>{};
    if (isPaid != null) data['is_paid'] = isPaid ? 1 : 0;
    if (isShipped != null) data['is_shipped'] = isShipped ? 1 : 0;
    if (isDelivered != null) data['is_delivered'] = isDelivered ? 1 : 0;
    if (clearTrackingNos) {
      data['tracking_nos'] = null;
      data['tracking_no'] = null;
    } else if (trackingNosJson != null) {
      data['tracking_nos'] = trackingNosJson;
      data['tracking_no'] = trackingNoLegacy;
    }
    if (clearDeliveryPhoto) {
      data['delivery_photo_path'] = null;
    } else if (deliveryPhotoPath != null) {
      data['delivery_photo_path'] = deliveryPhotoPath;
    }
    if (data.isEmpty) return 0;
    data['ship_mode'] = null;
    data['cloud_dirty'] = 1;
    return db.update('orders', data, where: 'id = ?', whereArgs: [id]);
  }

  Future<List<Order>> queryOrders({
    DateTime? from,
    DateTime? to,
    int? creatorUserId,
    bool? isPaid,
    bool? isShipped,
    String? customerKeyword,
    String? productKeyword,
    String? searchKeyword,
    int limit = 5000,
  }) async {
    final db = await database;
    final where = <String>[_activeOnly];
    final args = <Object?>[];

    if (from != null) {
      where.add('created_at >= ?');
      args.add(from.millisecondsSinceEpoch);
    }
    if (to != null) {
      where.add('created_at <= ?');
      args.add(to.millisecondsSinceEpoch);
    }
    if (creatorUserId != null) {
      where.add('created_by_user_id = ?');
      args.add(creatorUserId);
    }
    if (isPaid != null) {
      where.add('is_paid = ?');
      args.add(isPaid ? 1 : 0);
    }
    if (isShipped != null) {
      if (isShipped) {
        where.add('(is_shipped = 1 OR is_delivered = 1)');
      } else {
        where.add('(is_shipped = 0 AND is_delivered = 0)');
      }
    }
    final search = searchKeyword?.trim();
    if (search != null && search.isNotEmpty) {
      final like = '%$search%';
      where.add(
        '''(
          customer_name LIKE ? OR customer_phone LIKE ?
          OR id IN (
            SELECT order_id FROM order_items
            WHERE product_name LIKE ? OR product_code LIKE ?
          )
        )''',
      );
      args.addAll([like, like, like, like]);
    } else {
      final kw = customerKeyword?.trim();
      if (kw != null && kw.isNotEmpty) {
        final like = '%$kw%';
        where.add('(customer_name LIKE ? OR customer_phone LIKE ?)');
        args.add(like);
        args.add(like);
      }
      final pk = productKeyword?.trim();
      if (pk != null && pk.isNotEmpty) {
        final like = '%$pk%';
        where.add(
          '''id IN (
            SELECT order_id FROM order_items
            WHERE product_name LIKE ? OR product_code LIKE ?
          )''',
        );
        args.add(like);
        args.add(like);
      }
    }

    final rows = await db.query(
      'orders',
      where: where.join(' AND '),
      whereArgs: args,
      orderBy: 'created_at DESC',
      limit: limit,
    );
    return rows.map((m) => Order.fromMap(m)).toList();
  }

  Future<({
    int orderCount,
    double totalAmount,
    int totalQty,
    int unpaidCount,
    double unpaidAmount,
  })> orderSummary({
    DateTime? from,
    DateTime? to,
    int? creatorUserId,
  }) async {
    final db = await database;
    final where = <String>[_activeOnly];
    final args = <Object?>[];
    if (from != null) {
      where.add('created_at >= ?');
      args.add(from.millisecondsSinceEpoch);
    }
    if (to != null) {
      where.add('created_at <= ?');
      args.add(to.millisecondsSinceEpoch);
    }
    if (creatorUserId != null) {
      where.add('created_by_user_id = ?');
      args.add(creatorUserId);
    }
    final clause = where.join(' AND ');
    final rows = await db.rawQuery(
      '''
      SELECT
        COUNT(*) AS c,
        COALESCE(SUM(total_amount), 0) AS amt,
        COALESCE(SUM(total_quantity), 0) AS qty,
        COALESCE(SUM(CASE WHEN is_paid = 0 THEN 1 ELSE 0 END), 0) AS unpaid_c,
        COALESCE(SUM(CASE WHEN is_paid = 0 THEN total_amount ELSE 0 END), 0) AS unpaid_amt
      FROM orders WHERE $clause
      ''',
      args,
    );
    final r = rows.first;
    return (
      orderCount: _sqlInt(r['c']),
      totalAmount: _sqlDouble(r['amt']),
      totalQty: _sqlInt(r['qty']),
      unpaidCount: _sqlInt(r['unpaid_c']),
      unpaidAmount: _sqlDouble(r['unpaid_amt']),
    );
  }

  Future<List<({String name, int count, double amount})>> salesByStaff({
    DateTime? from,
    DateTime? to,
    int? creatorUserId,
    int limit = 30,
  }) async {
    final db = await database;
    final where = <String>[_activeOnly];
    final args = <Object?>[];
    if (from != null) {
      where.add('created_at >= ?');
      args.add(from.millisecondsSinceEpoch);
    }
    if (to != null) {
      where.add('created_at <= ?');
      args.add(to.millisecondsSinceEpoch);
    }
    if (creatorUserId != null) {
      where.add('created_by_user_id = ?');
      args.add(creatorUserId);
    }
    final clause = where.join(' AND ');
    final rows = await db.rawQuery(
      '''
      SELECT COALESCE(NULLIF(created_by_name, ''), created_by_phone, '未知') AS n,
             COUNT(*) AS c, COALESCE(SUM(total_amount), 0) AS amt
      FROM orders WHERE $clause
      GROUP BY n ORDER BY amt DESC LIMIT ?
      ''',
      [...args, limit],
    );
    return rows
        .map((r) => (
              name: _sqlStr(r['n'], '未知'),
              count: _sqlInt(r['c']),
              amount: _sqlDouble(r['amt']),
            ))
        .toList();
  }

  Future<List<({String name, int count, double amount})>> salesByCustomer({
    DateTime? from,
    DateTime? to,
    int? creatorUserId,
    int limit = 30,
  }) async {
    final db = await database;
    final where = <String>["$_activeOnly AND customer_name IS NOT NULL AND TRIM(customer_name) != ''"];
    final args = <Object?>[];
    if (from != null) {
      where.add('created_at >= ?');
      args.add(from.millisecondsSinceEpoch);
    }
    if (to != null) {
      where.add('created_at <= ?');
      args.add(to.millisecondsSinceEpoch);
    }
    if (creatorUserId != null) {
      where.add('created_by_user_id = ?');
      args.add(creatorUserId);
    }
    final clause = where.join(' AND ');
    final rows = await db.rawQuery(
      '''
      SELECT customer_name AS n, COUNT(*) AS c, COALESCE(SUM(total_amount), 0) AS amt
      FROM orders WHERE $clause
      GROUP BY customer_name ORDER BY amt DESC LIMIT ?
      ''',
      [...args, limit],
    );
    return rows
        .map((r) => (
              name: _sqlStr(r['n']),
              count: _sqlInt(r['c']),
              amount: _sqlDouble(r['amt']),
            ))
        .toList();
  }

  Future<List<({String code, double qty, double amount})>> salesByProductCode({
    DateTime? from,
    DateTime? to,
    int? creatorUserId,
    int limit = 30,
  }) async {
    final db = await database;
    final where = <String>['o.deleted_at IS NULL'];
    final args = <Object?>[];
    if (from != null) {
      where.add('o.created_at >= ?');
      args.add(from.millisecondsSinceEpoch);
    }
    if (to != null) {
      where.add('o.created_at <= ?');
      args.add(to.millisecondsSinceEpoch);
    }
    if (creatorUserId != null) {
      where.add('o.created_by_user_id = ?');
      args.add(creatorUserId);
    }
    final clause = where.join(' AND ');
    final rows = await db.rawQuery(
      '''
      SELECT COALESCE(NULLIF(TRIM(i.product_code), ''), '(无货号)') AS code,
             COALESCE(SUM(i.quantity), 0) AS qty,
             COALESCE(SUM(i.subtotal), 0) AS amt
      FROM order_items i
      INNER JOIN orders o ON o.id = i.order_id
      WHERE $clause
      GROUP BY code ORDER BY amt DESC LIMIT ?
      ''',
      [...args, limit],
    );
    return rows
        .map((r) => (
              code: _sqlStr(r['code'], '(无货号)'),
              qty: _sqlDouble(r['qty']),
              amount: _sqlDouble(r['amt']),
            ))
        .toList();
  }

  Future<List<({DateTime day, int count, double amount})>> salesByDay({
    required DateTime from,
    required DateTime to,
    int? creatorUserId,
  }) async {
    final db = await database;
    final where = <String>[_activeOnly, 'created_at >= ?', 'created_at <= ?'];
    final args = <Object?>[from.millisecondsSinceEpoch, to.millisecondsSinceEpoch];
    if (creatorUserId != null) {
      where.add('created_by_user_id = ?');
      args.add(creatorUserId);
    }
    final clause = where.join(' AND ');
    final rows = await db.rawQuery(
      '''
      SELECT date(created_at / 1000, 'unixepoch', 'localtime') AS d,
             COUNT(*) AS c, COALESCE(SUM(total_amount), 0) AS amt
      FROM orders
      WHERE $clause
      GROUP BY d ORDER BY d ASC
      ''',
      args,
    );
    final out = <({DateTime day, int count, double amount})>[];
    for (final r in rows) {
      final dStr = _sqlStr(r['d']);
      if (dStr.isEmpty) continue;
      try {
        out.add((
          day: DateTime.parse(dStr),
          count: _sqlInt(r['c']),
          amount: _sqlDouble(r['amt']),
        ));
      } catch (_) {
        // 跳过 Web/SQLite 偶发的非法日期行
      }
    }
    return out;
  }

  // ============== 退包登记（return_packages） ==============

  /// 仅返回未软删的活跃记录
  static const _returnPackageActive = 'deleted_at IS NULL';

  /// 新建退包登记。
  /// 调用方应在 [ReturnPackage] 里预生成 `cloud_uid` 并保持 `cloud_dirty=true`，
  /// 这里只做 sqlite 插入，业务校验在 [ReturnPackageService] 完成。
  Future<int> insertReturnPackage(ReturnPackage pkg) async {
    final db = await database;
    final map = pkg.toMap()..remove('id');
    // 双保险：任何走到 insert 的路径都视为需要同步
    map['cloud_dirty'] = 1;
    return db.insert('return_packages', map);
  }

  /// 全量更新（用于编辑保存）。一律设 dirty=1。
  Future<int> updateReturnPackage(ReturnPackage pkg) async {
    if (pkg.id == null) return 0;
    final db = await database;
    final map = pkg.toMap()..remove('id');
    map['cloud_dirty'] = 1;
    return db.update(
      'return_packages',
      map,
      where: 'id = ?',
      whereArgs: [pkg.id],
    );
  }

  /// 列表查询：按 [creatorUserId] 过滤创建人；[filter] 控制状态；[keyword] 搜单号/货号；
  /// [from]/[to] 按登记时间（created_at）区间过滤（含起止日全天）。
  Future<List<ReturnPackage>> listReturnPackages({
    int? creatorUserId,
    ReturnPackageFilter filter = ReturnPackageFilter.all,
    String? keyword,
    DateTime? from,
    DateTime? to,
    int limit = 500,
  }) async {
    final db = await database;
    final where = <String>[_returnPackageActive];
    final args = <Object?>[];

    if (creatorUserId != null) {
      where.add('created_by_user_id = ?');
      args.add(creatorUserId);
    }
    switch (filter) {
      case ReturnPackageFilter.pending:
        where.add('is_handled = 0');
        break;
      case ReturnPackageFilter.handled:
        where.add('is_handled = 1');
        break;
      case ReturnPackageFilter.all:
        break;
    }
    if (from != null) {
      final start = DateTime(from.year, from.month, from.day);
      where.add('created_at >= ?');
      args.add(start.millisecondsSinceEpoch);
    }
    if (to != null) {
      final end = DateTime(to.year, to.month, to.day, 23, 59, 59, 999);
      where.add('created_at <= ?');
      args.add(end.millisecondsSinceEpoch);
    }
    final kw = keyword?.trim();
    if (kw != null && kw.isNotEmpty) {
      final like = '%$kw%';
      where.add('(tracking_no LIKE ? OR carrier LIKE ? OR items_json LIKE ?)');
      args.addAll([like, like, like]);
    }

    final rows = await db.query(
      'return_packages',
      where: where.join(' AND '),
      whereArgs: args,
      orderBy: 'is_handled ASC, created_at DESC',
      limit: limit,
    );
    return rows.map(ReturnPackage.fromMap).toList();
  }

  /// 统计符合筛选条件的活跃退包数量（用于按时间删除前预览）。
  Future<int> countReturnPackages({
    ReturnPackageFilter filter = ReturnPackageFilter.all,
    DateTime? from,
    DateTime? to,
  }) async {
    final db = await database;
    final where = <String>[_returnPackageActive];
    final args = <Object?>[];
    switch (filter) {
      case ReturnPackageFilter.pending:
        where.add('is_handled = 0');
        break;
      case ReturnPackageFilter.handled:
        where.add('is_handled = 1');
        break;
      case ReturnPackageFilter.all:
        break;
    }
    if (from != null) {
      final start = DateTime(from.year, from.month, from.day);
      where.add('created_at >= ?');
      args.add(start.millisecondsSinceEpoch);
    }
    if (to != null) {
      final end = DateTime(to.year, to.month, to.day, 23, 59, 59, 999);
      where.add('created_at <= ?');
      args.add(end.millisecondsSinceEpoch);
    }
    final r = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM return_packages WHERE ${where.join(' AND ')}',
      args,
    );
    return Sqflite.firstIntValue(r) ?? 0;
  }

  Future<ReturnPackage?> getReturnPackage(int id) async {
    final db = await database;
    final rows = await db.query(
      'return_packages',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return ReturnPackage.fromMap(rows.first);
  }

  /// 标记已处理（写 is_handled=1 与 handled_at；幂等：再次调用无副作用）。
  Future<int> markReturnPackageHandled(int id) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    return db.update(
      'return_packages',
      {
        'is_handled': 1,
        'handled_at': now,
        'updated_at': now,
        'cloud_dirty': 1,
      },
      where: 'id = ? AND is_handled = 0',
      whereArgs: [id],
    );
  }

  /// 软删除（移入回收站）。同步标记 dirty，让云端把 deleted_at 写入归档。
  Future<int> softDeleteReturnPackage(int id) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    return db.update(
      'return_packages',
      {
        'deleted_at': now,
        'updated_at': now,
        'cloud_dirty': 1,
      },
      where: 'id = ? AND deleted_at IS NULL',
      whereArgs: [id],
    );
  }

  /// 批量软删除（移入回收站）。
  Future<int> softDeleteReturnPackagesByIds(List<int> ids) async {
    if (ids.isEmpty) return 0;
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final placeholders = List.filled(ids.length, '?').join(',');
    return db.rawUpdate(
      'UPDATE return_packages SET deleted_at = ?, updated_at = ?, cloud_dirty = 1 '
      'WHERE id IN ($placeholders) AND deleted_at IS NULL',
      [now, now, ...ids],
    );
  }

  /// 按登记时间区间批量软删除（含起止日全天）。
  Future<int> softDeleteReturnPackagesInRange({
    required DateTime from,
    required DateTime to,
    ReturnPackageFilter filter = ReturnPackageFilter.all,
  }) async {
    final db = await database;
    final where = <String>[_returnPackageActive];
    final args = <Object?>[];
    switch (filter) {
      case ReturnPackageFilter.pending:
        where.add('is_handled = 0');
        break;
      case ReturnPackageFilter.handled:
        where.add('is_handled = 1');
        break;
      case ReturnPackageFilter.all:
        break;
    }
    final start = DateTime(from.year, from.month, from.day);
    final end = DateTime(to.year, to.month, to.day, 23, 59, 59, 999);
    where.add('created_at >= ?');
    args.add(start.millisecondsSinceEpoch);
    where.add('created_at <= ?');
    args.add(end.millisecondsSinceEpoch);
    final now = DateTime.now().millisecondsSinceEpoch;
    return db.rawUpdate(
      'UPDATE return_packages SET deleted_at = ?, updated_at = ?, cloud_dirty = 1 '
      'WHERE ${where.join(' AND ')}',
      [now, now, ...args],
    );
  }

  /// 列出符合时间区间且未软删的退包 id（批量删除后用于上云）。
  Future<List<int>> listReturnPackageIdsInRange({
    required DateTime from,
    required DateTime to,
    ReturnPackageFilter filter = ReturnPackageFilter.all,
  }) async {
    final list = await listReturnPackages(
      filter: filter,
      from: from,
      to: to,
      limit: 10000,
    );
    return list.map((p) => p.id).whereType<int>().toList();
  }

  Future<int> countTrashedReturnPackages({int? creatorUserId}) async {
    final db = await database;
    if (creatorUserId != null) {
      final r = await db.rawQuery(
        'SELECT COUNT(*) AS c FROM return_packages WHERE deleted_at IS NOT NULL AND created_by_user_id = ?',
        [creatorUserId],
      );
      return Sqflite.firstIntValue(r) ?? 0;
    }
    final r = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM return_packages WHERE deleted_at IS NOT NULL',
    );
    return Sqflite.firstIntValue(r) ?? 0;
  }

  Future<List<ReturnPackage>> listTrashedReturnPackages({int? creatorUserId}) async {
    final db = await database;
    if (creatorUserId != null) {
      final rows = await db.query(
        'return_packages',
        where: 'deleted_at IS NOT NULL AND created_by_user_id = ?',
        whereArgs: [creatorUserId],
        orderBy: 'deleted_at DESC',
      );
      return rows.map(ReturnPackage.fromMap).toList();
    }
    final rows = await db.query(
      'return_packages',
      where: 'deleted_at IS NOT NULL',
      orderBy: 'deleted_at DESC',
    );
    return rows.map(ReturnPackage.fromMap).toList();
  }

  Future<void> restoreReturnPackage(int id) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.update(
      'return_packages',
      {'deleted_at': null, 'updated_at': now, 'cloud_dirty': 1},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<int> purgeReturnPackage(int id) async {
    final db = await database;
    return db.delete('return_packages', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> purgeAllTrashedReturnPackages({int? creatorUserId}) async {
    final db = await database;
    if (creatorUserId != null) {
      await db.delete(
        'return_packages',
        where: 'deleted_at IS NOT NULL AND created_by_user_id = ?',
        whereArgs: [creatorUserId],
      );
    } else {
      await db.delete('return_packages', where: 'deleted_at IS NOT NULL');
    }
  }

  /// 列出所有 cloud_dirty=1 的退包记录（含软删/已处理；不含 purge 掉的）。
  /// 用于 `ReturnPackageSyncService.pushDirty()` 批量同步本地变更到云端。
  Future<List<ReturnPackage>> listDirtyReturnPackages() async {
    final db = await database;
    final rows = await db.query(
      'return_packages',
      where: 'cloud_dirty = 1',
      orderBy: 'updated_at ASC',
    );
    return rows.map(ReturnPackage.fromMap).toList();
  }

  /// 按 cloud_uid 查找本地记录（云端 pull 时按 UID 匹配本地）。
  Future<ReturnPackage?> findReturnPackageByCloudUid(String uid) async {
    final key = uid.trim();
    if (key.isEmpty) return null;
    final db = await database;
    final rows = await db.query(
      'return_packages',
      where: 'cloud_uid = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return ReturnPackage.fromMap(rows.first);
  }

  /// 将本地某条记录标记为「已同步」（cloud_dirty=0）。
  /// 不修改其它字段；幂等。
  Future<void> markReturnPackageSynced(int id) async {
    final db = await database;
    await db.update(
      'return_packages',
      {'cloud_dirty': 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// 仅当 [updated_at] 仍为推送时的值才清 dirty。
  ///
  /// 防止「旧 push 飞行中、本地又 markHandled」时误清 dirty，导致
  /// 已处理状态永远不上云。
  Future<int> markReturnPackageSyncedIfUnchanged(
    int id, {
    required int expectedUpdatedAtMs,
  }) async {
    final db = await database;
    return db.update(
      'return_packages',
      {'cloud_dirty': 0},
      where: 'id = ? AND updated_at = ?',
      whereArgs: [id, expectedUpdatedAtMs],
    );
  }

  /// 云端 → 本地 upsert：按 cloud_uid 匹配；存在则覆盖业务字段并清 dirty；
  /// 不存在则插入（保留传入 cloud_uid + cloud_dirty=0）。
  ///
  /// 注意：调用方应在 pull 时**跳过本地 dirty=1 的记录**，避免覆盖本地未推送修改。
  Future<int> upsertReturnPackageFromCloud(ReturnPackage cloudPkg) async {
    final uid = (cloudPkg.cloudUid ?? '').trim();
    if (uid.isEmpty) return 0;
    final db = await database;
    final existing = await db.query(
      'return_packages',
      columns: ['id', 'cloud_dirty'],
      where: 'cloud_uid = ?',
      whereArgs: [uid],
      limit: 1,
    );
    final map = cloudPkg.toMap()
      ..remove('id')
      ..['cloud_dirty'] = 0;
    if (existing.isEmpty) {
      return db.insert('return_packages', map);
    }
    final localDirty = (existing.first['cloud_dirty'] as int?) ?? 0;
    // 云端已软删/硬删场景：团队其它端删除须覆盖本地（即使本地 dirty=1）
    final cloudDeleted = cloudPkg.deletedAt != null;
    if (localDirty == 1 && !cloudDeleted) {
      return 0;
    }
    return db.update(
      'return_packages',
      map,
      where: 'cloud_uid = ?',
      whereArgs: [uid],
    );
  }

  /// 拉云端后：云端已不存在的「已同步」本地退包 → 物理删除本地缓存行。
  Future<int> reconcileReturnPackagesMissingFromCloud(
    Set<String> cloudUids,
  ) async {
    final db = await database;
    final rows = await db.query(
      'return_packages',
      columns: ['id', 'cloud_uid'],
      where: 'cloud_dirty = 0',
    );
    var n = 0;
    for (final row in rows) {
      final uid = (row['cloud_uid'] as String?)?.trim() ?? '';
      if (uid.isEmpty || cloudUids.contains(uid)) continue;
      final r = await db.delete(
        'return_packages',
        where: 'id = ?',
        whereArgs: [row['id']],
      );
      if (r > 0) n++;
    }
    return n;
  }

  /// 物理删除本地记录（云端 purge 后用，与回收站 purge 等价）。
  Future<int> purgeReturnPackageByCloudUid(String uid) async {
    final key = uid.trim();
    if (key.isEmpty) return 0;
    final db = await database;
    return db.delete(
      'return_packages',
      where: 'cloud_uid = ?',
      whereArgs: [key],
    );
  }

  /// 把记录置为 dirty=1（写操作后内部调用，避免在 Service 层手写 SQL）。
  Future<void> markReturnPackageDirty(int id) async {
    final db = await database;
    await db.update(
      'return_packages',
      {'cloud_dirty': 1},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// 给一条已存在记录补写 cloud_uid（如老库迁移漏掉、或 service 层补写）。
  Future<void> setReturnPackageCloudUid(int id, String uid) async {
    final key = uid.trim();
    if (key.isEmpty) return;
    final db = await database;
    await db.update(
      'return_packages',
      {'cloud_uid': key, 'cloud_dirty': 1},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  // ============== 客户对账（保持原位置） ==============

  Future<List<Order>> ordersForCustomerStatement({
    required String customerName,
    DateTime? from,
    DateTime? to,
    bool unpaidOnly = false,
    int? creatorUserId,
  }) async {
    final db = await database;
    final where = <String>[_activeOnly, 'customer_name = ?'];
    final args = <Object?>[customerName.trim()];
    if (from != null) {
      where.add('created_at >= ?');
      args.add(from.millisecondsSinceEpoch);
    }
    if (to != null) {
      where.add('created_at <= ?');
      args.add(to.millisecondsSinceEpoch);
    }
    if (unpaidOnly) {
      where.add('is_paid = 0');
    }
    if (creatorUserId != null) {
      where.add('created_by_user_id = ?');
      args.add(creatorUserId);
    }
    final rows = await db.query(
      'orders',
      where: where.join(' AND '),
      whereArgs: args,
      orderBy: 'created_at ASC',
    );
    final orders = <Order>[];
    for (final row in rows) {
      final id = row['id'] as int;
      final items = await db.query('order_items', where: 'order_id = ?', whereArgs: [id]);
      orders.add(Order.fromMap(row, items: items.map(OrderItem.fromMap).toList()));
    }
    return orders;
  }
}
