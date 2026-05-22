# Android `build.gradle.kts` 关键配置参考

`flutter create` 生成后，建议核对 `android/app/build.gradle.kts` 的以下几项。
> 如果你的项目还是 Groovy 版（`build.gradle`），把语法相应改回去即可，含义一致。

## 1. 应用包名（applicationId）

打包后这是唯一标识，**一旦发布不能再改**。

`tool/setup.ps1` 在 `flutter create` 时已通过 `--org cn.tuke` 参数把 applicationId 设为：

```
cn.tuke.kaidan_printer
```

如果手动调整，请确保：

```kotlin
android {
    namespace = "cn.tuke.kaidan_printer"

    defaultConfig {
        applicationId = "cn.tuke.kaidan_printer"
        // 其余项见下
    }
}
```

## 2. SDK 版本

`bluetooth_print_v2` 在 Android 12+ 用了新的蓝牙权限模型，建议：

```kotlin
android {
    compileSdk = 34
    defaultConfig {
        minSdk = 21          // Android 5.0+；蓝牙 BLE 在更早版本不稳定
        targetSdk = 34
    }
}
```

`tool/setup.ps1` 会自动把 `minSdk` 改为 21。

## 3. 版本号

**不要在这里硬编码**！Flutter 会自动用 `pubspec.yaml` 的 `version: X.Y.Z+N`：

```kotlin
versionCode = flutter.versionCode
versionName = flutter.versionName
```

（你写好 `pubspec.yaml` 后，`pwsh tool/bump_version.ps1` 会自动更新。）

## 4. 签名（release 发布时需要）

新建 `android/key.properties`（已加入 .gitignore，**不要提交**）：

```properties
storePassword=你的key库密码
keyPassword=你的key密码
keyAlias=tuke-key
storeFile=D:/keys/tuke.jks
```

生成 keystore：

```powershell
keytool -genkey -v -keystore D:\keys\tuke.jks -alias tuke-key -keyalg RSA -keysize 2048 -validity 10000
```

`build.gradle.kts` 顶部添加：

```kotlin
import java.util.Properties
import java.io.FileInputStream

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}
```

`android { ... }` 内加：

```kotlin
signingConfigs {
    create("release") {
        keyAlias = keystoreProperties["keyAlias"] as String?
        keyPassword = keystoreProperties["keyPassword"] as String?
        storeFile = (keystoreProperties["storeFile"] as String?)?.let { file(it) }
        storePassword = keystoreProperties["storePassword"] as String?
    }
}

buildTypes {
    release {
        signingConfig = signingConfigs.getByName("release")
    }
}
```

> 仅自用 / 内部分发的话，可以**跳过签名配置**，直接用 `flutter build apk --release`
> Flutter 会用 debug 签名签名 APK，可以正常安装和使用，但**不能上架 Google Play / 国内应用商店**。

## 5. APK 输出文件名（可选美化）

默认产物是 `build/app/outputs/flutter-apk/app-release.apk`。
`tool/build_apk.ps1` 在打完后会自动复制并重命名为 `release/图可开单打印_vX.Y.Z_YYYYMMDD-HHmm_release.apk`，
所以你无需修改 gradle。
