import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../models/customer.dart';

/// 客户列表（本地存储，可自行添加）
class CustomerService {
  CustomerService._();
  static final CustomerService instance = CustomerService._();

  static const _key = 'customers.list';

  Future<List<Customer>> loadAll() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) return [];
    final list = jsonDecode(raw) as List<dynamic>;
    return list
        .map((e) => Customer.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> saveAll(List<Customer> customers) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded =
        jsonEncode(customers.map((c) => c.toJson()).toList());
    await prefs.setString(_key, encoded);
  }

  Future<Customer> add({required String name, String? phone}) async {
    final list = await loadAll();
    final c = Customer(
      id: const Uuid().v4(),
      name: name.trim(),
      phone: phone?.trim().isEmpty == true ? null : phone?.trim(),
    );
    list.add(c);
    await saveAll(list);
    return c;
  }

  Future<void> remove(String id) async {
    final list = await loadAll();
    list.removeWhere((c) => c.id == id);
    await saveAll(list);
  }

  Future<Customer?> update({
    required String id,
    required String name,
    String? phone,
  }) async {
    final n = name.trim();
    if (n.isEmpty) return null;
    final list = await loadAll();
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
