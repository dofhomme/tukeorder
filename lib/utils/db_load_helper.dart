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

Future<DbLoadResult<T>> runDbLoad<T>(
  Future<T> Function() action, {
  required T fallback,
  String errorMessage = '本地数据加载失败，请重试',
}) async {
  try {
    final data = await action();
    return DbLoadResult(data: data);
  } catch (_) {
    return DbLoadResult(data: fallback, error: errorMessage);
  }
}
