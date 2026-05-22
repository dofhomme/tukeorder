# 图可开单打印 · V1.0.0

> **图可开单打印** —— 一个面向小档口、批发店的 Android 移动开单 + 蓝牙热敏打印应用。
>
> **APK 只在 GitHub 云端打包。** 本地改代码后执行 `pwsh tool/push_and_build.ps1` 推送到 GitHub，云端自动构建，下载 **`tukorder.apk`**。详见 **[WORKFLOW.md](WORKFLOW.md)**。
>
> 在电脑上可用 Chrome **预览**（`http://localhost:7357`），无需打印机也能体验全流程。
>
> 技术栈：`Flutter 3.22+` · `bluetooth_print_v2` · `sqflite` · `dio` · `provider`

| 操作 | 命令 / 地址 |
| --- | --- |
| 推代码并触发云端打包 | `pwsh tool/push_and_build.ps1 -Message "说明"` |
| 下载 APK | https://github.com/dofhomme/tukeorder/actions → Artifacts **`tukorder`** |
| 本地预览（不打包） | `pwsh tool/preview_chrome.ps1` → http://localhost:7357 |

---

## 0. 三种使用模式

| 模式 | 用途 | 平台 | 蓝牙 | SQLite |
| --- | --- | --- | --- | --- |
| **桌面预览模式** | 在电脑上看 UI 效果、模拟打印 | Windows / macOS / Linux | 模拟设备 | FFI 后端 |
| **真机调试模式** | 用 Android 真机连蓝牙打印机 | Android | bluetooth_print_v2 | 原生 |
| **发布模式** | 打成 APK 安装到员工手机 | Android (release) | bluetooth_print_v2 | 原生 |

App 启动后自动检测平台：
- **手机端**：正常扫描/连接蓝牙打印机
- **电脑端**：右上角会显示橙色"预览模式"横幅，会自动连上"演示打印机"，点"打印"会弹出**文本小票预览窗口**，不会真发到任何设备

---

## 1. 功能总览

| 模块 | 入口 | 说明 |
| --- | --- | --- |
| 开单 | 首页 → 开单 | 搜索商品 → 加入购物车 → 录入客户信息 → 保存/打印 |
| 商品库 | 首页 → 本地商品库 | 浏览/搜索本地 SQLite 中的商品 |
| 订单历史 | 首页 → 订单历史 | 查看历史订单、补打小票、删除 |
| 蓝牙打印机 | 首页 → 打印机 | 扫描/连接热敏打印机，58mm/80mm 切换，打印自检 |
| 数据同步 | 首页 → 同步数据 | 配置 API 地址 → 一键拉取商品 JSON → 写入本地库 |

特色：
- 启动后自动重连上次配对的打印机
- 商品接口字段兼容中英文（`code`/`货号`、`name`/`品名` 等）
- 小票模板支持 58mm 与 80mm 纸宽自适应
- 全离线可用，无网络也能开单/打印
- **电脑端预览模式**：不接打印机也能看完整流程

---

## 2. 项目结构

```
图可开单打印/
├── pubspec.yaml
├── android/app/src/main/AndroidManifest.xml   # 蓝牙 & 网络权限
└── lib/
    ├── main.dart                        # 入口（启动初始化DB+自动重连打印机）
    ├── config/
    │   ├── app_config.dart              # 应用名/店铺名等常量
    │   └── theme.dart
    ├── models/                          # Product / Order / OrderItem
    ├── services/
    │   ├── database_service.dart        # SQLite（自动适配桌面 FFI）
    │   ├── sync_service.dart            # dio + SharedPreferences 同步
    │   └── printer/
    │       ├── printer_service.dart     # 抽象接口
    │       ├── bluetooth_printer_service.dart  # Android/iOS 真打印
    │       ├── mock_printer_service.dart       # 桌面/Web 演示打印
    │       ├── receipt_text_renderer.dart      # 渲染等宽文本小票
    │       └── printer.dart             # 单例工厂（按平台选实现）
    ├── providers/                       # cart / printer 状态
    ├── screens/
    │   ├── home_screen.dart
    │   ├── create_order_screen.dart
    │   ├── product_list_screen.dart
    │   ├── order_history_screen.dart
    │   ├── printer_settings_screen.dart
    │   ├── sync_settings_screen.dart
    │   └── print_preview_dialog.dart    # 演示模式下弹出的小票预览
    └── utils/
        ├── platform_helper.dart         # 平台判定
        ├── permission_helper.dart       # 蓝牙运行时权限
        └── formatters.dart
```

