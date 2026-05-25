# Android APK 签名机制

> 本文档说明如何配置 / 管理 / 验证 APK 签名，确保所有版本的 APK 用同一份 keystore 签名，用户可以无缝升级。

## 为什么签名一致如此重要

Android 系统要求：**更新 APK 的签名必须与已安装版本完全一致**。否则系统会拒绝安装，提示 "签名不一致"，用户必须先卸载旧版（连带本地数据丢失）才能装新版。

## 旧版本的签名漂移问题（已修复）

V1.0.7 (build 8) 之前的版本：
- `android/app/build.gradle.kts` 在没有 `key.properties` 时**回退到 debug 签名**
- 而 GitHub Actions runner 是**临时 VM**，没有预装 `~/.android/debug.keystore`，Android Gradle Plugin 每次构建都**自动生成新的** debug.keystore（带随机过期日期）
- 结果：build 7 的 APK 签名 ≠ build 8 的 APK 签名，用户升级会失败

从 V1.0.7 (build 9) 开始引入稳定的 release 签名机制，从此所有版本签名一致。

> **副作用**：首次从旧版本升级到使用新签名的 V1.0.7+9 时，用户**必须卸载旧版再装新版**。本地数据会丢失，但**云端同步过的数据**（团队、商品、订单、设置）可以在重装后登录时从服务器拉回。

## 一次性建立机制（仅项目维护者执行）

### 1. 本地生成 keystore

```powershell
# 在项目根目录执行（仅需执行一次，文件已自动 .gitignore）
powershell -ExecutionPolicy Bypass -File tool/setup_release_signing.ps1
```

脚本会交互式完成：

1. 生成 `android/app/tukorder-release.jks`（RSA 2048，100 年期）
2. 写 `android/key.properties`（不进 Git）
3. 输出 SHA-256 签名指纹
4. 把 keystore 转 Base64 到 `android/app/tukorder-release.jks.base64`（临时文件）
5. 显示如何配置 GitHub Secrets

### 2. 在 GitHub 仓库配置 Secrets

进入仓库 → Settings → Secrets and variables → Actions → New repository secret，添加 4 个：

| Secret 名称 | 值 |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | 复制 `android/app/tukorder-release.jks.base64` 文件的全部内容 |
| `ANDROID_KEYSTORE_PASSWORD` | 你设置的 keystore 密码 |
| `ANDROID_KEY_ALIAS` | `tukorder`（脚本默认值） |
| `ANDROID_KEY_PASSWORD` | 与 keystore 密码相同 |

### 3. 配置完成后

- 删除本地 `android/app/tukorder-release.jks.base64`（敏感文件，仅用于一次性配置 Secrets）
- 把 `android/app/tukorder-release.jks` 备份到**离线硬盘 / 加密网盘**
- 把密码记入**密码管理器**（KeePass / Bitwarden）

**⚠️ keystore 文件或密码任一丢失，所有用户都将无法升级，且无法恢复。**

### 4. 已有 keystore 时仅导出 Secrets（不重新生成）

```powershell
pwsh tool/export_signing_secrets.ps1
```

### 5. 下次 push 时自动生效

GitHub Actions 在 build-apk.yml 中会：

1. **未配置 4 个 Secret 时直接失败**（不再用临时 debug 签名，避免用户「签名不一致」）
2. 从 Secret 还原 keystore 与 key.properties
3. Gradle 在 CI 上**禁止**无 key.properties 的 release 构建
4. 构建后用 `apksigner` 提取 SHA-256，并与 `android/EXPECTED_RELEASE_SHA256.txt` 对比（若已填写）

每次构建后**对比 Actions 日志中的 SHA-256 指纹**，必须与首次发布时完全一致。

### 6. 用户已报「签名不一致」时怎么办

- **原因**：旧版 APK 与新版用了不同 keystore（常见于 CI 未配 Secret、每次临时 debug 签名）
- **处理**：用户需 **卸载旧版 → 安装新版**（仅这一次）；数据用账号登录后在「同步」拉回
- **此后**：固定同一份 `tukorder-release.jks`，所有新版本可正常覆盖安装

## 本地开发

- `flutter run` / `flutter run --release`：自动用 key.properties（如已配置）或 fallback debug 签名
- 本地构建 release APK 测试更新流程：
  ```powershell
  flutter build apk --release --split-per-abi --target-platform android-arm64
  # 产物在 build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
  ```

## 验证 APK 签名

### 命令行

```bash
# Android SDK build-tools 自带
apksigner verify --print-certs tukorder.apk

# 或用 keytool（备用方案）
unzip -p tukorder.apk META-INF/*.RSA | keytool -printcert
```

输出中的 **SHA-256 指纹**就是签名的唯一标识，多版本对比这一行即可。

### 在 GitHub Actions 日志中查看

每次 build-apk.yml 运行后，最后一步 "打印 APK 签名指纹" 会输出完整证书信息。

## 应急：如果 keystore 丢失了怎么办

- **没有补救办法**：Android 不支持替换签名。新签名的 APK 对所有现存用户都是"新 App"。
- **唯一路径**：
  1. 生成全新的 keystore
  2. 在新版本里加引导：「本次更新需要先卸载旧版本」
  3. 用户重装 + 登录账号 + 云端同步恢复数据

所以**备份 keystore 是项目维护者最重要的一件事**。

## 引用

- [Android Application Signing](https://source.android.com/docs/security/features/apksigning)
- [Sign your app | Android Developers](https://developer.android.com/studio/publish/app-signing)
- [APK Signature Scheme v2/v3/v4](https://source.android.com/docs/security/features/apksigning/v2)
