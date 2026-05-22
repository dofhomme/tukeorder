import 'package:flutter_test/flutter_test.dart';
import 'package:kaidan_printer/config/app_config.dart';

void main() {
  test('app config has correct name and version', () {
    expect(AppConfig.appName, '图可开单打印');
    expect(AppConfig.appVersion, isNotEmpty);
  });
}
