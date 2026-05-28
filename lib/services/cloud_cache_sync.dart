/// 云端为准、本地仅缓存 —— 全系统同步约定（实现见各 *SyncService）。
///
/// ## 读（云端 → 本地）
/// 1. **pull**：拉取云端全量/增量列表
/// 2. **reconcile**：删除本地「已同步（cloud_dirty=0）但云端已不存在」的缓存行
/// 3. **upsert**：按唯一键写入；云端软删/硬删优先于本地过期缓存
///
/// ## 写（本地 → 云端）
/// 1. 先 **push**（await，失败则保留 dirty 并提示）
/// 2. 永久删除：**先删云端，成功后再删本地**
/// 3. 成功后 **CloudCacheRefresh.schedulePull** 异步拉齐缓存
///
/// ## 全量同步顺序
/// 一律 **pull → reconcile → pushDirty**，避免先把旧缓存推回云端。
library;

import 'dart:async';

/// 标准双向同步：先拉云端对齐，再推本地 dirty。
Future<({bool ok, String? error, int pushed, int pulled})> runPullThenPush({
  required Future<({bool ok, String? error, int pulled})> Function() pull,
  required Future<({bool ok, String? error, int pushed})> Function() pushDirty,
}) async {
  final pulled = await pull();
  final pushed = await pushDirty();
  return (
    ok: pulled.ok && pushed.ok,
    error: pulled.error ?? pushed.error,
    pushed: pushed.pushed,
    pulled: pulled.pulled,
  );
}
