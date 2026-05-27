import '../models/return_package.dart';
import 'database_service.dart';
import 'permission_service.dart';

/// 退包登记业务封装：
/// - 所有用户均可增 / 改 / 删 / 标记已处理
/// - 已处理后实体本身只读，但仍允许删除（移入回收站）
/// - 删除走回收站二次处理（与订单一致）
class ReturnPackageService {
  ReturnPackageService._();
  static final ReturnPackageService instance = ReturnPackageService._();

  DatabaseService get _db => DatabaseService.instance;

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

  /// 新建：自动注入当前登录用户信息（createdBy）。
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
    );
    return _db.insertReturnPackage(pkg);
  }

  /// 更新：仅在未处理时允许；已处理记录被尝试更新时会被拦下返回 false。
  Future<bool> update(ReturnPackage pkg) async {
    if (pkg.id == null) return false;
    final exist = await _db.getReturnPackage(pkg.id!);
    if (exist == null) return false;
    if (exist.isHandled) return false; // 已处理只读
    final next = pkg.copyWith(updatedAt: DateTime.now());
    final rows = await _db.updateReturnPackage(next);
    return rows > 0;
  }

  /// 标记已处理（只允许从未处理 → 已处理；不可反向）
  Future<bool> markHandled(int id) async {
    final rows = await _db.markReturnPackageHandled(id);
    return rows > 0;
  }

  /// 软删除（移入回收站）
  Future<bool> softDelete(int id) async {
    final rows = await _db.softDeleteReturnPackage(id);
    return rows > 0;
  }

  /// 回收站列表
  Future<List<ReturnPackage>> listTrash() => _db.listTrashedReturnPackages();

  Future<int> countTrash() => _db.countTrashedReturnPackages();

  Future<bool> restore(int id) async {
    await _db.restoreReturnPackage(id);
    return true;
  }

  Future<bool> purge(int id) async {
    final rows = await _db.purgeReturnPackage(id);
    return rows > 0;
  }

  Future<void> purgeAllTrash() => _db.purgeAllTrashedReturnPackages();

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
