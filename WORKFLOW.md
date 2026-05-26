# 开发工作流（必读）

> **APK 只在 GitHub 云端打包，不在本机打包。**
> **本地改的任何代码/配置，必须 `git push` 到 GitHub，云端才会一致并打出新 APK。**

仓库地址：https://github.com/dofhomme/tukeorder

---

## 黄金规则

| 做什么 | 在哪里 | 是否必须 push |
| --- | --- | --- |
| 改 Dart 代码、界面、逻辑 | 本地 Cursor | **必须** |
| 改 `pubspec.yaml`、版本号 | 本地 | **必须** |
| 改 Android 权限、图标、Gradle | 本地 | **必须** |
| 改 GitHub Actions 脚本 | 本地 | **必须** |
| Chrome 预览（`localhost:7357`） | 仅本机浏览器 | 不必（只是预览） |
| 预览里加载的演示商品/订单 | 浏览器 IndexedDB | **不会**同步到 GitHub |
| 手机 App 里的商品/订单数据 | 手机 SQLite | **不会**同步到 GitHub |

**一句话：只有提交到 Git 仓库里的文件，才会和 GitHub / 云端 APK 保持一致。**

---

## 标准流程（每次改完代码）

```powershell
cd D:\蓝海东\开单打印

# 方式一：发版推送（推荐，自动升版本号）
powershell -File tool/push_and_build.ps1 -Release -Notes "本次更新说明（会写入 app_version.json）"

# 方式二：仅推送（不改版本号，适合小修且不需用户更新）
powershell -File tool/push_and_build.ps1 -Message "fix: 描述你改了什么"

# 方式二：手动
git add .
git commit -m "fix: 描述你改了什么"
git push origin main
```

推送后 **约 5–8 分钟**，到 Actions 下载 APK：

1. 打开 https://github.com/dofhomme/tukeorder/actions
2. 等最新 **「构建 Android APK」** 变绿 ✔
3. 底部 **Artifacts** → 下载 **`tukorder`**
4. 解压得到 **`tukorder.apk`** → 装到手机

---

## 本地只做两件事

1. **写代码 / 改配置**（Cursor）
2. **Chrome 预览**（可选，看界面效果）

```powershell
# 预览（固定地址，不打包）
pwsh tool/preview_chrome.ps1
# → http://localhost:7357
```

**不要在本机执行** `flutter build apk`（除非网络环境特殊且你清楚自己在做什么）。正式安装包一律用 GitHub Actions 产物。

---

## 发版与自动更新（手机 + 电脑必看）

客户端用 **build 号** 判断是否有新版本：`云端 build > 本机 build` 才会提示更新。

每次要用户能收到更新，**必须**同时改这三处（用脚本一次完成）：

| 文件 | 作用 |
| --- | --- |
| `pubspec.yaml` | `version: 1.0.27+35`（安装包内 build） |
| `lib/config/app_config.dart` | 兜底展示版本 |
| `server/app_version.json` | 线上 `/api/v1/app/version`（含 Windows 字段） |

```powershell
# 升 patch 版本 + 写更新说明 + 推送触发 GitHub 编译
powershell -File tool/bump_version.ps1 -Level patch -Notes "修复某某；新增某某"
powershell -File tool/push_and_build.ps1 -Message "release: V1.0.27"

# 或一步完成
powershell -File tool/push_and_build.ps1 -Release -Notes "修复某某；新增某某"
```

CI 会校验 `pubspec.yaml` 与 `server/app_version.json` 的 version/build **必须一致**，不一致则编译失败。

编译成功并部署后，可验证：

```text
https://api.imageok.cn/api/v1/app/version
```

应看到新的 `build` 与 `windowsBuild`（与 pubspec 的 `+` 后面数字相同）。

---

## 发新版本 APK

```powershell
# 1. 升版本号（会改 pubspec.yaml、app_config.dart、CHANGELOG.md）
pwsh tool/bump_version.ps1 -Level patch -Notes "修复某某问题"

# 2. 推送到 GitHub，触发云端打包
pwsh tool/push_and_build.ps1 -Message "chore: release V1.0.1"

# 3. （可选）打 tag，在 Releases 页面也能下载
git tag v1.0.1
git push origin v1.0.1
```

---

## 云端会自动做什么

每次 `git push` 到 `main` 分支，GitHub Actions 自动：

1. 拉取与你 push 完全一致的代码
2. 修补 `bluetooth_print_v2` 旧 Gradle 配置
3. 锁定 AGP 8.7，编译 release APK
4. 上传产物 **`tukorder.apk`**（Artifacts 名称：`tukorder`）

手动再打一版（不推代码）：Actions → **构建 Android APK** → **Run workflow** → `release`。

---

## 常见问题

**Q：我本地预览正常，但手机 APK 还是旧的？**  
A：改完代码后有没有 `git push`？没 push，云端不会变。

**Q：两个人协作怎么办？**  
A：都往同一个 GitHub 仓库 push；以 `main` 上最后一次 push 为准打 APK。

**Q：push 失败怎么办？**  
A：检查 GitHub 登录 / Personal Access Token；成功 push 后 Actions 页才会出现新任务。

**Q：构建失败怎么办？**  
A：点进红色任务，看**第一个变红的步骤**名称（不是最后一步）。常见原因见下节。

**Q：手动 Run workflow 也失败？**  
A：与 push 触发用的是同一套脚本；失败说明 GitHub 仓库配置或 Secrets 有问题，不是「没 push」导致的。

---

## GitHub Actions 编译失败排查（必读）

推送 `main` 后会**自动**跑两个任务：

| 工作流 | 产物 |
|--------|------|
| 构建 Android APK | `tukorder.apk` |
| 构建 Windows 安装包 | `tukorder-setup.exe` |

打开：https://github.com/dofhomme/tukeorder/actions（需登录 GitHub，仓库为私有）

### 常见失败步骤与处理

| 变红的步骤 | 原因 | 处理 |
|------------|------|------|
| **注入 release 签名配置** | 未配置 Android 签名 Secrets | 仓库 Settings → Secrets → Actions，配置 4 项：`ANDROID_KEYSTORE_BASE64`、`ANDROID_KEYSTORE_PASSWORD`、`ANDROID_KEY_ALIAS`、`ANDROID_KEY_PASSWORD`。本地运行 `tool/export_signing_secrets.ps1` 查看导出指引 |
| **静态检查** | 代码 analyze 报错 | 本地 `flutter analyze lib test`，修完再 push |
| **校验版本号** | `pubspec.yaml` 与 `server/app_version.json` 不一致 | 运行 `powershell -File tool/bump_version.ps1 -Level patch -Notes "说明"` 后 push |
| **部署到服务器** | SSH / 服务器问题 | **不影响 Artifacts 下载**（已设为部署失败不阻断编译）。修 Secrets：`DEPLOY_SSH_HOST`、`DEPLOY_SSH_KEY` 等，见 `tool/setup_github_deploy_secret.ps1` |

### 编译成功怎么确认

1. 任务整体为 **绿色**（部署步骤黄色警告可忽略，只要 Artifacts 有文件）
2. 页面底部 **Artifacts** 能下载 `tukorder` / `tukorder-windows`
3. 发版后 https://api.imageok.cn/api/v1/app/version 的 `build` 与 pubspec 中 `+` 后数字一致

### 以后正常流程（改代码 → 自动编译）

```powershell
powershell -File tool/push_and_build.ps1 -Release -Notes "本次更新说明"
```

或改完代码后 `git push origin main`，无需再手动 Run workflow。