---

## 3. 在电脑上预览效果（Windows）

这是最快看到 App 长啥样的方式，**不需要打印机也不需要手机**。

### 3.1 安装 Flutter SDK

1. 下载：<https://docs.flutter.dev/get-started/install/windows>，建议 3.22+ 稳定版
2. 解压到无空格无中文路径，例如 `D:\flutter`
3. 加 PATH：`D:\flutter\bin` 加进系统环境变量
4. 重启 PowerShell，验证：

   ```powershell
   flutter --version
   ```

### 3.2 安装 Windows 桌面编译工具

> 这是一次性的，装好之后任何 Flutter 项目都能在 Windows 上跑。

打开 **Visual Studio 2022 Installer**（没装就先装：<https://visualstudio.microsoft.com/zh-hans/downloads/>，选 **Community** 免费版），勾选下面这套：

- ✅ **Desktop development with C++**（使用 C++ 的桌面开发）

  确保右侧子项里包含：
  - MSVC v143 - VS 2022 C++ x64/x86 生成工具
  - Windows 11 SDK（或 Windows 10 SDK）
  - C++ CMake 工具

安装好以后执行：

```powershell
flutter doctor
```

应该能看到 "Windows" 这一项是绿色对勾。

### 3.3 一键初始化（推荐）

```powershell
cd D:\蓝海东\开单打印
pwsh tool/setup.ps1
```

这个脚本会自动完成：
1. 备份本仓库已有的 `AndroidManifest.xml`（含蓝牙权限）
2. 执行 `flutter create --org cn.tuke --platforms=android,windows .` 生成平台目录
3. 恢复 `AndroidManifest.xml`（避免被覆盖丢权限）
4. 把 `minSdk` 提升到 21（蓝牙 BLE 需要）
5. `flutter pub get`

> 不喜欢 PowerShell 脚本可以手动执行：`flutter create --org cn.tuke --platforms=android,windows .`，
> 然后手动恢复 `android/app/src/main/AndroidManifest.xml`。

### 3.4 运行预览（推荐 Chrome，固定端口）

**本地预览永久地址：`http://localhost:7357`**（端口固定为 `7357`，不要改）

```powershell
pwsh tool/preview_chrome.ps1
```

等价命令（端口同样为 7357）：

```powershell
flutter run -d chrome --web-port=7357
```

第一次会比较慢（要编译 Web 工程 + 拉 Dart 依赖）。运行成功后 Chrome 会自动打开，或手动访问上面的地址。

预览效果：

- 右上角橙色横幅写着 **预览模式**
- 首页第一张卡片是黄色提示卡：当前为电脑预览模式
- 打印机已自动连上"演示热敏打印机 (58mm)"
- 点 **开单** → 添加商品 → **保存并打印** → 自动弹出"小票预览"窗口

快捷键：`r` 热重载 · `R` 热重启 · `q` 退出

### 3.5 其他平台

```powershell
# Windows 桌面（需完整安装 VS2022 C++ 工作负载）
flutter run -d windows

# macOS
flutter run -d macos

# Linux
flutter run -d linux
```

---

## 4. 在 Android 手机上运行（真机蓝牙打印）

### 4.1 安装 Android 开发环境

