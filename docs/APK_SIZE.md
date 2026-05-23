# APK 体积说明

## 为什么之前很大？

1. **Fat APK**：默认 `app-release.apk` 同时包含 `arm64-v8a`、`armeabi-v7a`、`x86_64` 三套原生库，体积约为单架构的 **2～3 倍**。
2. **未压缩**：Release 未开启 R8 代码压缩与资源裁剪。
3. **libapp.so 含调试符号**：未使用 `--split-debug-info` 时，Dart 编译产物会携带完整调试信息。
4. **Web/桌面依赖**：`sqflite_common_ffi` / `sqflite_common_ffi_web` 仅供 Chrome/Windows 预览，不应打进手机 APK。

## 不会打进 APK 的内容

Flutter 只打包 `lib/` + `pubspec.yaml` 里声明的 `assets/`。以下目录**不会**进入 APK：

- `server/`、`tool/`、`docs/`
- 根目录 `_wsy_*.html` 等临时文件
- `test/`（除非写进 assets）
- `build/app/outputs/symbols/`（CI 构建后已删除，不上传）

当前 App **无运行时 bundled assets**；启动图标在 `android/`、`windows/` 原生资源中。设计稿源文件 `assets/icon/app_icon.png` 仅用于 `tool/generate_app_icon.py` 生成图标，不参与 APK 打包。

## 当前构建策略（CI）

```bash
flutter build apk --release \
  --split-per-abi \
  --target-platform android-arm64 \
  --tree-shake-icons \
  --split-debug-info=build/app/outputs/symbols \
  --obfuscate
```

- 产物：`app-arm64-v8a-release.apk` → 重命名为 `tukorder.apk`
- Android：`minifyEnabled` + `shrinkResources` + R8 full mode
- 架构由 Flutter CLI `--target-platform android-arm64` 控制（勿在 Gradle 再设 `ndk.abiFilters`，会与 `split-per-abi` 冲突）
- CI 仅上传 `release/tukorder.apk`，构建中间产物与符号文件在 job 内清理

## 依赖与代码层面

| 措施 | 说明 |
|------|------|
| 移除 `cupertino_icons` | 项目未使用 Cupertino 图标字体 |
| 移除空 `assets/` 声明 | 运行时无 `Image.asset`，避免空目录打包 |
| `sqflite_common_ffi*` 在 dev_dependencies | 桌面预览专用；Android 通过 deferred import 不链接 FFI |
| `--tree-shake-icons` | 只保留 Material Icons 中实际用到的字形 |

## 仍占体积的部分（业务需要）

| 组件 | 说明 |
|------|------|
| Flutter 引擎 | 约 15MB+，无法去掉 |
| `bluetooth_print_v2` | 蓝牙打印原生库 |
| `sqflite` / `dio` / `image_picker` 等 | 正常业务插件 |

## 本地 Chrome 预览

`sqflite_common_ffi*` 在 `dev_dependencies`，本地 `flutter pub get` 后 `flutter run -d chrome` 仍可用。

## 需要兼容很老的 32 位机？

在 CI 把 `--target-platform android-arm64` 改为 `android-arm`，并同步修改 `build.gradle.kts` 中 `abiFilters`；或额外打 `armeabi-v7a` 分包（体积会略增）。

## 崩溃堆栈反混淆（可选）

Release 构建使用了 `--obfuscate`。若需解析线上崩溃，可在本地用相同 commit 重新执行 release 构建，保留 `build/app/outputs/symbols/`，配合 `flutter symbolize` 还原堆栈。
