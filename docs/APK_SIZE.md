# APK 体积说明

## 为什么之前很大？

1. **Fat APK**：默认 `app-release.apk` 同时包含 `arm64-v8a`、`armeabi-v7a`、`x86_64` 三套原生库，体积约为单架构的 **2～3 倍**。
2. **未压缩**：Release 未开启 R8 代码压缩与资源裁剪。
3. **libapp.so 含调试符号**：未使用 `--split-debug-info` 时，Dart 编译产物会携带完整调试信息。
4. **Web/桌面依赖**：`sqflite_common_ffi` / `sqflite_common_ffi_web` 仅供 Chrome/Windows 预览，不应打进手机 APK（已确认放入 `dev_dependencies`）。
5. **冗余 asset**：早期把 `web/sqlite3.wasm`（~1MB）声明到 `flutter.assets` 导致 Android APK 也带 wasm。**已修复**，wasm 仅由浏览器直接加载。

## 不会打进 APK 的内容

Flutter 只打包 `lib/` + `pubspec.yaml` 里声明的 `assets/`。以下目录**不会**进入 APK：

- `server/`、`tool/`、`docs/`
- 根目录调试快照（统一放 `tool/_scratch/`，已通过 `.gitignore` 屏蔽）
- `test/`（除非写进 assets）
- `build/app/outputs/symbols/`（CI 构建后已删除，不上传）
- `web/`（仅 `flutter build web` 时使用）

当前 App **无运行时 bundled assets**；启动图标在 `android/`、`windows/` 原生资源中。设计稿源文件 `assets/app_icon.png` 仅用于 `flutter_launcher_icons` / `tool/generate_app_icon.py` 生成图标，不参与 APK 打包。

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
- `android/app/build.gradle.kts` 额外限定语言资源 `resourceConfigurations = ["zh", "zh-rCN", "zh-rHK", "zh-rTW", "en"]`，剔除其它语言 strings.xml

## 依赖与代码层面

| 措施 | 说明 |
|------|------|
| 移除 `cupertino_icons` | 项目未使用 Cupertino 图标字体 |
| 移除 `web/sqlite3.wasm` Flutter asset | 仅 Web 预览用，由浏览器直接加载，**APK 减小 ~1MB** |
| `sqflite_common_ffi*` 在 dev_dependencies | 桌面/Web 预览专用；Android 不链接 FFI |
| `--tree-shake-icons` | 只保留 Material Icons 中实际用到的字形 |
| `--obfuscate` + `--split-debug-info` | Dart 符号被混淆且剥离，APK 内仅留必要字节码 |
| ProGuard / R8 全模式 | Kotlin/Java 字节码、未引用资源被裁剪；`-assumenosideeffects` 进一步剔除 `android.util.Log` 调试日志 |
| `packaging.resources.excludes` | 排除 META-INF/LICENSE、kotlin_module、proto、版本元数据等 |

## 仍占体积的部分（业务需要）

| 组件 | 估算 | 说明 |
|------|------|------|
| Flutter 引擎 `libflutter.so` | ~15MB+ | 无法去掉 |
| Dart AOT `libapp.so` | ~8–15MB | 含业务 + 各 dart 库 |
| `mobile_scanner` ML Kit 条码模型 | ~2–5MB | `gradle.properties` 中 `useUnbundled=false` 把模型打包，保证离线设备扫码可用 |
| `print_bluetooth_thermal` | ~50KB | 蓝牙打印 SPP 通信 |
| `sqflite_android` 含 `libsqlite3.so` | ~1–2MB | 本地数据库 |

## 本地 Chrome 预览

`sqflite_common_ffi*` 在 `dev_dependencies`，本地 `flutter pub get` 后 `flutter run -d chrome` 仍可用；
浏览器会从 `web/sqlite3.wasm` 加载 SQLite，不影响 Android APK 体积。

## 需要兼容很老的 32 位机？

在 CI 把 `--target-platform android-arm64` 改为 `android-arm`，或额外打 `armeabi-v7a` 分包（体积会略增）。

## 崩溃堆栈反混淆（可选）

Release 构建使用了 `--obfuscate`。若需解析线上崩溃，可在本地用相同 commit 重新执行 release 构建，保留 `build/app/outputs/symbols/`，配合 `flutter symbolize` 还原堆栈。