- **Android Studio**：<https://developer.android.com/studio>
  - 首次启动按提示安装 Android SDK、Platform-Tools、Build-Tools、Emulator
- 在 `SDK Manager` 确认已安装：
  - Android SDK Platform 34（或最新）
  - Google USB Driver

```powershell
flutter doctor --android-licenses   # 接受所有协议
```

### 4.2 准备真机

蓝牙打印 **必须用真机调试**，模拟器无法访问蓝牙硬件：

1. Android 7.0+ 手机（推荐 Android 12+，匹配最新权限模型）
2. `设置 → 关于手机` 连点 7 次 `版本号` 开启开发者模式
3. `开发者选项 → USB 调试` 打开
4. USB 连电脑，授权 USB 调试
5. 验证：

   ```powershell
   flutter devices
   ```

   应能看到手机。

### 4.3 准备蓝牙热敏打印机

支持 ESC/POS 指令集的蓝牙热敏打印机均可：
- 佳博 Gprinter GP-58 / GP-80 系列
- 芯烨 XPrinter XP-58 / XP-80 系列

确认打印机已开机、纸张装好、能进入配对状态。

### 4.4 运行

```powershell
flutter pub get
flutter run -d <你的手机设备ID>     # 或者：flutter run（默认选第一个设备）
```

### 4.5 打 APK（只在 GitHub 云端，推荐）

```powershell
# 1. 本地改完代码后，推送到 GitHub（云端与本地保持一致）
pwsh tool/push_and_build.ps1 -Message "fix: 描述本次修改"

# 2. 约 5-8 分钟后下载
# https://github.com/dofhomme/tukeorder/actions
# → 最新绿色任务 → Artifacts → tukorder → 解压 tukorder.apk
```

把 `tukorder.apk` 传到 Android 手机安装即可。

> 首次安装可能弹出"未知来源"提示，需要在系统设置里允许安装。
> **不要在本机 `flutter build apk`**，正式包一律用 GitHub Actions 产物。详见 [WORKFLOW.md](WORKFLOW.md)。

### 4.6 本地打 APK（不推荐，仅备用）

仅当 GitHub Actions 不可用时才在本机执行 `pwsh tool/build_apk.ps1`（需本机安装 JDK + 稳定网络下载 Gradle）。

---

## 4.7 版本管理（升版本 + 打包流程）

版本号采用语义化版本：`主.次.补丁`。

| 场景 | 命令 | 示例 |
| --- | --- | --- |
| 修 Bug | `pwsh tool/bump_version.ps1 -Level patch` | 1.0.0 → 1.0.1 |
| 加新功能 | `pwsh tool/bump_version.ps1 -Level minor` | 1.0.1 → 1.1.0 |
| 大改版 | `pwsh tool/bump_version.ps1 -Level major` | 1.1.0 → 2.0.0 |
| 带变更说明 | `pwsh tool/bump_version.ps1 -Level patch -Notes "修复 XX 问题"` | 自动写进 CHANGELOG |

脚本会同时更新以下三个地方，保证一致：

- `pubspec.yaml` 的 `version: X.Y.Z+N`（N 是 Android `versionCode`，每次自动 +1）
- `lib/config/app_config.dart` 的 `appVersion` / `buildNumber`（App 内显示）
- `CHANGELOG.md` 顶部插入新条目（带日期）

### 完整发布流程

```powershell
# 1. 改完代码
# 2. 升版本号
pwsh tool/bump_version.ps1 -Level patch -Notes "修复打印机重连失败的问题"
# 3. 推送到 GitHub（触发云端打包，与本地代码一致）
pwsh tool/push_and_build.ps1 -Message "chore: release V1.0.1"
# 4. Actions 下载 tukorder.apk
```

App 内会在两处显示版本号：
- 首页 AppBar 标题右侧的小徽标 `V1.0.0`
- 首页右上角 i 图标 → "关于" 页

