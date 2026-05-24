import 'package:flutter/foundation.dart';

/// 列表页加载数据库时的统一处理：结束 loading，失败时可展示提示。
class DbLoadResult<T> {
  const DbLoadResult({
    required this.data,
    this.error,
  });

  final T data;
  final String? error;

  bool get ok => error == null;
}

String dbLoadErrorMessage(Object e) {
  final msg = e.toString();
  if (msg.contains('databaseFactory not initialized')) {
    return '本地数据库未就绪，请完全关闭后重新打开应用';
  }
  if (msg.contains('sqlite3.wasm') ||
      msg.contains('SqfliteFfiWeb') ||
      msg.contains('WasmSqlite3')) {
    return 'Web 数据库组件加载失败，请重启预览（需 assets/web/sqlite3.wasm）';
  }
  if (msg.contains('TimeoutException') || msg.contains('打开本地数据库超时')) {
    return '打开本地数据库超时，请重试';
  }
  if (kDebugMode) return '本地数据加载失败：$msg';
  return '本地数据加载失败，请重试';
}

Future<DbLoadResult<T>> runDbLoad<T>(
  Future<T> Function() action, {
  required T fallback,
  String? errorMessage,
}) async {
  try {
    final data = await action();
    return DbLoadResult(data: data);
  } catch (e) {
    return DbLoadResult(
      data: fallback,
      error: errorMessage ?? dbLoadErrorMessage(e),
    );
  }
}
