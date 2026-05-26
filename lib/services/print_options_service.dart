import 'package:shared_preferences/shared_preferences.dart';

import '../models/print_options_settings.dart';
import 'cloud_settings_sync_service.dart';

class PrintOptionsService {
  PrintOptionsService._();
  static final PrintOptionsService instance = PrintOptionsService._();

  static const _kLineNo = 'print_opt.line_no';
  static const _kArrears = 'print_opt.arrears';
  static const _kAddress = 'print_opt.address';
  static const _kAutoSave = 'print_opt.auto_save';
  static const _kCorrection = 'print_opt.correction';
  static const _kMode = 'print_opt.mode';

  PrintOptionsSettings _cached = PrintOptionsSettings.defaults;

  PrintOptionsSettings get current => _cached;

  Future<PrintOptionsSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    _cached = PrintOptionsSettings(
      printLineNumber: prefs.getBool(_kLineNo) ?? true,
      printArrears: prefs.getBool(_kArrears) ?? false,
      printAddress: prefs.getBool(_kAddress) ?? true,
      autoSaveOrderAfterPrint: prefs.getBool(_kAutoSave) ?? true,
      printMissingCorrection: prefs.getInt(_kCorrection) ?? 0,
      printMode: PrintMode.fromId(prefs.getString(_kMode)),
    );
    return _cached;
  }

  Future<void> save(PrintOptionsSettings s) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kLineNo, s.printLineNumber);
    await prefs.setBool(_kArrears, s.printArrears);
    await prefs.setBool(_kAddress, s.printAddress);
    await prefs.setBool(_kAutoSave, s.autoSaveOrderAfterPrint);
    await prefs.setInt(_kCorrection, s.printMissingCorrection);
    await prefs.setString(_kMode, s.printMode.id);
    _cached = s;
    CloudSettingsSyncService.instance.pushPrintPrefsInBackground();
  }

  Future<void> resetDefaults() => save(PrintOptionsSettings.defaults);
}