## 5. 远程接口约定

### 5.1 接口返回格式（兼容多种）

`同步设置` 页面中配置的 URL 应当响应 `GET` 请求，返回 JSON：

**结构 1：纯数组**
```json
[
  { "code": "A001", "name": "可乐", "spec": "330ml", "unit": "瓶", "price": 3.5, "stock": 120 },
  { "code": "A002", "name": "雪碧", "spec": "330ml", "unit": "瓶", "price": 3.5, "stock": 80 }
]
```

**结构 2：对象包裹**
```json
{ "code": 0, "msg": "ok", "data": [ { "code": "A001", "name": "可乐", "price": 3.5 } ] }
```

> 包裹字段名也兼容 `data` / `products` / `list` / `items` / `rows`

### 5.2 字段名兼容（任选其一）

| 内部字段 | 接口可用字段名 |
| --- | --- |
| 货号（唯一键） | `code` / `货号` |
| 品名 | `name` / `品名` |
| 规格 | `spec` / `规格` |
| 单位 | `unit` / `单位` |
| 售价 | `price` / `价格` |
| 分类 | `category` / `分类` |
| 库存 | `stock` / `库存` |
| 条码 | `barcode` / `条码` |
| 备注 | `remark` / `备注` |

### 5.3 鉴权

设置 Token 后，请求会自动加上 `Authorization: Bearer <token>` 头。如需其它鉴权方式，改 `lib/services/sync_service.dart` 的 `headers` 即可。

### 5.4 没有后端时的本地 mock

```powershell
npm i -g json-server

# 在某个目录创建 db.json：
# {
#   "products": [
#     { "code": "A001", "name": "可口可乐", "spec": "330ml", "unit": "瓶", "price": 3.5 },
#     { "code": "A002", "name": "百事可乐", "spec": "330ml", "unit": "瓶", "price": 3 }
#   ]
# }

json-server --watch db.json --port 3000 --host 0.0.0.0
```

- **电脑预览**：填 `http://localhost:3000/products`
- **手机连同一 WiFi**：填 `http://<你电脑的IP>:3000/products`

---

## 6. 打印模板

`lib/services/printer/bluetooth_printer_service.dart` 中 `printOrder` 负责把订单转成 ESC/POS 指令；
`lib/services/printer/receipt_text_renderer.dart` 负责生成等宽文本预览（桌面端用）。

预览效果（58mm）：

```
              图可
              销售单
--------------------------------
单号: 260522163700-A1B2
时间: 2026-05-22 16:37
客户: 张三
电话: 13800001234
--------------------------------
品名         数量×单价       小计
--------------------------------
可口可乐 330ml
              5瓶 × 3.50    17.50
雪碧 330ml
              3瓶 × 3.00     9.00
--------------------------------
合计数量: 8
              合计金额: ¥26.50
        谢谢惠顾  欢迎再次光临
```

**自定义店铺名**：改 `lib/config/app_config.dart` 里的 `defaultShopName` 和 `defaultFooter`。

**列宽对齐**：调 `bluetooth_printer_service.dart` 里 `cols` 数组（58mm 总宽 384 点，80mm 总宽 576 点，1mm=8 点）。

---

## 7. 关键代码导读

### 7.1 平台自动路由

```dart:18:25:lib/services/printer/printer.dart
static PrinterService _create() {
  if (PlatformHelper.isMobile) {
    return BluetoothPrinterService();
  }
  return MockPrinterService();
}
```

### 7.2 桌面 SQLite 切换 FFI

```dart:23:30:lib/services/database_service.dart
static void ensureInitialized() {
  if (_ffiInited) return;
  if (PlatformHelper.isDesktop) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }
  _ffiInited = true;
}
```

### 7.3 启动初始化

```dart:14:21:lib/main.dart
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  DatabaseService.ensureInitialized();
  Printer.instance.tryAutoReconnect();
  runApp(const TukeApp());
}
```

