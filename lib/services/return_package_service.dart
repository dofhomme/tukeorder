import 'package:uuid/uuid.dart';

import '../models/return_package.dart';
import 'data_change_notifier.dart';
import 'database_service.dart';
import 'permission_service.dart';
import 'return_package_sync_service.dart';

/// 退包登记业务封装：
/// - 所有用户均可增 / 改 / 删 / 标记已处理
/// - 已处理后实体本身只读，但仍允许删除（移入回收站）
/// - 删除走回收站二次处理（与订单一致）
/// - 任何写操作后会 **fire-and-forget** 推送到云端：
///   失败也不阻断 UI，下次登录或 [ReturnPackageSyncService.runFullSync]
///   会重试把所有 `cloud_dirty=1` 的记录补推上去
class ReturnPackageService {
  ReturnPackageService._();
  static final ReturnPackageService instance = ReturnPackageService._();

  static const _uuid = Uuid();

  DatabaseService get _db => DatabaseService.instance;
  ReturnPackageSyncService get _sync => ReturnPackageSyncService.instance;

  /// 拉取活跃列表
  Future<List<ReturnPackage>> list({
    ReturnPackageFilter filter = ReturnPackageFilter.all,
    String? keyword,
  }) {
    return _db.listReturnPackages(
      filter: filter,
      keyword: keyword,
    );
  }

  Future<ReturnPackage?> getById(int id) => _db.getReturnPackage(id);

  /// 新建：自动注入当前登录用户信息（createdBy）+ 生成 cloud_uid。
  Future<int> create({
    required String trackingNo,
    String? carrier,
    int packageCount = 1,
    List<ReturnPackageItem> items = const [],
    String? remark,
  }) async {
    final now = DateTime.now();
    final profile = PermissionService.profile;
    final displayName = profile.displayName.trim().isNotEmpty
        ? profile.displayName.trim()
        : (profile.phone ?? '');
    final pkg = ReturnPackage(
      cloudUid: _uuid.v4(),
      trackingNo: trackingNo.trim(),
      carrier: (carrier?.trim().isEmpty ?? true) ? null : carrier!.trim(),
      packageCount: packageCount.clamp(1, 9999),
      items: items
          .where((e) => e.productCode.trim().isNotEmpty && e.quantity > 0)
          .toList(),
      remark: (remark?.trim().isEmpty ?? true) ? null : remark!.trim(),
      isHandled: false,
      createdByUserId: profile.userId,
      createdByPhone: profile.phone,
      createdByName: displayName.isNotEmpty ? displayName : null,
      createdAt: now,
      updatedAt: now,
      cloudDirty: true,
    );
    final id = await _db.insertReturnPackage(pkg);
    if (id > 0) {
      final pushed = await _db.getReturnPackage(id);
      if (pushed != null) await _sync.pushOne(pushed);
      DataChangeNotifier.instance.returnPackages.bump();
    }
    return id;
  }

  /// 更新：仅在未处理时允许；已处理记录被尝试更新时会被拦下返回 false。
  Future<bool> update(ReturnPackage pkg) async {
    if (pkg.id == null) return false;
    final exist = await _db.getReturnPackage(pkg.id!);
    if (exist == null) return false;
    if (exist.isHandled) return false; // 已处理只读
    // 若历史记录缺 cloud_uid（来自更早版本），首次更新时补上
    final ensuredUid =
        (pkg.cloudUid ?? exist.cloudUid ?? _uuid.v4()).toString();
    final next = pkg.copyWith(
      cloudUid: ensuredUid,
      updatedAt: DateTime.now(),
      cloudDirty: true,
    );
    final rows = await _db.updateReturnPackage(next);
    if (rows > 0) {
      final pushed = await _db.getReturnPackage(pkg.id!);
      if (pushed != null) await _sync.pushOne(pushed);
      DataChangeNotifier.instance.returnPackages.bump();
    }
    return rows > 0;
  }

  /// 标记已处理（只允许从未处理 → 已处理；不可反向）
  Future<bool> markHandled(int id) async {
    final rows = await _db.markReturnPackageHandled(id);
    if (rows > 0) {
      await _ensureCloudUid(id);
      DataChangeNotifier.instance.returnPackages.bump();
      // 已处理是关键状态，必须 await 推上云（不能仅 fire-and-forget）
      final pkg = await _db.getReturnPackage(id);
      if (pkg != null) {
        await _sync.pushOne(pkg);
      }
    }
    return rows > 0;
  }

