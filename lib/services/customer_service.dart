import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../models/customer.dart';
import 'auth_service.dart';
import 'client_id_service.dart';
import 'cloud_cache_refresh.dart';
import 'cloud_settings_sync_service.dart';
import 'database_service.dart';
import 'permission_service.dart';
import 'platform_api.dart';
import 'platform_config_service.dart';

/// 按最近开单时间排序的客户摘要（来自订单表）
class RecentOrderCustomerInfo {
  const RecentOrderCustomerInfo({
    required this.name,
    this.phone,
    required this.lastOrderAt,
  });

  final String name;
  final String? phone;
  final DateTime lastOrderAt;
}

/// 客户列表（本地存储，可自行添加）
class CustomerService {
  CustomerService._();
  static final CustomerService instance = CustomerService._();

  final Dio _dio = PlatformApi.dio();

  static const _key = 'customers.list';
  static const _recentUsedKey = 'customers.recent_used';
  static const _hiddenRecentKey = 'customers.hidden_recent';

  Future<List<Customer>> _loadRaw() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) return [];
    final list = jsonDecode(raw) as List<dynamic>;
    return list
        .map((e) => Customer.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<Customer>> loadAll() async {
    final list = await _loadRaw();
    return list.where((c) => !c.isDeleted).toList();
  }

  /// 含回收站条目，供云端同步上传
  Future<List<Customer>> loadAllIncludingDeleted() => _loadRaw();

  /// 从云端合并客户（按 id；云端覆盖同 id 记录）
  Future<void> mergeFromCloud(List<dynamic> customersRaw) async {
    if (customersRaw.isEmpty) return;
    final local = await _loadRaw();
    final byId = {for (final c in local) c.id: c};
    for (final raw in customersRaw) {
      if (raw is! Map) continue;
      final cloud = Customer.fromJson(Map<String, dynamic>.from(raw));
      if (cloud.id.isEmpty || cloud.name.trim().isEmpty) continue;
      byId[cloud.id] = cloud;
    }
    await saveAll(byId.values.toList(), syncCloud: false);
  }

  /// 登录/打开客户管理时：以云端客户列表为准全量替换本地。
  ///
  /// 云端为空数组时不覆盖本地，避免误把全员客户库清空。
  Future<int> replaceFromCloud(List<dynamic> customersRaw) async {
    if (customersRaw.isEmpty) return (await loadAll()).length;
    final list = <Customer>[];
    for (final raw in customersRaw) {
      if (raw is! Map) continue;
      final c = Customer.fromJson(Map<String, dynamic>.from(raw));
      if (c.id.isEmpty || c.name.trim().isEmpty) continue;
      list.add(c);
    }
    await saveAll(list, syncCloud: false);
    return list.where((c) => !c.isDeleted).length;
  }

  /// 客户增删改后异步上云。
  ///
  /// 旧实现：调 `CloudSettingsSyncService.pushPrintPrefsInBackground` →
  /// 内部走 `/api/v1/team/prefs` POST → 服务端 `_owner_only` 校验 →
  /// **员工修改客户永远推不上去**，多端立刻出现不一致。
  ///
  /// 新实现：直接走 `/api/v1/team/customers/upload`，团队成员都能调，
  /// 服务端按 `owner_user_id` 合并 customers 字段，不动老板的打印/店铺
  /// 设置。
  void _syncCloudInBackground() {
    unawaited(_pushCustomersGuarded());
  }

  bool _pushing = false;
  Future<void> _pushCustomersGuarded() async {
    if (_pushing) return;
    _pushing = true;
    try {
      if (!await AuthService.instance.isLoggedIn) return;
      final list = await loadAllIncludingDeleted();
      final base = await PlatformConfigService.instance.getPlatformBaseUrl()
          ?? PlatformApi.defaultBaseUrl;
      final clientId = await ClientIdService.instance.getOrCreate();
      try {
        final resp = await _dio.post<Map<String, dynamic>>(
          '$base/api/v1/team/customers/upload',
          data: {
            'clientId': clientId,
            'customers': list.map((c) => c.toJson()).toList(),
          },
        );
        final parsed = PlatformApi.parse(resp.data);
        if (parsed.ok) {
          CloudCacheRefresh.schedulePull();
        }
      } catch (_) {
        // 单次失败不抛；下次保存或同步会重试
      }
      // 同时把老板的 prefs（如果是老板）也按老路径推一份，保持向后兼容
      if (PermissionService.profile.isOwner) {
        CloudSettingsSyncService.instance.pushPrintPrefsInBackground();
      }
    } finally {
      _pushing = false;
    }
  }

  Future<List<Customer>> loadTrash() async {
    final list = await _loadRaw();
    return list.where((c) => c.isDeleted).toList()
      ..sort((a, b) => (b.deletedAt ?? DateTime(0))
          .compareTo(a.deletedAt ?? DateTime(0)));
  }

  Future<void> saveAll(
    List<Customer> customers, {
    bool syncCloud = true,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded =
        jsonEncode(customers.map((c) => c.toJson()).toList());
    await prefs.setString(_key, encoded);
    if (syncCloud) _syncCloudInBackground();
  }

  /// 从历史订单提取客户姓名/电话写入客户库（去重，不覆盖已有记录）。
  ///
  /// [allOrders] 为 true 时扫描全部订单（客户库为团队共享数据）。
  Future<int> importUniqueFromOrders({bool allOrders = true}) async {
    final infos = await recentFromOrders(limit: 2000, allCreators: allOrders);
    if (infos.isEmpty) return 0;
    final all = await _loadRaw();
    final byKey = <String, Customer>{
      for (final c in all) _customerKey(c.name, c.phone): c,
    };
    var added = 0;
    for (final info in infos) {
      final key = _customerKey(info.name, info.phone);
      if (byKey.containsKey(key)) continue;
      final c = Customer(
        id: const Uuid().v4(),
        name: info.name,
        phone: info.phone,
      );
      byKey[key] = c;
      added++;
    }
    if (added == 0) return 0;
    await saveAll(byKey.values.toList());
    return added;
  }

  /// 换账号时彻底清空本地客户库 + 最近选用记录
  Future<void> wipeAll() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
    await prefs.remove(_recentUsedKey);
    await prefs.remove(_hiddenRecentKey);
  }

  Future<Customer> add({required String name, String? phone}) async {
    final list = await _loadRaw();
    final c = Customer(
      id: const Uuid().v4(),
      name: name.trim(),
      phone: phone?.trim().isEmpty == true ? null : phone?.trim(),
    );
    list.add(c);
    await saveAll(list);
    return c;
  }

  /// 移入回收站
  Future<void> remove(String id) async {
    final list = await _loadRaw();
    final i = list.indexWhere((c) => c.id == id);
    if (i < 0) return;
    list[i] = list[i].copyWith(deletedAt: DateTime.now());
    await saveAll(list);
  }

  Future<void> restore(String id) async {
    final list = await _loadRaw();
    final i = list.indexWhere((c) => c.id == id);
    if (i < 0) return;
    list[i] = list[i].copyWith(clearDeletedAt: true);
    await saveAll(list);
  }

  Future<void> purge(String id) async {
    final list = await _loadRaw();
    list.removeWhere((c) => c.id == id);
    await saveAll(list);
  }

  Future<void> purgeAllTrash() async {
    final list = await _loadRaw();
    list.removeWhere((c) => c.isDeleted);
    await saveAll(list);
  }

  Future<Set<String>> _loadHiddenRecentKeys() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_hiddenRecentKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return {};
      return decoded.map((e) => e.toString()).toSet();
    } catch (_) {
      return {};
    }
  }

  Future<void> _saveHiddenRecentKeys(Set<String> keys) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_hiddenRecentKey, jsonEncode(keys.toList()));
  }

  /// 从「最近客户」隐藏（仅来自历史订单、未入库的客户）
  Future<void> hideFromRecentLists({
    required String name,
    String? phone,
  }) async {
    final hidden = await _loadHiddenRecentKeys();
    hidden.add(_customerKey(name, phone));
    await _saveHiddenRecentKeys(hidden);
    await removeFromRecentUsed(name: name, phone: phone);
  }

  /// 从「最近选用」记录
  Future<void> removeFromRecentUsed({
    required String name,
    String? phone,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_recentUsedKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      final list = <Map<String, dynamic>>[];
      for (final e in decoded) {
        if (e is! Map) continue;
        final m = Map<String, dynamic>.from(e);
        if (_customerKey('${m['name'] ?? ''}', m['phone'] as String?) ==
            _customerKey(name, phone)) {
          continue;
        }
        list.add(m);
      }
      await prefs.setString(_recentUsedKey, jsonEncode(list));
    } catch (_) {}
  }

  /// 将历史订单临时客户保存到客户库
  Future<Customer> ensureInLibrary(Customer c) async {
    if (!c.id.startsWith('recent:')) return c;
    final all = await loadAll();
    for (final existing in all) {
      if (existing.name == c.name &&
          (existing.phone ?? '') == (c.phone ?? '')) {
        return existing;
      }
    }
    return add(name: c.name, phone: c.phone);
  }

  Future<Customer?> update({
    required String id,
    required String name,
    String? phone,
  }) async {
    final n = name.trim();
    if (n.isEmpty) return null;
    final list = await _loadRaw();
    final i = list.indexWhere((c) => c.id == id);
    if (i < 0) return null;
    final updated = Customer(
      id: id,
      name: n,
      phone: phone?.trim().isEmpty == true ? null : phone?.trim(),
    );
    list[i] = updated;
    await saveAll(list);
    return updated;
  }

  /// 最近开单的客户（去重，按最后一单时间倒序，最多 [limit] 个）
  ///
  /// [allCreators] 为 true 时不过滤开单人（恢复团队客户库、老板看全员订单客户）。
  Future<List<RecentOrderCustomerInfo>> recentFromOrders({
    int limit = 10,
    bool allCreators = false,
  }) async {
    final userId = allCreators
        ? null
        : (PermissionService.isTeamMember
            ? await AuthService.instance.userId
            : null);
    final orders = await DatabaseService.instance.recentOrders(
      limit: limit < 500 ? 500 : limit,
      creatorUserId: userId,
    );
    final seen = <String>{};
    final result = <RecentOrderCustomerInfo>[];
    for (final o in orders) {
      final name = o.customerName?.trim();
      if (name == null || name.isEmpty) continue;
      final phone = o.customerPhone?.trim();
      final phoneNorm = (phone == null || phone.isEmpty) ? '' : phone;
      final key = '${name.toLowerCase()}|$phoneNorm';
      if (seen.contains(key)) continue;
      seen.add(key);
      result.add(RecentOrderCustomerInfo(
        name: name,
        phone: phoneNorm.isEmpty ? null : phoneNorm,
        lastOrderAt: o.createdAt,
      ));
      if (result.length >= limit) break;
    }
    return result;
  }

  String _customerKey(String name, String? phone) {
    final p = phone?.trim() ?? '';
    return '${name.trim().toLowerCase()}|$p';
  }

  /// 记录本次选中的客户（用于「最近客户」）
  Future<void> markRecentUsed(Customer c) async {
    final name = c.name.trim();
    if (name.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_recentUsedKey);
    final list = <Map<String, dynamic>>[];
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final e in decoded) {
            if (e is Map) {
              list.add(Map<String, dynamic>.from(e));
            }
          }
        }
      } catch (_) {}
    }
    final key = _customerKey(name, c.phone);
    list.removeWhere(
      (e) => _customerKey('${e['name'] ?? ''}', e['phone'] as String?) == key,
    );
    list.insert(0, {
      'name': name,
      'phone': c.phone,
      if (!c.id.startsWith('recent:')) 'id': c.id,
      'at': DateTime.now().millisecondsSinceEpoch,
    });
    if (list.length > 30) {
      list.removeRange(30, list.length);
    }
    await prefs.setString(_recentUsedKey, jsonEncode(list));
  }

  Future<List<({String name, String? phone, String? id, DateTime usedAt})>>
      _recentUsedEntries({int limit = 10}) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_recentUsedKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      final result =
          <({String name, String? phone, String? id, DateTime usedAt})>[];
      for (final e in decoded) {
        if (e is! Map) continue;
        final name = (e['name'] as String?)?.trim() ?? '';
        if (name.isEmpty) continue;
        final atMs = e['at'];
        final usedAt = atMs is int
            ? DateTime.fromMillisecondsSinceEpoch(atMs)
            : DateTime.now();
        result.add((
          name: name,
          phone: (e['phone'] as String?)?.trim(),
          id: e['id'] as String?,
          usedAt: usedAt,
        ));
        if (result.length >= limit) break;
      }
      return result;
    } catch (_) {
      return [];
    }
  }

  Customer _resolveRecentEntry({
    required String name,
    String? phone,
    String? id,
    required List<Customer> all,
  }) {
    if (id != null && id.isNotEmpty) {
      for (final c in all) {
        if (c.id == id) return c;
      }
    }
    return resolveFromOrderInfo(
      RecentOrderCustomerInfo(name: name, phone: phone, lastOrderAt: DateTime.now()),
      all,
    );
  }

  /// 选择客户弹窗用的「最近客户」列表（选用记录 → 开单记录 → 客户库）
  Future<List<({Customer customer, String? subtitle})>> recentForPicker({
    int limit = 12,
  }) async {
    final all = await loadAll();
    final seen = <String>{};
    final result = <({Customer customer, String? subtitle})>[];

    void add(Customer c, String? subtitle) {
      final key = _customerKey(c.name, c.phone);
      if (seen.contains(key)) return;
      seen.add(key);
      result.add((customer: c, subtitle: subtitle));
    }

    final used = await _recentUsedEntries(limit: limit);
    final hidden = await _loadHiddenRecentKeys();
    for (final u in used) {
      if (hidden.contains(_customerKey(u.name, u.phone))) continue;
      add(
        _resolveRecentEntry(
          name: u.name,
          phone: u.phone,
          id: u.id,
          all: all,
        ),
        _formatRecentLabel(u.usedAt, prefix: '最近选用'),
      );
      if (result.length >= limit) return result;
    }

    final fromOrders = await recentFromOrders(limit: limit);
    for (final info in fromOrders) {
      if (hidden.contains(_customerKey(info.name, info.phone))) continue;
      add(
        resolveFromOrderInfo(info, all),
        _formatRecentLabel(info.lastOrderAt, prefix: '最近开单'),
      );
      if (result.length >= limit) return result;
    }

    for (final c in all.reversed) {
      add(c, null);
      if (result.length >= limit) return result;
    }

    return result;
  }

  String _formatRecentLabel(DateTime t, {required String prefix}) {
    final diff = DateTime.now().difference(t);
    if (diff.inMinutes < 1) return '$prefix · 刚刚';
    if (diff.inHours < 1) return '$prefix · ${diff.inMinutes} 分钟前';
    if (diff.inDays < 1) return '$prefix · ${diff.inHours} 小时前';
    if (diff.inDays < 30) return '$prefix · ${diff.inDays} 天前';
    return '$prefix · ${t.month}/${t.day}';
  }

  /// 将订单中的客户信息对应到客户库；无记录时返回可开单的临时客户
  Customer resolveFromOrderInfo(
    RecentOrderCustomerInfo info,
    List<Customer> all,
  ) {
    Customer? byNameAndPhone;
    Customer? byNameOnly;
    for (final c in all) {
      if (c.name != info.name) continue;
      byNameOnly ??= c;
      final p = info.phone;
      if (p != null && p.isNotEmpty && c.phone == p) {
        byNameAndPhone = c;
        break;
      }
    }
    if (byNameAndPhone != null) return byNameAndPhone;
    if (byNameOnly != null && (info.phone == null || info.phone!.isEmpty)) {
      return byNameOnly;
    }
    final key =
        '${info.name}_${info.phone ?? ''}'.replaceAll(RegExp(r'\s+'), '_');
    return Customer(
      id: 'recent:$key',
      name: info.name,
      phone: info.phone,
    );
  }

  /// 是否为同一客户（含临时 id 与姓名电话匹配）
  bool isSameCustomer(Customer? a, Customer b) {
    if (a == null) return false;
    if (a.id == b.id) return true;
    return a.name == b.name && (a.phone ?? '') == (b.phone ?? '');
  }

  /// 按名称、电话模糊搜索（不区分大小写）
  List<Customer> filter(List<Customer> source, String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return source;
    return source.where((c) {
      if (c.name.toLowerCase().contains(q)) return true;
      final p = c.phone;
      return p != null && p.toLowerCase().contains(q);
    }).toList();
  }
}
