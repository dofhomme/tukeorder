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
}