  /// 软删除（移入回收站）
  Future<bool> softDelete(int id) async {
    final rows = await _db.softDeleteReturnPackage(id);
    if (rows > 0) {
      await _ensureCloudUid(id);
      final pushed = await _db.getReturnPackage(id);
      if (pushed != null) await _sync.pushOne(pushed);
      DataChangeNotifier.instance.returnPackages.bump();
    }
    return rows > 0;
  }

  /// 批量软删除（移入回收站）。
  Future<int> softDeleteMany(List<int> ids) async {
    if (ids.isEmpty) return 0;
    for (final id in ids) {
      await _ensureCloudUid(id);
    }
    final rows = await _db.softDeleteReturnPackagesByIds(ids);
    if (rows > 0) {
      for (final id in ids) {
        final pushed = await _db.getReturnPackage(id);
        if (pushed != null) await _sync.pushOne(pushed);
      }
      DataChangeNotifier.instance.returnPackages.bump();
    }
    return rows;
  }

  /// 按登记时间区间批量软删除（含起止日全天；可选当前列表筛选状态）。
  Future<int> softDeleteByDateRange({
    required DateTime from,
    required DateTime to,
    ReturnPackageFilter filter = ReturnPackageFilter.all,
  }) async {
    final ids = await _db.listReturnPackageIdsInRange(
      from: from,
      to: to,
      filter: filter,
    );
    return softDeleteMany(ids);
  }

  /// 预览：时间区间内将删除多少条（不含已软删）。
  Future<int> countInDateRange({
    required DateTime from,
    required DateTime to,
    ReturnPackageFilter filter = ReturnPackageFilter.all,
  }) =>
      _db.countReturnPackages(from: from, to: to, filter: filter);

  /// 回收站列表
  Future<List<ReturnPackage>> listTrash() => _db.listTrashedReturnPackages();

  Future<int> countTrash() => _db.countTrashedReturnPackages();

  Future<bool> restore(int id) async {
    await _db.restoreReturnPackage(id);
    await _ensureCloudUid(id);
    final pushed = await _db.getReturnPackage(id);
    if (pushed != null) await _sync.pushOne(pushed);
    DataChangeNotifier.instance.returnPackages.bump();
    return true;
  }

  /// 永久删除（回收站 → 不可恢复）。
  /// 顺序：先云端硬删成功，再删本地缓存（以云端为准）。
  Future<bool> purge(int id) async {
    final pkg = await _db.getReturnPackage(id);
    final uid = (pkg?.cloudUid ?? '').trim();
    if (uid.isNotEmpty) {
      final cloud = await _sync.deleteOnCloud(uid);
      if (!cloud.ok) return false;
    }
    final rows = await _db.purgeReturnPackage(id);
    if (rows > 0) {
      DataChangeNotifier.instance.returnPackages.bump();
    }
    return rows > 0;
  }

  /// 永久清空回收站（先云端硬删，再清本地）。
  Future<void> purgeAllTrash() async {
    final trashed = await _db.listTrashedReturnPackages();
    for (final p in trashed) {
      final uid = (p.cloudUid ?? '').trim();
      if (uid.isEmpty) continue;
      final cloud = await _sync.deleteOnCloud(uid);
      if (!cloud.ok) {
        throw StateError(cloud.error ?? '云端删除失败');
      }
    }
    await _db.purgeAllTrashedReturnPackages();
    DataChangeNotifier.instance.returnPackages.bump();
  }

  /// 老库可能存在 cloud_uid 为空的记录（迁移漏掉极少数情况），
  /// 在标记/删除/恢复前补一个，确保 push 时不会被拒。
  Future<void> _ensureCloudUid(int id) async {
    final p = await _db.getReturnPackage(id);
    if (p == null) return;
    final uid = (p.cloudUid ?? '').trim();
    if (uid.isNotEmpty) return;
    await _db.setReturnPackageCloudUid(id, _uuid.v4());
  }

  /// 常用快递公司（顺序按出现频率粗排，可在 UI 下拉选择）
  static const carrierOptions = <String>[
    '顺丰快递',
    '中通快递',
    '圆通快递',
    '韵达快递',
    '申通快递',
    '极兔快递',
    '京东物流',
    '邮政 EMS',
    '德邦快递',
    '其它',
  ];
}
