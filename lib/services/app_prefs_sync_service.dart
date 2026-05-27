import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth_service.dart';
import 'client_id_service.dart';
import 'customer_service.dart';
import 'payment_qr_storage.dart';
import 'platform_api.dart';
import 'platform_config_service.dart';
import '../utils/json_coercion.dart';

/// 客户、打印模版、蓝牙等本地设置 — 登录后云端备份/恢复
class AppPrefsSyncService {
  AppPrefsSyncService._();
  static final AppPrefsSyncService instance = AppPrefsSyncService._();

  final Dio _dio = PlatformApi.dio();

  static const _kOnboardingFinished = 'onboarding.finished';
  static const _kPrintTemplate = 'print.template';
  static const _kPrintTimeMs = 'print.time_ms';
  static const _kHeader = 'print.header';
  static const _kEnlargeHeader = 'print.enlarge_header';
  static const _kFooter = 'print.footer';
  static const _kPrintPaymentQr = 'print.payment_qr';
  static const _kWechatQr = 'print.wechat_qr';
  static const _kAlipayQr = 'print.alipay_qr';
  static const _kPrintOptPrefix = 'print_opt.';
  static const _kAdvPrefix = 'adv.';
  static const _kPrinterLastAddress = 'printer.last_address';
  static const _kPrinterLastName = 'printer.last_name';
  static const _kPrinterPaperWidth = 'printer.paper_width';

  Future<String?> _baseUrl() async {
    var base = await PlatformConfigService.instance.getPlatformBaseUrl();
    if (base == null || base.isEmpty) {
      base = PlatformApi.defaultBaseUrl;
    }
    return base;
  }

  /// 收集需云端备份的设置（含收款码图片 Base64）
  Future<Map<String, dynamic>> collectLocalPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final customers = await CustomerService.instance.loadAllIncludingDeleted();
    final printOpt = <String, dynamic>{};
    final advanced = <String, dynamic>{};

    for (final key in prefs.getKeys()) {
      if (key.startsWith(_kPrintOptPrefix)) {
        final v = prefs.get(key);
        if (v != null) printOpt[key] = v;
      } else if (key.startsWith(_kAdvPrefix)) {
        final v = prefs.get(key);
        if (v != null) advanced[key] = v;
      }
    }

    final wechatB64 = await PaymentQrStorage.instance
        .toBase64FromPath(prefs.getString(_kWechatQr));
    final alipayB64 = await PaymentQrStorage.instance
        .toBase64FromPath(prefs.getString(_kAlipayQr));

