import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// 可选：从 android/key.properties 读取正式签名（文件被 .gitignore 排除）
val keystoreProperties = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) load(FileInputStream(f))
}

android {
    namespace = "cn.tuke.kaidan_printer"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "cn.tuke.kaidan_printer"
        // 明确锁定到 21，覆盖绝大多数 Android 5.0+ 机型，且满足新蓝牙权限模型
        minSdk = 21
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // 仅保留中文 + 英文资源，剔除其他语言的 strings.xml（减小 APK 体积）
        resourceConfigurations += listOf("zh", "zh-rCN", "zh-rHK", "zh-rTW", "en")
        // arm64 单架构由 CI 的 flutter build --split-per-abi --target-platform android-arm64 控制
        // 勿在此设置 ndk.abiFilters，会与 split-per-abi 冲突导致 Gradle 构建失败
    }

    packaging {
        resources {
            excludes += setOf(
                "META-INF/DEPENDENCIES",
                "META-INF/LICENSE",
                "META-INF/LICENSE.txt",
                "META-INF/LICENSE.md",
                "META-INF/LICENSE-notice.md",
                "META-INF/NOTICE",
                "META-INF/NOTICE.txt",
                "META-INF/NOTICE.md",
                "META-INF/AL2.0",
                "META-INF/LGPL2.1",
                "META-INF/INDEX.LIST",
                "META-INF/proguard/**",
                "META-INF/maven/**",
                "META-INF/*.kotlin_module",
                "META-INF/*.version",
                "kotlin/**",
                "**/*.proto",
                "**/*.kotlin_builtins",
                "**/*.kotlin_metadata",
                "DebugProbesKt.bin",
            )
        }
        jniLibs {
            useLegacyPackaging = false
        }
    }

    signingConfigs {
        // 若存在 android/key.properties + keystore 文件，则使用正式签名。
        //
        // 关键：所有版本的 APK 必须用同一份 keystore 签名，否则用户更新时
        // Android 会拒绝安装，提示"签名不一致"，必须先卸载旧版才能装新版
        // （连带本地数据丢失）。
        //
        // 同时启用 v1 (JAR signing) + v2 (APK Signature Scheme) + v3
        // (key rotation)，以兼容 Android 5.0 ~ 14+ 所有版本。
        if (keystoreProperties.getProperty("storeFile") != null) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
                enableV1Signing = true
                enableV2Signing = true
                enableV3Signing = true
            }
        }
    }

    buildTypes {
        release {
            // 若已配置 key.properties 则用 release 签名（推荐）；
            // 否则回退 debug 以便 `flutter run --release` 在本机能跑通。
            // ⚠️ 警告：debug 签名在每台机器 / 每个 CI runner 都不一样，
            // 用这种 APK 分发给真实用户会出现"无法升级"的灾难性问题。
            // 云端 CI 必须配置 ANDROID_KEYSTORE_BASE64 等 Secrets。
            // 详见 docs/SIGNING.md。
            signingConfig = if (keystoreProperties.getProperty("storeFile") != null) {
                signingConfigs.getByName("release")
            } else {
                println("⚠️  release 构建未配置 key.properties，回退到 debug 签名！")
                println("⚠️  生产分发请运行: pwsh tool/setup_release_signing.ps1")
                signingConfigs.getByName("debug")
            }
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
        debug {
            // Debug 也启用基本资源缩减，加快本机调试
            isMinifyEnabled = false
            isShrinkResources = false
        }
    }

    bundle {
        language { enableSplit = true }
        density  { enableSplit = true }
        abi      { enableSplit = true }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