### 7.4 演示模式下的"打印"

```dart:121:140:lib/services/printer/mock_printer_service.dart
@override
Future<bool> printOrder(Order order, {String? shopName, String? footer}) async {
  if (!_connected) return false;
  final mm = await paperWidth();
  final text = ReceiptTextRenderer.render(order, ...);
  _lastPreview = PrintPreview(order: order, paperWidth: mm, text: text, ...);
  _printController.add(_lastPreview!);  // 触发 UI 弹窗
  return true;
}
```

---

## 8. 常见问题

| 问题 | 处理 |
| --- | --- |
| `flutter doctor` 提示 Windows 未配置 | 装 VS 2022 + Desktop development with C++ 工作负载 |
| Gradle 下载慢 | 在 `android/build.gradle` 顶部换阿里云镜像 |
| `MissingPluginException` | `flutter clean && flutter pub get && flutter run` |
| Android 12+ 找不到设备 | 手机设置里手动授予"附近设备 / 蓝牙 / 定位" |
| `minSdkVersion` 报错 | 改 `android/app/build.gradle` 的 `minSdkVersion ≥ 21` |
| 打印中文乱码 | 大多数热敏机出厂用 GBK；若需 UTF-8 请查打印机手册切换编码 |
| 桌面端打开闪退 | 删除 `.dart_tool/` 和 `build/`，重新 `flutter pub get` |

---

## 9. 后续可扩展

1. **店铺设置页面**：把店铺名、电话、地址、Logo 做成设置项，存 SharedPreferences
2. **打印 LOGO**：把店铺 LOGO 放 `assets/images/`，在 `bluetooth_printer_service.dart` 用 `LineText.TYPE_IMAGE` 加进去
3. **打印预览（移动端也启用）**：把 `print_preview_dialog.dart` 改为打印前可选预览
4. **增量同步**：让接口支持 `?since=<timestamp>`，只拉变更
5. **后台定时同步**：`workmanager` 在 Wi-Fi 环境下后台自动拉
6. **iOS 适配**：补 `ios/Runner/Info.plist` 蓝牙描述
7. **数据导出**：用 `excel` 包导出 CSV/XLSX

---

## 10. APK 签名（自用可跳过；上架商店或正式分发必看）

`flutter build apk --release` 默认用 **debug 签名**，可以正常安装使用，但：
- 不能上架 Google Play / 国内应用商店
- 每次重装可能弹"该应用与已安装版本签名不一致"

正式分发时需要自己生成一个 keystore，并在 `android/app/build.gradle.kts` 中配置签名。
具体步骤见 `android/app/BUILD_GRADLE_REFERENCE.md`，里面有完整代码示例。

简版步骤：

```powershell
# 1. 创建 keystore（保管好这个文件 + 密码，一旦丢了就没法发更新）
mkdir D:\keys
keytool -genkey -v -keystore D:\keys\tuke.jks -alias tuke-key -keyalg RSA -keysize 2048 -validity 10000

# 2. 项目根目录创建 android/key.properties（已 .gitignore，不会提交）
#    内容：
#    storePassword=你的keystore密码
#    keyPassword=你的key密码
#    keyAlias=tuke-key
#    storeFile=D:/keys/tuke.jks

# 3. 修改 android/app/build.gradle.kts 引用上面的签名（详见 BUILD_GRADLE_REFERENCE.md）

# 4. 打包
pwsh tool/build_apk.ps1
```

## 11. 三句话总结

1. **想看效果**：装 Flutter + VS2022 C++ → `pwsh tool/setup.ps1` → `flutter run -d windows`
2. **想真机调试**：装 Android Studio → USB 连手机 → `flutter run` → 连蓝牙打印机
3. **想发布**：`pwsh tool/bump_version.ps1 -Level patch` → `pwsh tool/build_apk.ps1` → 把 APK 发给老板

祝开发顺利。