    return {
      'version': 2,
      'customers': customers.map((c) => c.toJson()).toList(),
      'printTemplate': {
        if (prefs.containsKey(_kPrintTemplate))
          _kPrintTemplate: prefs.getString(_kPrintTemplate),
        if (prefs.containsKey(_kPrintTimeMs))
          _kPrintTimeMs: prefs.getInt(_kPrintTimeMs),
        if (prefs.containsKey(_kHeader))
          _kHeader: prefs.getString(_kHeader),
        if (prefs.containsKey(_kEnlargeHeader))
          _kEnlargeHeader: prefs.getBool(_kEnlargeHeader),
        if (prefs.containsKey(_kFooter))
          _kFooter: prefs.getString(_kFooter),
        if (prefs.containsKey(_kPrintPaymentQr))
          _kPrintPaymentQr: prefs.getBool(_kPrintPaymentQr),
        if (wechatB64 != null) 'wechatQrBase64': wechatB64,
        if (alipayB64 != null) 'alipayQrBase64': alipayB64,
        if (!prefs.containsKey(_kWechatQr) ||
            (prefs.getString(_kWechatQr)?.isEmpty ?? true))
          'clearWechatQr': true,
        if (!prefs.containsKey(_kAlipayQr) ||
            (prefs.getString(_kAlipayQr)?.isEmpty ?? true))
          'clearAlipayQr': true,
      },
      'printOptions': printOpt,
      'advancedSettings': advanced,
      'printer': {
        if (prefs.containsKey(_kPrinterLastAddress))
          'address': prefs.getString(_kPrinterLastAddress),
        if (prefs.containsKey(_kPrinterLastName))
          'name': prefs.getString(_kPrinterLastName),
        if (prefs.containsKey(_kPrinterPaperWidth))
          'paperWidth': prefs.getInt(_kPrinterPaperWidth),
      },
      if (prefs.getBool(_kOnboardingFinished) == true)
        'onboardingFinished': true,
    };
  }

  Future<void> applyCloudPrefs(Map<String, dynamic> prefs) async {
    final sp = await SharedPreferences.getInstance();

    if (prefs.containsKey('customers')) {
      final customersRaw = prefs['customers'];
      if (customersRaw is List && customersRaw.isNotEmpty) {
        await CustomerService.instance.replaceFromCloud(customersRaw);
      }
    }

    final printTemplate = prefs['printTemplate'];
    if (printTemplate is Map) {
      final pt = Map<String, dynamic>.from(printTemplate);
      if (pt.remove('clearWechatQr') == true) {
        await sp.remove(_kWechatQr);
        await PaymentQrStorage.instance.delete('wechat.png');
      }
      if (pt.remove('clearAlipayQr') == true) {
        await sp.remove(_kAlipayQr);
        await PaymentQrStorage.instance.delete('alipay.png');
      }
      final wechatB64 = pt.remove('wechatQrBase64')?.toString();
      if (wechatB64 != null && wechatB64.isNotEmpty) {
        final path = await PaymentQrStorage.instance
            .saveFromBase64(wechatB64, 'wechat.png');
        if (path != null) await sp.setString(_kWechatQr, path);
      }
      final alipayB64 = pt.remove('alipayQrBase64')?.toString();
      if (alipayB64 != null && alipayB64.isNotEmpty) {
        final path = await PaymentQrStorage.instance
            .saveFromBase64(alipayB64, 'alipay.png');
        if (path != null) await sp.setString(_kAlipayQr, path);
      }
      for (final entry in pt.entries) {
        final key = entry.key.toString();
        final v = entry.value;
        if (v == null) continue;
        if (v is String) {
          await sp.setString(key, v);
        } else if (v is bool) {
          await sp.setBool(key, v);
        } else if (v is int) {
          await sp.setInt(key, v);
        } else {
          final n = JsonCoercion.intOrNull(v);
          if (n != null) await sp.setInt(key, n);
        }
      }
    }

    for (final section in ['printOptions', 'advancedSettings']) {
      final block = prefs[section];
      if (block is Map) {
        for (final entry in block.entries) {
          final key = entry.key.toString();
          final v = entry.value;
          if (v == null) continue;
          if (v is String) {
            await sp.setString(key, v);
          } else if (v is bool) {
            await sp.setBool(key, v);
          } else if (v is int) {
            await sp.setInt(key, v);
          }
        }
      }
    }

    final printer = prefs['printer'];
    if (printer is Map) {
      final addr = printer['address'] as String?;
      if (addr != null && addr.isNotEmpty) {
        await sp.setString(_kPrinterLastAddress, addr);
      }
      final name = printer['name'] as String?;
      if (name != null) {
        await sp.setString(_kPrinterLastName, name);
      }
      final pw = JsonCoercion.intOrNull(printer['paperWidth']);
      if (pw != null) {
        await sp.setInt(_kPrinterPaperWidth, pw);
      }
    }

    if (prefs['onboardingFinished'] == true) {
      await sp.setBool(_kOnboardingFinished, true);
    }
  }

  /// 拉取云端 prefs 中的 customers 数组（不写入本地）。
  Future<List<dynamic>> _fetchCloudCustomersRaw() async {
    if (!await AuthService.instance.isLoggedIn) return const [];
    final base = await _baseUrl();
    if (base == null) return const [];
    final clientId = await ClientIdService.instance.getOrCreate();
    try {
      final resp = await _dio.get<Map<String, dynamic>>(
        '$base/api/v1/team/prefs',
        queryParameters: {'clientId': clientId},
      );
      final parsed = PlatformApi.parse(resp.data);
      if (!parsed.ok) return const [];
      final body = PlatformApi.asMap(parsed.data) ?? {};
      if (body['hasPrefs'] != true) return const [];
      final prefsRaw = body['prefs'];
      if (prefsRaw is! Map) return const [];
      final customersRaw = prefsRaw['customers'];
      if (customersRaw is List && customersRaw.isNotEmpty) {
        return customersRaw;
      }
    } catch (_) {}
    return const [];
  }

  Future<({bool ok, String? error})> pushToCloud() async {
    if (!await AuthService.instance.isLoggedIn) {
      return (ok: false, error: '未登录');
    }
    final base = await _baseUrl();
    final clientId = await ClientIdService.instance.getOrCreate();
    try {
      final prefs = await collectLocalPrefs();
      final localCustomers = prefs['customers'];
      final localCount =
          localCustomers is List ? localCustomers.length : 0;
      if (localCount == 0) {
        final cloudCustomers = await _fetchCloudCustomersRaw();
        if (cloudCustomers.isNotEmpty) {
          prefs['customers'] = cloudCustomers;
        }
      }
      final resp = await _dio.post<Map<String, dynamic>>(
        '$base/api/v1/team/prefs',
        data: {'clientId': clientId, 'prefs': prefs},
      );
      final parsed = PlatformApi.parse(resp.data);
      return (ok: parsed.ok, error: parsed.ok ? null : parsed.message);
    } catch (e) {
      return (ok: false, error: PlatformApi.errorMessage(e));
    }
  }

  /// 仅拉取并应用云端客户列表（登录后 / 客户管理页进入时调用）。
  Future<({bool ok, String? error, int count})> syncCustomersFromCloud() async {
    final before = (await CustomerService.instance.loadAll()).length;
    final cloudOnly = await _fetchCloudCustomersRaw();
    if (cloudOnly.isNotEmpty) {
      await CustomerService.instance.replaceFromCloud(cloudOnly);
      final count = (await CustomerService.instance.loadAll()).length;
      return (ok: true, error: null, count: count);
    }

    final r = await pullFromCloud();
    if (!r.ok) {
      return (ok: false, error: r.error, count: before);
    }
    final count = (await CustomerService.instance.loadAll()).length;
    return (ok: true, error: null, count: count);
  }

  Future<({bool ok, String? error, bool applied})> pullFromCloud() async {
    if (!await AuthService.instance.isLoggedIn) {
      return (ok: false, error: '未登录', applied: false);
    }
    final base = await _baseUrl();
    final clientId = await ClientIdService.instance.getOrCreate();
    try {
      final resp = await _dio.get<Map<String, dynamic>>(
        '$base/api/v1/team/prefs',
        queryParameters: {'clientId': clientId},
      );
      final parsed = PlatformApi.parse(resp.data);
      if (!parsed.ok) {
        return (ok: false, error: parsed.message, applied: false);
      }
      final body = PlatformApi.asMap(parsed.data) ?? {};
      if (body['hasPrefs'] != true) {
        return (ok: true, error: null, applied: false);
      }
      final prefsRaw = body['prefs'];
      if (prefsRaw is! Map) {
        return (ok: true, error: null, applied: false);
      }
      await applyCloudPrefs(Map<String, dynamic>.from(prefsRaw));
      return (ok: true, error: null, applied: true);
    } catch (e) {
      return (ok: false, error: PlatformApi.errorMessage(e), applied: false);
    }
  }
}
